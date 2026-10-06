class_name FGuideOverlay
extends Control

## Presentation-only guide gate. All rectangles use this Control's local coordinates.
## The host owns target discovery, semantic actions, keyboard gates and progression.
const _SHADER_CODE := """
shader_type canvas_item;
render_mode unshaded;
uniform vec4 shade_color : source_color = vec4(0.015, 0.025, 0.045, 0.78);
uniform vec2 extent = vec2(1.0);
uniform vec4 holes[16];
uniform int hole_count = 0;
uniform float feather = 16.0;
uniform float corner_radius = 12.0;
void fragment() {
    vec2 p = UV * extent;
    float coverage = 1.0;
    for (int i = 0; i < 16; i++) {
        if (i >= hole_count) { break; }
        vec2 half_size = holes[i].zw * 0.5;
        float radius = min(corner_radius, min(half_size.x, half_size.y));
        vec2 q = abs(p - holes[i].xy - half_size) - half_size + vec2(radius);
        float distance = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
        float edge = max(min(feather, min(half_size.x, half_size.y) * 0.8), 0.01);
        coverage = min(coverage, smoothstep(-edge, edge, distance));
    }
    COLOR = vec4(shade_color.rgb, shade_color.a * coverage);
}
"""

var _open := false
var _targetReady := false
var _mode := "full"
var _inputMode := "blocked"
var _targetRects: Array[Rect2] = []
var _clearRects: Array[Rect2] = []
var _passthroughRects: Array[Rect2] = []
var _visual: ColorRect
var _material: ShaderMaterial
var _mouseGestures: Dictionary = {}
var _touchGestures: Dictionary = {}


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_force_pass_scroll_events = false
	focus_mode = Control.FOCUS_NONE
	set_process_input(false)
	resized.connect(_sync_visual)


func present(options: Dictionary) -> bool:
	_ensure_visual()
	_mode = str(options.get("mode", "spotlight"))
	_inputMode = str(options.get("input_mode", "target"))
	_targetRects = _rects(options.get("target_rects", []))
	_clearRects = _rects(options.get("clear_rects", []))
	_passthroughRects = _rects(options.get("passthrough_rects", []))
	var valid := _mode in ["spotlight", "full", "hidden"] and _inputMode in ["target", "hover", "blocked"]
	valid = valid and _targetRects.size() + _clearRects.size() <= 16
	_targetReady = valid and options.get("target_ready", false) == true and not _targetRects.is_empty()
	if not valid:
		_mode = "full"
		_inputMode = "blocked"
		_clearRects.clear()
	_material.set_shader_parameter("shade_color", options.get("shade_color", Color(0.015, 0.025, 0.045, 0.78)))
	_material.set_shader_parameter("feather", maxf(0.0, float(options.get("feather", 16.0))))
	_material.set_shader_parameter("corner_radius", maxf(0.0, float(options.get("corner_radius", 12.0))))
	_open = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process_input(true)
	_sync_visual()
	return valid


func close() -> void:
	_open = false
	_targetReady = false
	_targetRects.clear()
	_clearRects.clear()
	_passthroughRects.clear()
	_mouseGestures.clear()
	_touchGestures.clear()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process_input(false)
	visible = false


func is_open() -> bool:
	return _open


func target_ready() -> bool:
	return _open and _targetReady


func blocks_pointer_at(local_point: Vector2, activation: bool = true) -> bool:
	if not _open or not Rect2(Vector2.ZERO, size).has_point(local_point):
		return false
	if _contains(_passthroughRects, local_point):
		return false
	# Clear prompt regions remain input blockers, even when they overlap a target.
	if _contains(_clearRects, local_point):
		return true
	if _targetReady and _mode != "full" and _contains(_targetRects, local_point):
		if _inputMode == "target" or (_inputMode == "hover" and not activation):
			return false
	return true


func blocks_event(event: InputEvent) -> bool:
	if not _open:
		return false
	if event is InputEventMouseButton and not event.pressed and _mouseGestures.has(event.button_index):
		return not _mouseGestures[event.button_index]
	if event is InputEventMouseMotion and not _mouseGestures.is_empty():
		return not _mouseGestures.values().has(true)
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) and _touchGestures.has(event.index):
		return not _touchGestures[event.index]
	var point: Vector2
	var activation := true
	if event is InputEventMouse:
		point = event.position
		activation = not (event is InputEventMouseMotion)
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		point = event.position
	else:
		return false
	return blocks_pointer_at(get_global_transform_with_canvas().affine_inverse() * point, activation)


func _input(event: InputEvent) -> void:
	# Runs before GUI and _unhandled_input, including hover-only apertures.
	if not is_visible_in_tree():
		return
	# Let GUI hit testing update mouse enter/exit when no gesture owns the pointer.
	# _has_point and MOUSE_FILTER_STOP still stop blocked motion before unhandled input.
	if event is InputEventMouseMotion and _mouseGestures.is_empty():
		return
	var blocked := blocks_event(event)
	# Preserve the legal gesture origin when a successful press advances the guide.
	# Scroll wheel presses have no matching release and must never capture a gesture.
	if event is InputEventMouseButton and event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		if event.pressed:
			_mouseGestures[event.button_index] = not blocked
		else:
			_mouseGestures.erase(event.button_index)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touchGestures[event.index] = not blocked
		else:
			_touchGestures.erase(event.index)
	if blocked:
		get_viewport().set_input_as_handled()


func _has_point(point: Vector2) -> bool:
	return blocks_pointer_at(point, false)


func _gui_input(_event: InputEvent) -> void:
	accept_event()


func _ensure_visual() -> void:
	if is_instance_valid(_visual):
		return
	var shader := Shader.new()
	shader.code = _SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = shader
	_visual = ColorRect.new()
	_visual.name = "GuideShade"
	_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visual.material = _material
	add_child(_visual)
	_visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _sync_visual() -> void:
	if not is_instance_valid(_visual):
		return
	_visual.visible = _open and _mode != "hidden"
	_material.set_shader_parameter("extent", size)
	var holes := PackedVector4Array()
	if _mode == "spotlight" and _targetReady:
		for rect: Rect2 in _targetRects:
			holes.append(Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	for rect: Rect2 in _clearRects:
		holes.append(Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	_material.set_shader_parameter("hole_count", holes.size())
	holes.resize(16)
	_material.set_shader_parameter("holes", holes)


func _rects(value: Variant) -> Array[Rect2]:
	var result: Array[Rect2] = []
	if value is Array:
		for item: Variant in value:
			if item is Rect2 and item.position.is_finite() and item.size.is_finite() and item.size.x > 0.0 and item.size.y > 0.0:
				result.append(item)
	return result


func _contains(rects: Array[Rect2], point: Vector2) -> bool:
	for rect: Rect2 in rects:
		if rect.has_point(point):
			return true
	return false
