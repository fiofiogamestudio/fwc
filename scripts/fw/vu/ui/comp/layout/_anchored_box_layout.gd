class_name FAnchoredBoxLayout
extends RefCounted

const _SIDES := [&"left", &"right", &"top", &"bottom"]

## All rectangles use one canvas coordinate space. A zero-sized group is absent.
## The returned rectangles describe visible windows; the caller owns scrolling.
static func solve(bounds: Rect2, anchor: Rect2, left_size: Vector2, right_size: Vector2,
		gap: float = 16.0, edge_padding: float = 12.0, minimum_widths: Vector2 = Vector2.ZERO,
		avoid_rect: Rect2 = Rect2(), minimum_heights: Vector2 = Vector2(24, 24)) -> Dictionary:
	var best := {"left": Rect2(), "right": Rect2(), "left_side": &"", "right_side": &"", "fits": false}
	var left := left_size.max(Vector2.ZERO)
	var right := right_size.max(Vector2.ZERO)
	if left.x * left.y == 0.0:
		left = Vector2.ZERO
	if right.x * right.y == 0.0:
		right = Vector2.ZERO
	if left == Vector2.ZERO and right == Vector2.ZERO:
		best.fits = true
		return best
	var outer := bounds.abs()
	if not outer.has_area():
		return best
	var area := outer.grow(-maxf(0.0, edge_padding))
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		area = outer
	var focus := anchor.abs()
	var spacer := maxf(0.0, gap)
	var minimum := Vector2(
		minf(minimum_widths.x, left.x) if minimum_widths.x > 0 else left.x,
		minf(minimum_widths.y, right.x) if minimum_widths.y > 0 else right.x)
	var min_left := Vector2(minimum.x, minf(left.y, maxf(1.0, minimum_heights.x)))
	var min_right := Vector2(minimum.y, minf(right.y, maxf(1.0, minimum_heights.y)))
	var reserved := avoid_rect.abs().intersection(area)
	var primary := _bands(area, focus, spacer)
	var preferred_left := _best_in_band(primary[&"left"], focus, &"left", left, min_left, reserved)
	var preferred_right := _best_in_band(primary[&"right"], focus, &"right", right, min_right, reserved)
	# Width or text changes should not send a readable panel across its anchor.
	# The authored horizontal bands are disjoint, so they can be measured independently.
	if _readable(preferred_left, left, min_left) and _readable(preferred_right, right, min_right):
		return {"left": preferred_left, "right": preferred_right,
			"left_side": &"left" if left != Vector2.ZERO else &"",
			"right_side": &"right" if right != Vector2.ZERO else &"", "fits": true}
	var borders: Array[Rect2] = [focus]
	if reserved.has_area():
		borders.append(focus.merge(reserved))
	var best_score := INF
	for border in borders:
		var bands := _bands(area, border, spacer)
		for first: StringName in ([&""] if left == Vector2.ZERO else _SIDES):
			for second: StringName in ([&""] if right == Vector2.ZERO else [&"right", &"left", &"top", &"bottom"]):
				var rects: Array[Rect2] = []
				if first == second:
					# Stacking preserves input order. A row is also an option on
					# a wide but short side, where stacking would hide content.
					var regions := _free_regions(bands[first], reserved)
					for free: Rect2 in regions:
						rects.append_array(_together(free, focus, first, left, right, min_left, min_right, spacer, false))
						rects.append_array(_together(free, focus, first, left, right, min_left, min_right, spacer, true))
					if regions.size() > 1:
						rects.append_array(_separate_regions(regions, focus, first, left, right, spacer))
				else:
					rects.append(_best_in_band(bands[first], focus, first, left, min_left, reserved))
					rects.append(_best_in_band(bands[second], focus, second, right, min_right, reserved))
				for i in range(0, rects.size(), 2):
					var a := rects[i]
					var b := rects[i + 1]
					if a.has_area() and b.has_area() and a.intersects(b):
						continue
					if _blocked(a, focus, reserved) or _blocked(b, focus, reserved):
						continue
					var fit_a := _readable(a, left, min_left)
					var fit_b := _readable(b, right, min_right)
					var score := _loss(a, left, fit_a) + _loss(b, right, fit_b) + _side_cost(first, &"left") + _side_cost(second, &"right")
					if score < best_score:
						best_score = score
						best = {"left": a, "right": b, "left_side": first, "right_side": second, "fits": fit_a and fit_b}
						if score == 0.0:
							return best
	return best


static func _bands(area: Rect2, occupied: Rect2, gap: float) -> Dictionary:
	var l := clampf(occupied.position.x - gap, area.position.x, area.end.x)
	var r := clampf(occupied.end.x + gap, area.position.x, area.end.x)
	var t := clampf(occupied.position.y - gap, area.position.y, area.end.y)
	var b := clampf(occupied.end.y + gap, area.position.y, area.end.y)
	return {&"": Rect2(), &"left": Rect2(area.position, Vector2(l - area.position.x, area.size.y)),
			&"right": Rect2(Vector2(r, area.position.y), Vector2(area.end.x - r, area.size.y)),
			&"top": Rect2(area.position, Vector2(area.size.x, t - area.position.y)),
			&"bottom": Rect2(Vector2(area.position.x, b), Vector2(area.size.x, area.end.y - b))}


