extends SceneTree

const AppScript = preload("res://scripts/_fw/fw/rt/system/_app_root.gd")
const ServiceTest = preload("res://tests/gm_service_test.gd")

var _app: Variant
var _total: int = 0
var _calls: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.set_environment("FW_GM_STORAGE_PATH", ProjectSettings.globalize_path("res://gm-runtime-%d.bin" % Time.get_ticks_usec()))
	var error: String = ServiceTest.new().run()
	_check(error.is_empty(), error)
	root.size = Vector2i(1280, 800)
	root.content_scale_size = Vector2i.ZERO
	_app = AppScript.new()
	root.add_child(_app)
	await _frames()
	_check(_app.gm_service() != null, "AppRoot must create GM service")
	await _key(KEY_F1)
	_check(not _app.gm_panel().is_open(), "disabled GM must not open with F1")
	_register_commands()
	_app.debug_service().set_enabled(true)
	await _key(KEY_F1)
	_check(_app.gm_panel().is_open(), "F1 must open GM")
	_check(_app.blocks_gameplay_input(), "open panel must block gameplay")
	if not _app.gm_panel().is_open():
		_finish()
		return
	if OS.get_cmdline_user_args().has("--demo"):
		print("GM_DEMO_READY: F1 toggles the panel; Escape closes it.")
		return
	await _exercise_panel()
	await _exercise_navigation()
	await _exercise_window_controls()
	await _capture("gm-wide.png")
	root.size = Vector2i(700, 600)
	await _frames()
	await _capture("gm-narrow.png")
	var form: Variant = _app.gm_panel().form()
	var run_button := form.find_child("ExecuteButton", true, false) as Button
	_check(run_button != null and run_button.get_global_rect().end.x <= 701.0, "narrow layout execute button must fit viewport")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	Input.flush_buffered_events()
	_check(not _app.gm_panel().is_open(), "Escape must close panel")
	_check(_app.blocks_gameplay_input(), "closing event must retain gameplay input latch")
	await _frames()
	await _frames()
	_check(not _app.blocks_gameplay_input(), "input latch must expire")
	await _key(KEY_F1)
	_app.debug_service().set_enabled(false)
	await _frames()
	_check(not _app.gm_panel().is_open(), "disabling debug must close GM")
	_check(not _app.gm_service().execute(&"demo.adjust", {"amount": 1, "target": "wood"}).ok, "disabled execution must fail")
	_app.debug_service().set_enabled(true)
	_app.gm_service().unregister_owner(&"demo")
	_check(_app.gm_service().commands().is_empty(), "owner removal must release registered commands")
	_finish()


func _register_commands() -> void:
	var gm: Variant = _app.gm_service()
	_check(gm.register_command(&"demo", {
		"id": "demo.adjust", "title": "Adjust sample resource", "category": "World",
		"description": "A local sample context. Parameters are validated again when you execute.",
		"args": [
			{"id": "target", "label": "Resource", "kind": "dropdown", "required": true, "default": "wood", "options": [{"value": "wood", "label": "Wood"}, {"value": "food", "label": "Food"}]},
			{"id": "amount", "label": "Amount", "kind": "int", "required": true, "default": 3, "min": 1, "max": 100},
			{"id": "scale", "label": "Scale", "kind": "float", "default": 1.25, "min": 0.1, "max": 10.0},
			{"id": "notify", "label": "Show feedback", "kind": "bool", "default": true},
			{"id": "note", "label": "Note", "kind": "text_area", "default": "Temporary playtest adjustment"}
		]
	}, _adjust).ok, "register resource example")
	_check(gm.register_command(&"demo", {
		"id": "demo.select", "title": "Inspect live target", "category": "Content",
		"description": "Changing a region invalidates its target selection.",
		"args": [
			{"id": "region", "label": "Region", "kind": "dropdown", "required": true, "default": "forest", "options": [{"value": "forest", "label": "Forest"}, {"value": "town", "label": "Town"}]},
			{"id": "target", "label": "Live target", "kind": "dropdown", "required": true, "depends_on": ["region"]}
		]
	}, _inspect_target, _target_options).ok, "register live options example")
	_check(gm.register_command(&"demo", {
		"id": "demo.reset", "title": "Reset sample context", "category": "World", "risk": "destructive",
		"description": "Resets only the sample counter. Requires explicit confirmation.",
		"confirmation": "将清零示例计数器，不会删除游戏存档。"
	}, _reset).ok, "register risk example")
	_check(gm.register_command(&"demo", {
		"id": "demo.reject", "title": "Check rejection feedback", "category": "Diagnostics",
		"description": "The sample authority rejects this request in the current phase without modifying anything."
	}, _reject).ok, "register rejection example")


