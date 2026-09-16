extends "res://src/scripts/_fw/fw/rt/system/_base_system.gd"

const Config = preload("res://src/scripts/_gen/_config.gd")
const MAX_COUNT: int = 2147483647
const SAVE_PATH: String = "user://counter.cfg"
const SAVE_VERSION: int = 1
const MAX_SAVE_BYTES: int = 1024


func init(context: Variant) -> bool:
	if not super.init(context):
		return false
	var game_config: Dictionary = Config.game_default_config()
	if game_config.is_empty():
		push_error("Counter configuration could not be loaded.")
		return false
	var amount: Variant = game_config.get("increment_amount")
	if not amount is int or amount < 1 or amount > 1000:
		push_error("Counter increment_amount must be an integer between 1 and 1000.")
		return false
	_context.config.increment_amount = amount
	if not _load_count():
		return false
	_context.state.raw_view = {"count": _context.state.count}
	return true


func tick(_dt: float) -> void:
	if _context == null:
		return
	_context.state.raw_events = []
	var next_count: int = _context.state.count
	var intents: Array = _context.take_intents()
	for intent: Variant in intents:
		if not intent is Dictionary or intent.get("action") != &"increment":
			continue
		next_count = mini(MAX_COUNT, next_count + _context.config.increment_amount)
	if next_count == _context.state.count:
		return
	if not _save_count(next_count):
		return
	_context.state.count = next_count
	_context.state.raw_view = {"count": next_count}
	_context.state.raw_events = [{"type": &"count_changed", "count": next_count}]


func _load_count() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		_context.state.count = 0
		return true
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_error("Counter save could not be opened: %s" % FileAccess.get_open_error())
		return false
	var size: int = file.get_length()
	file.close()
	if size > MAX_SAVE_BYTES:
		push_error("Counter save exceeds its size limit.")
		return false
	var save: ConfigFile = ConfigFile.new()
	if save.load(SAVE_PATH) != OK:
		push_error("Counter save could not be read.")
		return false
	var version: Variant = save.get_value("counter", "version", null)
	var count: Variant = save.get_value("counter", "count", null)
	if not version is int or version != SAVE_VERSION or not count is int or count < 0 or count > MAX_COUNT:
		push_error("Counter save has an invalid version or count.")
		return false
	_context.state.count = count
	return true


func _save_count(count: int) -> bool:
	var save: ConfigFile = ConfigFile.new()
	save.set_value("counter", "version", SAVE_VERSION)
	save.set_value("counter", "count", count)
	var temporary_path: String = SAVE_PATH + ".tmp"
	var error: Error = save.save(temporary_path)
	if error == OK:
		error = DirAccess.rename_absolute(temporary_path, SAVE_PATH)
	if error != OK:
		push_error("Counter save could not be written: %s" % error)
		return false
	return true