static func _free_regions(band: Rect2, avoid: Rect2) -> Array[Rect2]:
	if not band.has_area() or not avoid.has_area() or not band.intersects(avoid):
		return [band]
	var cut := band.intersection(avoid)
	return [Rect2(band.position, Vector2(cut.position.x - band.position.x, band.size.y)),
		Rect2(Vector2(cut.end.x, band.position.y), Vector2(band.end.x - cut.end.x, band.size.y)),
		Rect2(band.position, Vector2(band.size.x, cut.position.y - band.position.y)),
		Rect2(Vector2(band.position.x, cut.end.y), Vector2(band.size.x, band.end.y - cut.end.y))]


static func _best_in_band(band: Rect2, anchor: Rect2, side: StringName, wanted: Vector2, minimum: Vector2, avoid: Rect2) -> Rect2:
	if wanted == Vector2.ZERO or not band.has_area():
		return Rect2()
	var natural := _place(band, anchor, side, wanted)
	if not avoid.has_area() or not natural.intersects(avoid):
		return natural
	var best := Rect2()
	var best_loss := INF
	var best_distance := INF
	for free: Rect2 in _free_regions(band, avoid):
		if not free.has_area():
			continue
		var rect := _place(free, anchor, side, wanted)
		var loss := _loss(rect, wanted, _readable(rect, wanted, minimum))
		var distance := rect.get_center().distance_squared_to(natural.get_center())
		if loss < best_loss or (is_equal_approx(loss, best_loss) and distance < best_distance):
			best = rect
			best_loss = loss
			best_distance = distance
	return best


static func _place(band: Rect2, anchor: Rect2, side: StringName, wanted: Vector2) -> Rect2:
	var size := wanted.min(band.size)
	if size.x <= 0.0 or size.y <= 0.0:
		return Rect2()
	var pos := anchor.get_center() - size * 0.5
	match side:
		&"left": pos.x = band.end.x - size.x
		&"right": pos.x = band.position.x
		&"top": pos.y = band.end.y - size.y
		&"bottom": pos.y = band.position.y
	pos = pos.clamp(band.position, band.end - size)
	return Rect2(pos, size)


static func _together(band: Rect2, anchor: Rect2, side: StringName, left: Vector2, right: Vector2,
		min_left: Vector2, min_right: Vector2, gap: float, horizontal: bool) -> Array[Rect2]:
	var axis := 0 if horizontal else 1
	var available := band.size[axis] - gap
	var first_min := min_left[axis]
	var second_min := min_right[axis]
	if available < first_min + second_min or not band.has_area():
		return []
	var a := left.min(band.size)
	var b := right.min(band.size)
	if a[axis] + b[axis] > available:
		# Give short groups their natural size, then divide the remaining space.
		var lower := maxf(first_min, available - b[axis])
		var upper := minf(a[axis], available - second_min)
		a[axis] = clampf(available * 0.5, lower, upper)
		b[axis] = available - a[axis]
	var group := a.max(b)
	group[axis] = a[axis] + gap + b[axis]
	var origin := _place(band, anchor, side, group).position
	var second := origin
	second[axis] += a[axis] + gap
	var first_pos := origin
	if not horizontal and side == &"left":
		first_pos.x += group.x - a.x
		second.x += group.x - b.x
	return [Rect2(first_pos, a), Rect2(second, b)]


static func _blocked(rect: Rect2, focus: Rect2, reserved: Rect2) -> bool:
	return rect.has_area() and ((focus.has_area() and rect.intersects(focus))
		or (reserved.has_area() and rect.intersects(reserved)))


## A reserved strip may split a single usable side into two complete panels.
static func _separate_regions(regions: Array[Rect2], anchor: Rect2, side: StringName,
		left: Vector2, right: Vector2, gap: float) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for first in regions:
		if not first.has_area():
			continue
		var a := _place(first, anchor, side, left)
		for second in regions:
			if not second.has_area() or first == second:
				continue
			var b := _place(second, anchor, side, right)
			if a.end.y + gap <= b.position.y or a.end.x + gap <= b.position.x:
				result.append(a)
				result.append(b)
	return result


static func _readable(rect: Rect2, wanted: Vector2, minimum: Vector2) -> bool:
	return wanted == Vector2.ZERO or (rect.has_area() and rect.size.x + 0.001 >= minimum.x and rect.size.y + 0.001 >= minimum.y)


static func _loss(rect: Rect2, wanted: Vector2, fits: bool) -> float:
	if wanted == Vector2.ZERO:
		return 0.0
	var width_loss := 1.0 - rect.size.x / wanted.x
	var height_loss := 1.0 - rect.size.y / wanted.y
	return (0.0 if fits else 10000.0) + width_loss * 32.0 + height_loss * 12.0


static func _side_cost(side: StringName, preferred: StringName) -> float:
	if side == &"" or side == preferred:
		return 0.0
	return 3.0 if side == &"left" or side == &"right" else 6.0
