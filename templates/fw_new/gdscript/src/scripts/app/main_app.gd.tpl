extends "res://src/scripts/_fw/fw/rt/system/_app_root.gd"

const GameModeScript = preload("res://src/scripts/mode/game/game_mode.gd")
const GameContextScript = preload("res://src/scripts/mode/game/game_context.gd")
const Config = preload("res://src/scripts/_gen/_config.gd")


func on_app_ready() -> void:
	var game_config: Dictionary = Config.game_default_config()
	if game_config.is_empty():
		push_error("Game configuration is missing or invalid; startup cancelled.")
		return
	var context: Variant = GameContextScript.new()
	context.config.project_name = str(game_config.get("title", ""))
	context.config.subtitle = "Fw GDScript Scaffold"
	context.config.status_message = "Counter progress is saved on this device."
	switch_mode(GameModeScript.new(), context)
