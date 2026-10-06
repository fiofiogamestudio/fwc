class_name FGuideSession
extends RefCounted

## Data-only guide progression. The host resolves targets, gates inputs and owns persistence.

const _MAX_DEPTH := 32
const _MAX_ITEMS := 10000
const _MAX_VERSION := 9007199254740991

var status: String:
	get:
		return _status

var error: String:
	get:
		return _error

var _status := "idle"
var _error := ""
var _definition: Dictionary = {}
var _step_index := -1


func configure(definition: Dictionary) -> bool:
	_definition.clear()
	_step_index = -1
	_status = "invalid"
	if not _plain_data(definition):
		_error = "Definition must contain bounded JSON-compatible data."
		return false
	var normalized: Dictionary = _normalize_keys(definition)
	_error = _validate_definition(normalized)
	if not _error.is_empty():
		return false
	_definition = normalized
	_definition["version"] = int(normalized["version"])
	for step: Dictionary in _definition["steps"]:
		if not step.has("pause_simulation"):
			step["pause_simulation"] = false
	_status = "idle"
	return true


func start(saved: Dictionary = {}) -> bool:
	if _definition.is_empty():
		_status = "invalid"
		_error = "Configure a valid definition before starting."
		return false
	_error = ""
	_status = "active"
	_step_index = 0
	# Unsupported, stale or malformed saves restart. They never complete a new definition.
	if not _plain_data(saved):
		return true
	var normalized: Dictionary = _normalize_keys(saved)
	if not _valid_saved(normalized):
		return true
	var saved_status: String = normalized["status"]
	if saved_status == "completed" or saved_status == "skipped":
		_status = saved_status
		_step_index = -1
	elif saved_status == "active":
		for index in range(_definition["steps"].size()):
			if _definition["steps"][index]["id"] == normalized["step_id"]:
				_step_index = index
				break
	return true


func current() -> Dictionary:
	if _status != "active":
		return {}
	return _definition["steps"][_step_index].duplicate(true)


func allows(action: String, payload: Dictionary = {}) -> bool:
	if action == "guide_cancel":
		return true
	if _status == "invalid":
		return false
	if _status != "active":
		return true
	if not _plain_data(payload):
		return false
	var normalized: Dictionary = _normalize_keys(payload)
	var step: Dictionary = _definition["steps"][_step_index]
	for rule: Dictionary in step["allow"]:
		if rule["action"] == action and _matches(rule.get("payload", {}), normalized):
			return true
	return false


func observe(facts: Dictionary) -> bool:
	if _status != "active" or not _plain_data(facts):
		return false
	var step: Dictionary = _definition["steps"][_step_index]
	if not _matches(step["complete"], _normalize_keys(facts)):
		return false
	# One authoritative observation advances at most one step, even if later facts match.
	_step_index += 1
	if _step_index == _definition["steps"].size():
		_status = "completed"
		_step_index = -1
	return true


func skip() -> void:
	if _status == "active":
		_status = "skipped"
		_step_index = -1


func snapshot() -> Dictionary:
	return {
		"guide_id": _definition.get("id", ""),
		"version": _definition.get("version", 0),
		"status": _status,
		"step_id": _definition["steps"][_step_index]["id"] if _status == "active" else "",
	}