func _exercise_panel() -> void:
	var form: Variant = _app.gm_panel().form()
	# Selection follows the same action contract as the form; execution uses real GUI input.
	form.emit_action(&"select", {"id": "demo.adjust"})
	await _frames()
	await _click(form.find_child("ExecuteButton", true, false) as Control)
	_check(_calls == 1 and _total == 3, "GUI Execute must submit normalized default values exactly once")
	await _type_text(form.find_child("Arg_amount", true, false) as LineEdit, "3.5")
	await _frames()
	var execute := form.find_child("ExecuteButton", true, false) as Button
	_check(execute != null and execute.disabled, "invalid integer must disable Execute")
	await _type_text(form.find_child("Arg_amount", true, false) as LineEdit, "7")
	await _frames()
	await _click(execute)
	_check(_calls == 2 and _total == 10, "corrected integer must execute through authority handler")
	form.emit_action(&"select", {"id": "demo.reset"})
	await _frames()
	await _click(form.find_child("ExecuteButton", true, false) as Control)
	_check(_total == 10, "risk preview must not execute")
	await _click(form.find_child("ConfirmButton", true, false) as Control)
	_check(_total == 0 and _calls == 3, "confirmation must execute once")
	form.emit_action(&"select", {"id": "demo.select"})
	form.emit_action(&"value", {"id": "target", "value": "oak"})
	form.emit_action(&"value", {"id": "region", "value": "town"})
	await _frames()
	execute = form.find_child("ExecuteButton", true, false) as Button
	_check(execute != null and execute.disabled, "parent changes must invalidate dependent dropdown")
	form.emit_action(&"select", {"id": "demo.reject"})
	await _frames()
	await _click(form.find_child("ExecuteButton", true, false) as Control)
	var history: Array = _app.gm_service().history()
	_check(not history.is_empty(), "GM history must contain execution results")
	if not history.is_empty():
		_check(not bool(history.back().result.ok), "business rejection must be shown as failure")
	form.emit_action(&"select", {"id": "demo.adjust"})
	await _frames()


