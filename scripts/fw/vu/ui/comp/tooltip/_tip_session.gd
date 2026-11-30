class_name FTipSession
extends RefCounted

## One hover or explicit inspection owns a shared tooltip presentation.
## The host supplies content, anchor data and unscaled elapsed seconds.
## Objects are held weakly. Strings identify stable targets without a node.
signal presented(source: Variant, content: Variant, anchor: Variant)
signal moved(source: Variant, anchor: Variant)
signal dismissed()

var _source: Variant
var _content: Variant
var _anchor: Variant
var _remaining := 0.0
var _visible := false
var _generation := 0


func current_owner() -> Variant:
	if _source is WeakRef:
		return _source.get_ref()
	return _source


func is_current(source: Variant) -> bool:
	if not _valid_source(source):
		return false
	if _source is WeakRef:
		return typeof(source) == TYPE_OBJECT and _source.get_ref() == source
	return _source != null and typeof(source) != TYPE_OBJECT and _source == StringName(source)


func is_visible() -> bool:
	return _visible and current_owner() != null


## Re-entering the same target updates the content and anchor without restarting
## its hold time. Replacing a visible target dismisses it before presentation.
func show(source: Variant, content: Variant, anchor: Variant = null, delay: float = 0.0) -> bool:
	if not _valid_source(source):
		return false
	if is_current(source):
		_anchor = anchor
		return refresh(source, content)
	var was_visible := _visible
	_generation += 1
	var generation := _generation
	_source = weakref(source) if typeof(source) == TYPE_OBJECT else StringName(source)
	_content = content
	_anchor = anchor
	_remaining = maxf(delay, 0.0) if is_finite(delay) else 0.0
	_visible = false
	if was_visible:
		dismissed.emit()
	# A dismissal handler can open or cancel a different request.
	if generation == _generation and not _visible:
		if current_owner() == null:
			clear()
		elif _remaining <= 0.0:
			_present()
	return true


func refresh(source: Variant, content: Variant) -> bool:
	if not is_current(source):
		return false
	_content = content
	if _visible:
		presented.emit(current_owner(), _content, _anchor)
	return true


func move(source: Variant, anchor: Variant) -> bool:
	if not is_current(source):
		return false
	_anchor = anchor
	if _visible:
		moved.emit(current_owner(), _anchor)
	return true


func hide(source: Variant) -> bool:
	if not is_current(source):
		return false
	clear()
	return true


## Teardown or a modal transition can release the entire session.
func clear() -> void:
	var was_visible := _visible
	_generation += 1
	_source = null
	_content = null
	_anchor = null
	_remaining = 0.0
	_visible = false
	if was_visible:
		dismissed.emit()


func advance(delta: float) -> void:
	if _source == null:
		return
	if current_owner() == null:
		clear()
	elif not _visible and is_finite(delta) and delta > 0.0:
		_remaining = maxf(0.0, _remaining - delta)
		if _remaining <= 0.0:
			_present()


func _present() -> void:
	_visible = true
	presented.emit(current_owner(), _content, _anchor)


func _valid_source(source: Variant) -> bool:
	match typeof(source):
		TYPE_OBJECT: return is_instance_valid(source)
		TYPE_STRING, TYPE_STRING_NAME: return not str(source).is_empty()
		_: return false
