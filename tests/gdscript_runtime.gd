extends SceneTree

const Config = preload("res://scripts/_gen/_config.gd")
const ContextScript = preload("res://scripts/mode/game/system/game_system_context.gd")
const SystemScript = preload("res://scripts/mode/game/system/game_system.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error(message)


func _run() -> void:
	# Editor binaries always retain the editor feature, even with --headless.
	# The fixture packs amount=3, then changes source amount=7 without repacking.
	var editor: bool = OS.has_feature("editor")
	var expected_amount: int = 7 if editor else 3
	var active_config: Dictionary = Config.game_default_config()
	_check(active_config.get("increment_amount") == expected_amount, "Config selected the wrong source for the actual editor feature.")
	# Verify the real generated binary reader without pretending this is an export.
	var packed: Array = Config._load_game_bin()
	_check(packed.size() == 1 and packed[0].value.increment_amount == 3, "The packed configuration must retain amount=3.")
	var context: Variant = ContextScript.new()
	var system: Variant = SystemScript.new()
	var ready: bool = system.init(context)
	_check(ready, "GD gameplay system did not initialize.")
	if ready:
		var original: int = context.state.count
		context.request_increment()
		_check(context.state.count == original, "Submitting intent must not change authoritative count.")
		system.tick(0.016)
		_check(context.state.count == original + expected_amount, "Tick did not apply the configuration-driven increment.")
		_check(context.state.raw_view.count == context.state.count, "View did not reflect authoritative count.")
		_check(context.state.raw_events.size() == 1 and context.state.raw_events[0].count == context.state.count, "Count change event was not emitted.")
		_check(context.state.pending_intents.is_empty(), "Consumed intents were not cleared.")
		system.tick(0.016)
		_check(context.state.raw_events.is_empty(), "Event was replayed on an empty tick.")
		var saved: int = context.state.count
		system.shutdown()
		context = ContextScript.new()
		system = SystemScript.new()
		var restored: bool = system.init(context)
		_check(restored and context.state.count == saved, "A new system failed to restore the saved count.")
		system.shutdown()
	# Exercise the unmodified scene/form/logic route as well as direct boundaries.
	if _failures.is_empty():
		_check(change_scene_to_file("res://scenes/app/main.tscn") == OK, "Main scene could not be loaded.")
		await process_frame
		await process_frame
		var button: Button = root.find_child("RefreshButton", true, false) as Button
		var counter: Label = root.find_child("CounterLabel", true, false) as Label
		_check(button != null and counter != null, "Main form did not expose its counter controls.")
		if button != null and counter != null:
			var before: int = int(counter.text.get_slice(":", 1).strip_edges())
			button.pressed.emit()
			await process_frame
			await process_frame
			_check(counter.text == "Button pressed: %d" % (before + expected_amount), "UI intent did not update its displayed count.")
	print("GDSCRIPT_FEATURE editor=%s active_amount=%d packed_amount=3" % [editor, expected_amount])
	if _failures.is_empty():
		print("GDSCRIPT_RUNTIME_OK")
	quit(0 if _failures.is_empty() else 1)
