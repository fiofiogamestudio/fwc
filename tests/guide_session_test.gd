extends RefCounted

var _script: Script
var _failures: Array[String] = []
var _checks := 0


func run(guide_script: Script) -> String:
	_script = guide_script
	_failures.clear()
	_checks = 0
	_test_progression_and_inputs()
	_test_detached_data()
	_test_restore()
	_test_validation()
	_test_json_values()
	_test_string_name_keys()
	print("FGuideSession checks: %d; failures: %d" % [_checks, _failures.size()])
	return "\n".join(_failures)


func _definition() -> Dictionary:
	return {
		"id": "practice", "version": 2,
		"steps": [
			{"id": "select", "target": "choice", "title": "Choose", "prompt": "Select the marked option.",
				"allow": [{"action": "choose", "payload": {"id": "one"}}],
				"complete": {"chosen": "one"}, "pause_simulation": true},
			{"id": "apply", "target": "slot", "prompt": "Apply your choice.",
				"allow": [{"action": "apply", "payload": {"slot": 2}}],
				"complete": {"applied": true, "slot": 2}},
		],
	}


func _session() -> Variant:
	var guide: Variant = _script.new()
	_check(guide.configure(_definition()), "Valid definition configures")
	_check(guide.start(), "Configured guide starts")
	return guide


func _test_progression_and_inputs() -> void:
	var guide: Variant = _script.new()
	_check(guide.status == "idle" and guide.allows("unrestricted"), "New idle guide passes input")
	_check(guide.configure(_definition()) and guide.current().is_empty(), "Configure does not start")
	_check(guide.start(), "Start enters first step")
	_check(guide.status == "active" and guide.current().id == "select", "First step is active")
	_check(guide.current().pause_simulation, "Pause metadata retained")
	_check(guide.allows("choose", {"id": "one", "extra": 1}), "Payload allows a top-level subset")
	_check(not guide.allows("choose", {"id": "two"}), "Wrong payload value rejected")
	_check(not guide.allows("choose"), "Missing payload field rejected")
	_check(not guide.allows("unknown") and not guide.allows(""), "Unknown actions rejected")
	_check(guide.allows("guide_cancel"), "Explicit cancel remains reachable")
	_check(guide.current().id == "select", "Input matching never advances")
	_check(not guide.observe({"chosen": "two"}) and not guide.observe({}), "Missing or wrong facts do not advance")
	_check(guide.observe({"chosen": "one", "applied": true, "slot": 2}), "Matching authority facts advance")
	_check(guide.status == "active" and guide.current().id == "apply", "One observation advances only one step")
	_check(not guide.current().pause_simulation, "Pause defaults to false")
	_check(not guide.allows("choose", {"id": "one"}) and guide.allows("apply", {"slot": 2}), "Input rules change with step")
	_check(not guide.observe({"applied": true}), "All completion facts are required")
	_check(guide.observe({"applied": true, "slot": 2}), "Final authoritative match completes")
	_check(guide.status == "completed" and guide.current().is_empty(), "Completed has no active step")
	_check(guide.allows("unrestricted") and not guide.observe({"applied": true, "slot": 2}), "Completed passes input without progression")
	guide.skip()
	_check(guide.status == "completed", "Skip cannot overwrite completion")
	guide.start()
	guide.skip()
	_check(guide.status == "skipped" and guide.allows("unrestricted"), "Explicit skip releases input")
	_check(guide.current().is_empty() and not guide.observe({"chosen": "one"}), "Skipped cannot advance")
	var wait_definition := _definition()
	wait_definition.steps[0].allow = []
	guide.configure(wait_definition)
	guide.start()
	_check(not guide.allows("choose") and guide.allows("guide_cancel"), "Empty allow supports a cancellable wait")


func _test_detached_data() -> void:
	var guide: Variant = _script.new()
	var definition := _definition()
	guide.configure(definition)
	definition.steps[0].allow[0].payload.id = "mutated"
	definition.steps[0].target = ""
	definition.steps[0].complete.chosen = "mutated"
	guide.start()
	_check(guide.allows("choose", {"id": "one"}) and guide.current().target == "choice", "Configure owns a deep snapshot")
	var step: Dictionary = guide.current()
	step.allow[0].payload.id = "mutated"
	step.complete.chosen = "mutated"
	step.target = ""
	_check(guide.allows("choose", {"id": "one"}) and guide.observe({"chosen": "one"}), "Current returns detached nested data")
	var saved: Dictionary = guide.snapshot()
	saved.status = "completed"
	_check(guide.status == "active", "Snapshot cannot mutate session")
	_check(JSON.parse_string(JSON.stringify(guide.snapshot())) is Dictionary, "Snapshot is serializable pure data")


