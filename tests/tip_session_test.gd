extends RefCounted

var _failures: Array[String] = []


func run(session_script: Script) -> Array[String]:
	_failures.clear()
	var session = session_script.new()
	var updates: Array = []
	var movements: Array = []
	var dismissals: Array = []
	session.presented.connect(func(source: Variant, content: Variant, anchor: Variant) -> void:
		updates.append([source, content, anchor]))
	session.moved.connect(func(source: Variant, anchor: Variant) -> void:
		movements.append([source, anchor]))
	session.dismissed.connect(func() -> void: dismissals.append(true))

	session.show(&"first", "old text", Vector2.ZERO, 1.0)
	session.advance(0.25)
	session.show("first", "new text", Vector2.ONE, 4.0)
	session.refresh(&"first", "localized")
	session.move(&"first", Vector2(2, 3))
	_check(updates.is_empty() and movements.is_empty(), "pending content and motion stay offscreen")
	session.advance(0.75)
	_check(updates == [[&"first", "localized", Vector2(2, 3)]], "same owner retains elapsed time and latest data")

	session.move("first", Vector2(4, 5))
	session.refresh(&"first", "live")
	_check(movements == [[&"first", Vector2(4, 5)]] and updates.back() == [&"first", "live", Vector2(4, 5)], "visible refresh and relocation")

	session.show(&"second", "two", null, 1.0)
	_check(dismissals.size() == 1 and not session.is_visible(), "switch closes the previous visual immediately")
	_check(not session.hide(&"first") and not session.refresh("first", 7) and not session.move("first", 3), "late calls from a previous owner are ignored")
	session.advance(0.5)
	session.hide("second")
	session.advance(2.0)
	_check(updates.size() == 2 and dismissals.size() == 1 and session.current_owner() == null, "a cancelled pending request never appears")

	var node := Node.new()
	session.show(node, "node", Rect2())
	_check(session.is_visible() and session.is_current(node), "node owns an immediate request")
	updates.clear()
	node.free()
	session.advance(0.0)
	_check(dismissals.size() == 2 and session.current_owner() == null and not session.is_visible(), "released owner dismisses on maintenance")

	session.show(&"third", "visible")
	session.dismissed.connect(func() -> void: session.show(&"newest", "latest"), CONNECT_ONE_SHOT)
	session.show(&"interrupted", "stale")
	_check(session.is_current(&"newest") and updates == [[&"third", "visible", null], [&"newest", "latest", null]], "reentrant dismissal preserves the newest presentation")
	session.clear()
	session.clear()
	_check(dismissals.size() == 4 and not session.is_visible(), "clearing an empty session emits no duplicate dismissal")
	_check(not session.show(null, "bad") and not session.show("", "bad"), "invalid owners do not open a request")

	var next_owner := Node.new()
	session.show(&"held", "open")
	session.dismissed.connect(func() -> void: next_owner.free(), CONNECT_ONE_SHOT)
	var shown_before := updates.size()
	session.show(next_owner, "destroyed during transition")
	_check(not session.is_visible() and updates.size() == shown_before, "released replacement never presents")
	return _failures


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
