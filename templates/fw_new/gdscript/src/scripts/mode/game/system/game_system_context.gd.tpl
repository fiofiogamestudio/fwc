class_name GameSystemContext
extends RefCounted

const MAX_PENDING_INTENTS: int = 1024


class Refs extends RefCounted:
	pass


class Config extends RefCounted:
	var project_name: String = ""
	var subtitle: String = ""
	var status_message: String = ""
	var increment_amount: int = 1


class State extends RefCounted:
	var count: int = 0
	var pending_intents: Array = []
	var raw_view: Dictionary = {}
	var raw_events: Array = []


var refs: Refs = Refs.new()
var config: Config = Config.new()
var state: State = State.new()


func request_increment() -> void:
	if state.pending_intents.size() >= MAX_PENDING_INTENTS:
		push_warning("Too many pending counter operations.")
		return
	state.pending_intents.append({"action": &"increment"})


func take_intents() -> Array:
	var intents: Array = state.pending_intents
	state.pending_intents = []
	return intents