func _test_restore() -> void:
	var guide: Variant = _session()
	guide.observe({"chosen": "one"})
	var saved: Dictionary = guide.snapshot()
	var other: Variant = _script.new()
	other.configure(_definition())
	_check(other.start(JSON.parse_string(JSON.stringify(saved))) and other.current().id == "apply", "JSON roundtrip resumes by stable step id")
	other.observe({"applied": true, "slot": 2})
	var completed: Dictionary = other.snapshot()
	_check(guide.start(completed) and guide.status == "completed", "Matching completed progress remains completed")
	completed.version = 1
	_check(guide.start(completed) and guide.current().id == "select", "Stale completion version resets")
	completed.version = 2
	completed.guide_id = "other"
	_check(guide.start(completed) and guide.current().id == "select", "Other guide completion resets")
	for changes: Dictionary in [
		{"step_id": "missing"}, {"status": "completed"}, {"version": 2.5},
		{"version": true}, {"extra": "unsupported"}, {"status": "unknown"},
		{"guide_id": {}}, {"status": []}, {"step_id": false},
	]:
		var malformed := saved.duplicate(true)
		malformed.merge(changes, true)
		_check(guide.start(malformed) and guide.current().id == "select", "Malformed save safely resets: %s" % changes)
	guide.skip()
	_check(other.start(guide.snapshot()) and other.status == "skipped", "Matching skipped state is restored")
	guide.configure(_definition())
	_check(other.start(guide.snapshot()) and other.current().id == "select", "Saved idle state starts from first step")
	var reordered := _definition()
	reordered.steps.reverse()
	other.configure(reordered)
	_check(other.start(saved) and other.current().id == "apply", "Progress is keyed by id, not positional index")
	var changed := _definition()
	changed.version = 3
	other.configure(changed)
	_check(other.start(saved) and other.current().id == "select", "New definition version rejects earlier active progress")


func _test_validation() -> void:
	var invalid_definitions: Array = [
		{}, {"id": "x", "version": 1, "steps": []},
	]
	for changes: Dictionary in [
		{"id": ""}, {"version": 0}, {"version": 1.5}, {"version": true},
		{"version": INF}, {"version": NAN}, {"version": 9007199254740992},
		{"steps": {}}, {"unsupported": true},
	]:
		var invalid := _definition()
		invalid.merge(changes, true)
		invalid_definitions.append(invalid)
	for changes: Dictionary in [
		{"id": ""}, {"id": "apply"}, {"target": ""}, {"target": "  "},
		{"prompt": ""}, {"title": 1}, {"pause_simulation": 1},
		{"complete": {}}, {"complete": []}, {"allow": {}}, {"unsupported": true},
		{"allow": [{"action": "x", "payload": 1}]}, {"allow": [{"action": ""}]},
		{"allow": [{"action": "x", "extra": 1}]}, {"allow": [false]},
		{"complete": {"fact": Vector2.ZERO}}, {"complete": {1: true}},
		{"complete": {"fact": RefCounted.new()}}, {"complete": {"fact": NAN}},
	]:
		var invalid := _definition()
		invalid.steps[0].merge(changes, true)
		invalid_definitions.append(invalid)
	var missing := _definition()
	missing.steps[0].erase("target")
	invalid_definitions.append(missing)
	var cycle := _definition()
	cycle["cycle"] = cycle
	invalid_definitions.append(cycle)
	var guide: Variant = _session()
	for invalid: Dictionary in invalid_definitions:
		_check(not guide.configure(invalid), "Malformed definition is rejected")
		_check(guide.status == "invalid" and not guide.error.is_empty(), "Invalid configuration exposes diagnostics")
		_check(not guide.allows("choose", {"id": "one"}) and guide.allows("guide_cancel"), "Invalid definition fails closed except cancel")
		_check(guide.current().is_empty() and not guide.start(), "Invalid definition discards previous session")
	cycle.erase("cycle")
	_check(guide.configure(_definition()) and guide.start() and guide.error.is_empty(), "Valid reconfiguration recovers after rejection")
	guide = _script.new()
	_check(not guide.start() and guide.status == "invalid" and not guide.allows("unknown"), "Unconfigured start fails closed")