func _validate_definition(definition: Dictionary) -> String:
	if not _plain_data(definition):
		return "Definition must contain bounded JSON-compatible data."
	if not _keys(definition, ["id", "version", "steps"], ["id", "version", "steps"]):
		return "Definition requires only id, version and steps."
	if not _identifier(definition["id"]) or not _version(definition["version"]):
		return "Definition id or positive integer version is invalid."
	if not (definition["steps"] is Array) or definition["steps"].is_empty():
		return "Definition requires a nonempty steps array."
	var seen: Dictionary = {}
	for raw_step: Variant in definition["steps"]:
		if not (raw_step is Dictionary):
			return "Each step must be a dictionary."
		var step: Dictionary = raw_step
		if not _keys(step, ["id", "target", "prompt", "allow", "complete", "title", "pause_simulation"], ["id", "target", "prompt", "allow", "complete"]):
			return "Step has missing or unsupported fields."
		if not _identifier(step["id"]) or seen.has(step["id"]):
			return "Step ids must be nonempty and unique."
		seen[step["id"]] = true
		if not _identifier(step["target"]):
			return "Step target must be a nonempty identifier."
		if not _text(step["prompt"]) or (step.has("title") and not _text(step["title"])):
			return "Step prompt and optional title must be nonempty strings."
		if step.has("pause_simulation") and not (step["pause_simulation"] is bool):
			return "Step pause_simulation must be boolean."
		if not (step["complete"] is Dictionary) or step["complete"].is_empty():
			return "Step complete must contain at least one fact."
		if not (step["allow"] is Array):
			return "Step allow must be an array."
		for raw_rule: Variant in step["allow"]:
			if not (raw_rule is Dictionary):
				return "Each allow rule must be a dictionary."
			var rule: Dictionary = raw_rule
			if not _keys(rule, ["action", "payload"], ["action"]) or not _identifier(rule["action"]):
				return "Allow rule requires an action and optional payload."
			if rule.has("payload") and not (rule["payload"] is Dictionary):
				return "Allow payload must be a dictionary."
	return ""


func _valid_saved(saved: Dictionary) -> bool:
	if not _plain_data(saved) or not _keys(saved, ["guide_id", "version", "status", "step_id"], ["guide_id", "version", "status", "step_id"]):
		return false
	if not (saved["guide_id"] is String) or not (saved["status"] is String):
		return false
	if saved["guide_id"] != _definition["id"] or not _version(saved["version"]):
		return false
	if int(saved["version"]) != _definition["version"] or not (saved["step_id"] is String):
		return false
	if saved["status"] == "active":
		for step: Dictionary in _definition["steps"]:
			if saved["step_id"] == step["id"]:
				return true
		return false
	return saved["status"] in ["idle", "completed", "skipped"] and saved["step_id"] == ""


func _matches(expected: Dictionary, actual: Dictionary) -> bool:
	for key: String in expected:
		if not actual.has(key) or not _equal(expected[key], actual[key]):
			return false
	return true


func _equal(left: Variant, right: Variant) -> bool:
	var left_type := typeof(left)
	var right_type := typeof(right)
	if left_type in [TYPE_INT, TYPE_FLOAT] and right_type in [TYPE_INT, TYPE_FLOAT]:
		return left == right
	if left_type != right_type:
		return false
	if left is Dictionary:
		return left.size() == right.size() and _matches(left, right)
	if left is Array:
		if left.size() != right.size():
			return false
		for index in range(left.size()):
			if not _equal(left[index], right[index]):
				return false
		return true
	return left == right


func _keys(value: Dictionary, allowed: Array, required: Array) -> bool:
	for key: Variant in value:
		if not allowed.has(key):
			return false
	for key: String in required:
		if not value.has(key):
			return false
	return true


func _identifier(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.strip_edges() == value


func _text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


func _version(value: Variant) -> bool:
	if not (typeof(value) in [TYPE_INT, TYPE_FLOAT]):
		return false
	return is_finite(float(value)) and value >= 1 and value <= _MAX_VERSION and floor(value) == value


func _plain_data(value: Variant) -> bool:
	return _visit(value, 0, [0])


func _visit(value: Variant, depth: int, budget: Array) -> bool:
	budget[0] += 1
	if depth > _MAX_DEPTH or budget[0] > _MAX_ITEMS:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for child: Variant in value:
				if not _visit(child, depth + 1, budget):
					return false
			return true
		TYPE_DICTIONARY:
			var keys: Dictionary = {}
			for key: Variant in value:
				if not (key is String or key is StringName) or not _identifier(str(key)):
					return false
				if keys.has(str(key)) or not _visit(value[key], depth + 1, budget):
					return false
				keys[str(key)] = true
			return true
	return false


func _normalize_keys(value: Variant) -> Variant:
	# Called only after bounded validation; StringName values remain unsupported.
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value:
			result[str(key)] = _normalize_keys(value[key])
		return result
	if value is Array:
		var result: Array = []
		for child: Variant in value:
			result.append(_normalize_keys(child))
		return result
	return value