func _exercise_navigation() -> void:
	var gm: Variant = _app.gm_service()
	var logic: Variant = _app.gm_panel()
	var form: Variant = logic.form()
	form.emit_action(&"select", {"id": "demo.adjust"})
	await _type_text(form.find_child("Arg_amount", true, false) as LineEdit, "9")
	form.emit_action(&"select", {"id": "demo.reject"})
	form.emit_action(&"select", {"id": "demo.adjust"})
	_check((form.find_child("Arg_amount", true, false) as LineEdit).text == "9", "switching commands must retain each command draft")
	await _type_text(form.find_child("Arg_note", true, false) as TextEdit, "draft note with spaces")
	form.emit_action(&"select", {"id": "demo.reject"})
	form.emit_action(&"select", {"id": "demo.adjust"})
	_check((form.find_child("Arg_note", true, false) as TextEdit).text == "draft note with spaces", "refresh during text-area input must preserve text and its command draft")
	form.emit_action(&"category", {"value": "World"})
	await _type_text(form.find_child("Search", true, false) as LineEdit, "demo.reject phase")
	_check((form.find_child("Search", true, false) as LineEdit).text == "demo.reject phase", "typing a space must not merge search terms")
	# Search must split terms and leave the previous category. The description
	# is explicitly authored for this multi-field query below.
	var list: ItemList = form.find_child("CommandList", true, false)
	_check(list.item_count == 1 and list.get_item_metadata(0) == "demo.reject", "global multi-word search must ignore the previous category")
	form.emit_action(&"search", {"value": ""})
	_check((form.find_child("CategoryFilter", true, false) as OptionButton).get_item_metadata((form.find_child("CategoryFilter", true, false) as OptionButton).selected) == "World", "clearing search must restore category")
	form.emit_action(&"category", {"value": ""})
	_check(gm.register_command(&"temporary", {"id": "temporary", "title": "暂时命令", "section": "工具", "category": "检查", "source": "测试模块"}, _reject).ok, "register temporary command")
	gm.toggle_favorite(&"temporary")
	gm.unregister_owner(&"temporary")
	form.emit_action(&"section", {"value": "__favorites"})
	list = form.find_child("CommandList", true, false)
	_check(list.item_count == 1, "unavailable favorites must remain visible")
	_check((form.find_child("ExecuteButton", true, false) as Button).disabled, "unavailable favorite must not execute")
	await _click(form.find_child("FavoriteButton", true, false) as Control)
	_check(gm.favorites().is_empty(), "unavailable favorite must be removable from UI")
	gm.register_command(&"broken", {"id": "broken", "title": ""}, _reject)
	form.emit_action(&"section", {"value": "__diagnostics"})
	_check((form.find_child("DiagnosticsText", true, false) as Label).text.contains("broken"), "registration failures must be visible in GM diagnostics")
	gm.clear_diagnostics(&"broken")
	gm.register_command(&"schema", {"id": "schema", "title": "结构更新", "args": [{"id": "old", "label": "旧参数", "kind": "int", "default": 1}]}, _reject)
	gm.execute(&"schema")
	var old_schema_entry: Dictionary = gm.history().back()
	gm.unregister_owner(&"schema")
	gm.register_command(&"schema", {"id": "schema", "title": "结构更新", "args": [{"id": "new", "label": "新参数", "kind": "int", "default": 6}]}, _reject)
	form.emit_action(&"section", {"value": "__recent"})
	form.emit_action(&"history_select", {"sequence": old_schema_entry.sequence})
	_check((form.find_child("ReplayHistoryButton", true, false) as Button).disabled, "incompatible historical parameters must not replay silently")
	form.emit_action(&"history_load")
	_check((form.find_child("Arg_new", true, false) as LineEdit).text == "6" and not (form.find_child("ExecuteButton", true, false) as Button).disabled, "history load must remove obsolete parameters and apply current defaults")
	gm.unregister_owner(&"schema")
	form.emit_action(&"select", {"id": "demo.adjust"})
	form.emit_action(&"value", {"id": "amount", "value": "4"})
	await _frames()
	await _click(form.find_child("ExecuteButton", true, false) as Control)
	var entry: Dictionary = gm.history().back()
	var before: int = _total
	form.emit_action(&"section", {"value": "__recent"})
	form.emit_action(&"history_select", {"sequence": entry.sequence})
	await _frames()
	await _click(form.find_child("ReplayHistoryButton", true, false) as Control)
	_check(_total == before + 4, "history replay must execute its recorded parameters")
	await _click(form.find_child("LoadHistoryButton", true, false) as Control)
	_check((form.find_child("Arg_amount", true, false) as LineEdit).text == "4", "history load must restore parameters into editable fields")
	form.emit_action(&"select", {"id": "demo.reset"})
	await _frames()
	await _click(form.find_child("ExecuteCloseButton", true, false) as Control)
	_check(logic.is_open() and _total != 0, "execute-and-close must first request risk confirmation")
	_check((form.find_child("ConfirmationText", true, false) as Label).text.contains("不会删除游戏存档"), "custom confirmation consequences must be shown")
	await _click(form.find_child("ConfirmButton", true, false) as Control)
	_check(not logic.is_open() and _total == 0, "confirmed execute-and-close must execute once and close")
	logic.set_open_key(KEY_F2)
	await _key(KEY_F1)
	_check(not logic.is_open(), "rebound shortcut must not retain F1")
	await _key(KEY_F2)
	_check(logic.is_open(), "configured shortcut must open GM")
	logic.set_open_key(KEY_F1)
	form = logic.form()
	form.emit_action(&"select", {"id": "demo.adjust"})
	await _frames()


func _adjust(values: Dictionary) -> Dictionary:
	_calls += 1
	_total += int(values.amount)
	return {"ok": true, "message": "Sample total: %d" % _total, "data": {"total": _total, "target": values.target}}