func _test_json_values() -> void:
	var definition := _definition()
	var expected := {"nested": {"values": [true, 2, null, "x"]}}
	definition.steps[0].allow = [{"action": "choose", "payload": expected}]
	definition.steps[0].complete = expected.duplicate(true)
	var guide: Variant = _script.new()
	_check(guide.configure(JSON.parse_string(JSON.stringify(definition))), "JSON definition accepts integral float version")
	guide.start()
	_check(guide.snapshot().version is int, "Version normalizes to integer")
	_check(guide.allows("choose", expected), "Numeric JSON values match equal typed integers")
	_check(not guide.allows("choose", {"nested": {"values": [1, 2, null, "x"]}}), "Boolean is distinct from numeric one")
	_check(not guide.allows("choose", {"nested": {"values": [true, 2.001, null, "x"]}}), "Unequal numeric value is rejected")
	_check(not guide.allows("choose", {"nested": {"values": [true, 2, null, "x"], "extra": 1}}), "Nested dictionary matches exactly")
	_check(not guide.allows("choose", {"nested": {"values": [2, true, null, "x"]}}), "Nested array order matters")
	_check(not guide.allows("choose", {"nested": RefCounted.new()}), "Object payloads are rejected")
	_check(not guide.observe({"nested": expected.nested, "unsafe": RefCounted.new()}), "Non-data fact bags cannot advance")
	_check(guide.observe(expected), "Numeric deep comparison also applies to completion")
	definition.steps[0].allow = [{"action": "continue"}]
	guide.configure(definition)
	guide.start()
	_check(guide.allows("continue", {"extra": 1}), "Omitted payload matches any valid data payload")


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append("FGuideSession: %s" % message)


func _test_string_name_keys() -> void:
	var definition: Dictionary = _name_keys(_definition())
	definition.steps[0].allow[0].payload[&"nested"] = {&"items": [{&"number": 2}]}
	definition.steps[0].complete = {&"nested": {&"done": true}}
	var guide: Variant = _script.new()
	_check(guide.configure(definition) and guide.start(), "StringName definition keys configure and start")
	_check(_string_keys_only(guide.current()), "Current exposes canonical String keys at every depth")
	_check(definition.keys()[0] is StringName, "Normalization does not mutate caller definition")
	var payload: Dictionary = {}
	payload.id = "one"
	payload.nested = {&"items": [{&"number": 2.0}]}
	_check(guide.allows("choose", payload), "Dot assignment and nested StringName payload keys match")
	_check(payload.keys()[0] is StringName, "Input normalization does not mutate caller payload")
	var facts: Dictionary = {}
	facts.nested = {&"done": true}
	_check(guide.observe(facts) and guide.current().id == "apply", "Dot assignment facts advance one step")
	var saved: Dictionary = _name_keys(guide.snapshot())
	_check(guide.start(saved) and guide.current().id == "apply", "StringName snapshot keys resume the saved step")
	_check(_string_keys_only(guide.snapshot()), "Snapshot output has only String keys")
	var invalid := _definition()
	invalid.id = &"practice"
	_check(not guide.configure(invalid), "StringName definition values remain rejected")
	guide.configure(_definition())
	guide.start()
	_check(not guide.allows("choose", {&"id": &"one"}), "StringName payload values are not silently converted")
	_check(not guide.observe({&"chosen": &"one"}), "StringName fact values cannot advance")
	_check(not guide.allows("choose", {&"id": "one", &"object": RefCounted.new()}), "Object under StringName key remains rejected")
	_check(not guide.observe({&"chosen": "one", &"number": INF}), "Nonfinite fact under StringName key remains rejected")
	_check(not guide.allows("choose", {&"id": "one", &" bad ": true}), "StringName keys retain identifier validation")
	invalid = _definition()
	invalid.steps[0].complete = {&"chosen": "one", RefCounted.new(): true}
	_check(not guide.configure(invalid), "Object keys are never implicitly converted")


func _name_keys(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value:
			result[StringName(key)] = _name_keys(value[key])
		return result
	if value is Array:
		var result: Array = []
		for child: Variant in value:
			result.append(_name_keys(child))
		return result
	return value


func _string_keys_only(value: Variant) -> bool:
	if value is Dictionary:
		for key: Variant in value:
			if not key is String or not _string_keys_only(value[key]): return false
	elif value is Array:
		for child: Variant in value:
			if not _string_keys_only(child): return false
	return true
