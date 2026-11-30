class_name FAnchoredTipGroups
extends RefCounted

const BoxLayout = preload("../layout/_anchored_box_layout.gd")

# Godot's range and Control geometry can differ by a fraction of a pixel.
const _PIXEL_TOLERANCE := 0.5


## Arrange the visible content of two vertical scroll containers in their common parent's coordinates.
## A null or hidden group, or a group without visible content, contributes no rectangle.
## Call again when an anchor, viewport or content minimum size changes (including after text reflows).
static func apply(bounds: Rect2, anchor: Rect2, left: ScrollContainer, right: ScrollContainer,
		preferred_widths := Vector2.ZERO, minimum_widths := Vector2.ZERO, gap := 16.0,
		edge_padding := 12.0, avoid_rect := Rect2(), minimum_heights := Vector2(24, 24)) -> Dictionary:
	var left_size := _content_size(left)
	var right_size := _content_size(right)
	var minimum := Vector2(left_size.x, right_size.x).max(minimum_widths)
	var left_wanted := _preferred(left_size, preferred_widths.x, minimum.x)
	var right_wanted := _preferred(right_size, preferred_widths.y, minimum.y)
	var layout := BoxLayout.solve(bounds, anchor, left_wanted, right_wanted, gap, edge_padding,
			minimum, avoid_rect, minimum_heights)
	# A clipped rigid item still needs its full width beside the scrollbar.
	var bars := Vector2(_bar_width(left, left_size, layout.left), _bar_width(right, right_size, layout.right))
	if not bars.is_zero_approx():
		left_wanted.x += bars.x
		right_wanted.x += bars.y
		layout = BoxLayout.solve(bounds, anchor, left_wanted, right_wanted, gap, edge_padding,
				minimum + bars, avoid_rect, minimum_heights)
	_place(left, layout.left, left_size)
	_place(right, layout.right, right_size)
	return layout


## Return true only when the requested wheel step or page actually changes the scroll offset.
static func scroll_by(group: ScrollContainer, direction: int, page := false, step := 60.0) -> bool:
	if group == null or not group.is_visible_in_tree() or direction == 0:
		return false
	var bar := group.get_v_scroll_bar()
	var distance := bar.page if page else step
	if distance <= 0.0 or bar.max_value - bar.page - bar.min_value <= _PIXEL_TOLERANCE:
		return false
	var previous := group.scroll_vertical
	group.scroll_vertical += signi(direction) * maxi(1, roundi(distance))
	return group.scroll_vertical != previous


static func _content_size(group: ScrollContainer) -> Vector2:
	if group == null or not group.visible:
		return Vector2.ZERO
	# Godot exposes its internal scrollbars separately. Measure the user content only.
	for node in group.get_children():
		var content := node as Control
		if content != null and content.visible and not content.top_level:
			var measured := content.get_combined_minimum_size()
			if measured.y > 0.0:
				var extent := measured + group.get_theme_stylebox(&"panel").get_minimum_size()
				return Vector2(ceilf(extent.x), extent.y)
	return Vector2.ZERO


static func _preferred(measured: Vector2, preferred_width: float, minimum_width: float) -> Vector2:
	if measured == Vector2.ZERO:
		return Vector2.ZERO
	return Vector2(maxf(measured.x, maxf(minimum_width, preferred_width)), measured.y)


static func _bar_width(group: ScrollContainer, measured: Vector2, rect: Rect2) -> float:
	if group == null or not rect.has_area() or rect.size.y + _PIXEL_TOLERANCE >= measured.y:
		return 0.0
	return ceilf(group.get_v_scroll_bar().get_combined_minimum_size().x)


static func _place(group: ScrollContainer, rect: Rect2, measured: Vector2) -> void:
	if group == null or not group.visible:
		return
	var overflow := rect.has_area() and rect.size.y + _PIXEL_TOLERANCE < measured.y
	group.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if overflow else ScrollContainer.SCROLL_MODE_SHOW_NEVER
	group.position = rect.position
	group.size = rect.size