func _exercise_window_controls() -> void:
	var logic: Variant = _app.gm_panel()
	var form: Variant = logic.form()
	var panel: Control = form.find_child("Panel", true, false)
	var handle: Control = form.find_child("HeaderDragHandle", true, false)
	_check(handle != null, "GM must expose a real title drag handle")
	_check((form.find_child("CloseButton", true, false) as Button).text == "关闭", "built-in close label must be Chinese")
	if handle == null:
		return
	var before: Vector2 = panel.position
	await _drag(handle, Vector2(65, 0))
	_check(panel.position.distance_to(before) > 20.0, "real mouse drag must move GM")
	var moved: Vector2 = panel.position
	for _index in range(30):
		await process_frame
	logic.refresh()
	_check(panel.position.distance_to(moved) < 2.0, "periodic refresh must preserve dragged position")
	await _type_text(form.find_child("Arg_amount", true, false) as LineEdit, "5")
	await _click(form.find_child("MinimizeButton", true, false) as Control)
	_check(logic.is_minimized() and logic.is_open(), "Hide must keep an open compact GM")
	_check(panel.size.y < 200.0, "compact GM must hide the expanded command editor")
	_check(_app.blocks_gameplay_input(), "compact GM must keep the YaoTou gameplay input policy")
	_check((form.find_child("InputMask", true, false) as ColorRect).color.a == 0.0, "compact GM must leave the game visible")
	moved = panel.position
	await _drag(form.find_child("HeaderDragHandle", true, false) as Control, Vector2(-35, 25))
	_check(panel.position.distance_to(moved) > 20.0, "compact title must also respond to real mouse dragging")
	await _capture("gm-compact.png")
	var old_total: int = _total
	await _click(form.find_child("CompactExecuteButton", true, false) as Control)
	_check(_total == old_total + 5, "compact execution must reuse edited parameters exactly once")
	form.emit_action(&"select", {"id": "demo.reset"})
	await _frames()
	old_total = _total
	await _click(form.find_child("CompactExecuteButton", true, false) as Control)
	_check(not logic.is_minimized() and _total == old_total, "compact risky execution must expand without executing")
	_check((form.find_child("ConfirmButton", true, false) as Button).is_visible_in_tree(), "risky compact command must show its normal confirmation")
	await _click(form.find_child("MinimizeButton", true, false) as Control)
	await _click(form.find_child("CompactExecuteButton", true, false) as Control)
	_check(_total == 0 and not logic.is_minimized(), "Hide must preserve pending confirmation for a second explicit compact execution")
	form.emit_action(&"select", {"id": "demo.adjust"})
	await _frames()
	panel = form.find_child("Panel", true, false)
	moved = panel.position
	await _key(KEY_F1)
	await _key(KEY_F1)
	form = logic.form()
	panel = form.find_child("Panel", true, false)
	_check(not logic.is_minimized() and panel.get_global_rect().get_center().distance_to(Vector2(root.size) * 0.5) < 2.0, "reopen must center the expanded window")
	form.emit_action(&"select", {"id": "demo.adjust"})
	await _frames()
	await _drag(form.find_child("HeaderDragHandle", true, false) as Control, Vector2(-4000, -4000))
	var header: Control = form.find_child("HeaderDragHandle", true, false)
	_check(Rect2(Vector2.ZERO, Vector2(root.size)).intersects(header.get_global_rect()), "dragging outside the viewport must leave the title reachable")
	await _drag(header, Vector2(root.size) * 0.5 - panel.get_global_rect().get_center())


func _drag(control: Control, delta: Vector2) -> void:
	var visible_rect: Rect2 = control.get_global_rect().intersection(Rect2(Vector2.ZERO, Vector2(root.size)))
	var start: Vector2 = visible_rect.get_center()
	var press := InputEventMouseButton.new()
	press.position = start
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await process_frame
	var motion := InputEventMouseMotion.new()
	motion.position = start + delta
	motion.relative = delta
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(motion)
	Input.flush_buffered_events()
	await process_frame
	var release := InputEventMouseButton.new()
	release.position = start + delta
	release.button_index = MOUSE_BUTTON_LEFT
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	await _frames()


func _reset(_values: Dictionary) -> Dictionary:
	_calls += 1
	_total = 0
	return {"ok": true, "message": "Sample context reset."}


func _reject(_values: Dictionary) -> Dictionary:
	return {"ok": false, "message": "Sample authority: this action is unavailable in the current phase."}


func _inspect_target(values: Dictionary) -> Dictionary:
	return {"ok": true, "message": "Selected: " + str(values.target)}


func _target_options(_id: StringName, values: Dictionary) -> Dictionary:
	return {"ok": true, "options": [{"value": "oak", "label": "Old oak"}] if values.get("region") == "forest" else [{"value": "well", "label": "Town well"}]}


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await _frames()


func _type_text(control: Variant, value: String) -> void:
	if not (control is LineEdit or control is TextEdit):
		_check(false, "parameter text control must exist")
		return
	control.grab_focus()
	control.select_all()
	for character: String in value:
		var event := InputEventKey.new()
		event.unicode = character.unicode_at(0)
		event.keycode = character.to_upper().unicode_at(0)
		event.pressed = true
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		# A real control edits its text before its deferred text_changed signal.
		# Refresh in that interval to guard against losing input or resetting the
		# caret when the panel receives its still-unchanged VM.
		_app.gm_panel().refresh()
		event = event.duplicate()
		event.pressed = false
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await process_frame
	await _frames()


func _click(control: Control) -> void:
	if control == null or not control.is_visible_in_tree():
		_check(false, "test button must exist and be visible")
		return
	var motion := InputEventMouseMotion.new()
	motion.position = control.get_global_rect().get_center()
	Input.parse_input_event(motion)
	var event := InputEventMouseButton.new()
	event.position = motion.position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	Input.parse_input_event(event)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await _frames()


func _frames() -> void:
	await process_frame
	await process_frame
	await physics_frame


func _capture(filename: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://" + filename
	_check(root.get_texture().get_image().save_png(path) == OK, "save visual capture " + filename)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _finish() -> void:
	if _app != null:
		_app.free()
	if _failures.is_empty():
		print("GM_RUNTIME_OK: service contracts, GUI execution, confirmation, dependent options, input lifecycle")
		quit(0)
	else:
		for failure: String in _failures:
			printerr("GM_TEST_FAILED: " + failure)
		quit(1)
