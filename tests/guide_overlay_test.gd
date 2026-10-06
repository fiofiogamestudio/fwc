extends RefCounted

var _failures: Array[String] = []
var _checks := 0
var _presses := 0


func run(tree: SceneTree, overlay_script: Script) -> String:
	var previous_size := tree.root.size
	tree.root.size = Vector2i(640, 360)
	var host := Control.new()
	host.size = Vector2(640, 360)
	var button := Button.new()
	button.position = Vector2(100, 100)
	button.size = Vector2(80, 40)
	button.pressed.connect(func() -> void: _presses += 1)
	host.add_child(button)
	var outside_button := Button.new()
	outside_button.position = Vector2(250, 100)
	outside_button.size = Vector2(80, 40)
	outside_button.pressed.connect(func() -> void: _presses += 1)
	host.add_child(outside_button)
	var overlay: Control = overlay_script.new()
	overlay.size = host.size
	host.add_child(overlay)
	tree.root.add_child(host)
	var options := {"target_rects": [Rect2(100, 100, 80, 40)], "target_ready": true,
		"passthrough_rects": [Rect2(540, 300, 80, 40)]}
	_check(overlay.present(options), "Valid overlay opens")
	_check(not overlay.blocks_pointer_at(Vector2(120, 120)), "Target is actionable")
	_check(overlay.blocks_pointer_at(Vector2(99, 120)), "One pixel outside target is blocked")
	_check(overlay.blocks_pointer_at(Vector2(180, 120)), "Right boundary stays exclusive")
	_check(not overlay.blocks_pointer_at(Vector2(560, 320)), "Explicit exit is reachable")
	options.feather = 100.0
	overlay.present(options)
	_check(overlay.blocks_pointer_at(Vector2(99, 120)), "Feather never widens legal input")
	await tree.process_frame
	await _click(tree, Vector2(120, 120))
	_check(_presses == 1, "Real target click reaches underlying button")
	await _click(tree, Vector2(260, 120))
	_check(_presses == 1, "Real click cannot activate a button outside the target")
	options.input_mode = "hover"
	overlay.present(options)
	_check(not overlay.blocks_pointer_at(Vector2(120, 120), false), "Hover passes through")
	_check(overlay.blocks_pointer_at(Vector2(120, 120)), "Hover mode rejects activation")
	await _click(tree, Vector2(120, 120))
	_check(_presses == 1, "Real hover-only click cannot activate button")
	options.input_mode = "target"
	overlay.present(options)
	var press := InputEventMouseButton.new()
	press.position = Vector2(120, 120)
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	tree.root.push_input(press, true)
	options.target_rects = [Rect2(300, 100, 80, 40)]
	overlay.present(options)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(220, 120)
	_check(not overlay.blocks_event(motion), "Legal drag survives target changes")
	press = press.duplicate()
	press.pressed = false
	_check(not overlay.blocks_event(press), "Legal release survives target changes")
	tree.root.push_input(press, true)
	await tree.process_frame
	_check(_presses == 2, "Captured release reaches original button after step change")
	_check(overlay.blocks_event(motion), "Release clears capture")
	press.pressed = true
	tree.root.push_input(press, true)
	options.target_rects = [Rect2(100, 100, 80, 40)]
	overlay.present(options)
	press = press.duplicate()
	press.pressed = false
	_check(overlay.blocks_event(press), "Outside-origin gesture cannot gain permission by step change")
	tree.root.push_input(press, true)
	options.input_mode = "hover"
	overlay.present(options)
	var touch := InputEventScreenTouch.new()
	touch.position = Vector2(120, 120)
	touch.pressed = true
	_check(overlay.blocks_event(touch), "Hover mode rejects touch")
	options.input_mode = "target"
	overlay.present(options)
	overlay._input(touch)
	options.target_rects = [Rect2(300, 100, 80, 40)]
	overlay.present(options)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(200, 120)
	drag.index = 0
	_check(not overlay.blocks_event(drag), "Touch capture survives target change")
	var other_touch := InputEventScreenTouch.new()
	other_touch.position = Vector2(200, 120)
	other_touch.index = 1
	other_touch.pressed = true
	_check(overlay.blocks_event(other_touch), "Second touch does not inherit first touch capture")
	touch.pressed = false
	_check(not overlay.blocks_event(touch), "Captured touch release is delivered")
	overlay._input(touch)
	_check(overlay.blocks_event(drag), "Touch release clears its own capture")
	options.target_rects = [Rect2(100, 100, 80, 40)]
	overlay.present(options)
	overlay.position = Vector2(10, 20)
	overlay.scale = Vector2(2, 2)
	var transformed := InputEventMouseButton.new()
	transformed.pressed = true
	transformed.position = Vector2(250, 260)
	_check(not overlay.blocks_event(transformed), "Viewport coordinates respect overlay transform")
	overlay.position = Vector2.ZERO
	overlay.scale = Vector2.ONE
	options.target_ready = false
	overlay.present(options)
	_check(not overlay.target_ready() and overlay.blocks_pointer_at(Vector2(120, 120)), "Unready target fails closed")
	_check(not overlay.blocks_pointer_at(Vector2(560, 320)), "Exit survives an unready target")
	options.target_ready = true
	options.mode = "full"
	overlay.present(options)
	_check(overlay.blocks_pointer_at(Vector2(120, 120)), "Full shade blocks target")
	options.mode = "hidden"
	options.input_mode = "blocked"
	overlay.present(options)
	_check(overlay.blocks_pointer_at(Vector2(120, 120)), "Hidden visual retains gate")
	_check(not overlay.get_node("GuideShade").visible, "Hidden mode hides only visual")
	options.mode = "spotlight"
	options.input_mode = "target"
	options.clear_rects = [Rect2(110, 110, 20, 20)]
	overlay.present(options)
	_check(overlay.blocks_pointer_at(Vector2(120, 120)), "Prompt blank never leaks through target")
	options.mode = "invalid"
	_check(not overlay.present(options) and overlay.blocks_pointer_at(Vector2(120, 120)), "Invalid mode fails closed")
	_check(not overlay.blocks_event(InputEventKey.new()), "Keyboard stays with host semantic gate")
	overlay.close()
	_check(not overlay.is_open() and not overlay.blocks_pointer_at(Vector2(120, 120)), "Close releases gate")
	await _click(tree, Vector2(120, 120))
	_check(_presses == 3, "Real click reaches button after close")
	host.free()
	tree.root.size = previous_size
	print("FGuideOverlay checks: %d; failures: %d" % [_checks, _failures.size()])
	return "\n".join(_failures)


func _click(tree: SceneTree, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	tree.root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	tree.root.push_input(event, true)
	await tree.process_frame


func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures.append(label)
