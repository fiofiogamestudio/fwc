@tool
class_name FMeasuredBoxFlow
extends Container

## Packs visible controls in scene order, using the actual sizes of text,
## icons or previews. A vertical ScrollContainer can use the reported height.
@export_range(0, 128, 1, "or_greater") var column_gap := 8.0:
	set(value):
		column_gap = maxf(0.0, value)
		_relayout()
@export_range(0, 128, 1, "or_greater") var row_gap := 8.0:
	set(value):
		row_gap = maxf(0.0, value)
		_relayout()
## Zero allows as many boxes as will fit.
@export_range(0, 32, 1, "or_greater") var maximum_columns := 0:
	set(value):
		maximum_columns = maxi(0, value)
		_relayout()
## Share the unused width of each row, for example for wrapping text panels.
@export var expand_items := false:
	set(value):
		expand_items = value
		_relayout()


func _get_minimum_size() -> Vector2:
	return _layout(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_layout(true)
		update_minimum_size()
	elif what == NOTIFICATION_RESIZED or what == NOTIFICATION_LAYOUT_DIRECTION_CHANGED:
		_relayout()


func _relayout() -> void:
	update_minimum_size()
	queue_sort()


func _layout(place: bool) -> Vector2:
	var row: Array[Control] = []
	var row_width := 0.0
	var row_height := 0.0
	var minimum_width := 0.0
	var y := 0.0
	for node in get_children():
		var box := node as Control
		if box == null or not box.visible or box.top_level:
			continue
		var measured := box.get_combined_minimum_size()
		minimum_width = maxf(minimum_width, measured.x)
		if not row.is_empty() and ((maximum_columns > 0 and row.size() >= maximum_columns)
				or row_width + column_gap + measured.x > size.x):
			if place:
				_place_row(row, row_width, y)
			y += row_height + row_gap
			row.clear()
			row_width = 0.0
			row_height = 0.0
		if not row.is_empty():
			row_width += column_gap
		row.append(box)
		row_width += measured.x
		row_height = maxf(row_height, measured.y)
	if place and not row.is_empty():
		_place_row(row, row_width, y)
	return Vector2(minimum_width, y + row_height)


func _place_row(row: Array[Control], measured_width: float, y: float) -> void:
	var remainder := maxf(0.0, size.x - measured_width) if expand_items else 0.0
	var x := 0.0
	var rtl := is_layout_rtl()
	for index in row.size():
		var box := row[index]
		var extent := box.get_combined_minimum_size()
		# Split integer pixels without leaving a gap at the trailing edge.
		extent.x += roundf(remainder * (index + 1) / row.size()) - roundf(remainder * index / row.size())
		var left := size.x - x - extent.x if rtl else x
		fit_child_in_rect(box, Rect2(Vector2(left, y), extent))
		x += extent.x + column_gap
