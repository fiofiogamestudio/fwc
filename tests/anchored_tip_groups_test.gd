extends RefCounted

var _failures: Array[String] = []


func run(root: Window, groups: Script) -> Array[String]:
	_failures.clear()
	var holder := Control.new()
	root.add_child(holder)
	var left := _group(holder, Vector2(120, 50))
	var right := _group(holder, Vector2(156, 460))
	var bounds := Rect2(0, 0, 840, 340)
	var anchor := Rect2(330, 99, 125, 150)
	await root.get_tree().process_frame
	var layout: Dictionary = groups.apply(bounds, anchor, left, right, Vector2(200, 0), Vector2(140, 0))
	await root.get_tree().process_frame
	_check(layout.fits and layout.left_side == &"left" and layout.right_side == &"right", "Both groups use their natural sides")
	_check(left.size == Vector2(200, 50) and not left.get_v_scroll_bar().visible, "Short tip takes its preferred width and actual height")
	_check(right.get_v_scroll_bar().visible and right.size.x >= 156.0 + right.get_v_scroll_bar().size.x,
			"A vertically clipped group leaves room for its scrollbar beside a rigid item")
	_check(not left.get_rect().intersects(anchor) and not right.get_rect().intersects(anchor), "Neither group covers the anchor")
	_check(not groups.scroll_by(left, 1, true), "A fitting group lets the parent handle PageDown")
	_check(not groups.scroll_by(right, -1), "Wheel up at the top passes through")
	_check(groups.scroll_by(right, 1, false, 37) and right.scroll_vertical == 37, "An explicit wheel step scrolls the group")
	_check(groups.scroll_by(right, 1, true) and right.scroll_vertical > 37, "PageDown advances to the end")
	_check(not groups.scroll_by(right, 1, true), "PageDown at the bottom passes through")
	_check(groups.scroll_by(right, -1, true) and right.scroll_vertical == 0, "PageUp returns to the top")
	right.hide()
	layout = groups.apply(bounds, anchor, left, right)
	_check(layout.right == Rect2() and layout.left.has_area(), "A hidden group occupies no space")
	var left_body := left.get_child(0) as Control
	left_body.hide()
	layout = groups.apply(bounds, anchor, left, null)
	_check(layout.fits and layout.left == Rect2() and layout.right == Rect2(), "Hidden content and a null group are absent")
	left_body.show()
	left_body.custom_minimum_size = Vector2(120, 50.25)
	var short_bounds := Rect2(0, 0, 840, 74)
	var short_anchor := Rect2(330, 0, 125, 74)
	layout = groups.apply(short_bounds, short_anchor, left, null)
	await root.get_tree().process_frame
	_check(left.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER and not groups.scroll_by(left, 1),
			"A sub-pixel remainder neither draws a scrollbar nor consumes scroll inputs")
	var avoid := Rect2(0, 0, 205, 340)
	layout = groups.apply(bounds, Rect2(12, 45, 160, 120), left, null, Vector2(170, 0), Vector2.ZERO, 16, 12, avoid)
	_check(layout.fits and not left.get_rect().intersects(avoid), "Updating an edge anchor honors the reserved control")
	var label := Label.new()
	label.text = "A changing line of words that wraps at the available column width. ".repeat(2)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.remove_child(left_body)
	left_body.free()
	left.add_child(label)
	await _settle(root, groups, bounds, anchor, left, 290.0)
	var wide_height := left.size.y
	await _settle(root, groups, bounds, anchor, left, 155.0)
	_check(left.size.y > wide_height, "Width-dependent text is remeasured as its column narrows")
	holder.free()
	return _failures.duplicate()


func _settle(root: Window, groups: Script, bounds: Rect2, anchor: Rect2, group: ScrollContainer, width: float) -> void:
	for frame in 5:
		groups.apply(bounds, anchor, group, null, Vector2(width, 0))
		await root.get_tree().process_frame


func _group(parent: Control, minimum: Vector2) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var body := Control.new()
	body.custom_minimum_size = minimum
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	return scroll


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)
