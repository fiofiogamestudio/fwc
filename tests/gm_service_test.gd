extends RefCounted

const GMScript = preload("res://scripts/_fw/fw/rt/gm/_gm.gd")
const DebugScript = preload("res://scripts/_fw/fw/rt/debug/_debug.gd")
const StorageScript = preload("res://scripts/_fw/fw/rt/gm/_gm_storage.gd")

var _failures: Array[String] = []
var _calls := 0
var _lastValues: Dictionary = {}
var _liveOptions: Array = [{"value": "a", "label": "Alpha"}]
var _providerMode := "ok"
var _available := true
var _availabilityMode := "ok"
var _providerCalls := 0
var _previousValues: Dictionary = {}
var _nestedResult: Dictionary = {}
var _gm: Variant


class CallbackProbe:
	extends Node

	func handle(_values: Dictionary) -> Dictionary:
		return {"ok": true}

	func options(_id: StringName, _values: Dictionary) -> Dictionary:
		return {"ok": true, "options": [{"value": "a", "label": "A"}]}


func run() -> String:
	_failures.clear()
	_test_registry()
	_test_definitions()
	_test_arguments()
	_test_live_callbacks()
	_test_execution_and_history()
	_test_callback_lifecycle()
	_test_metadata_diagnostics_and_signals()
	_test_favorites_and_storage()
	return "\n".join(_failures)


func _service(limit: int = 100) -> Variant:
	var debug := DebugScript.new()
	debug.setup(true, true)
	var service := GMScript.new()
	service.setup(debug, null, limit)
	return service


func _test_registry() -> void:
	var service: Variant = _service()
	var definition := {"id": "one", "title": "First", "args": [{"id": "name", "kind": "text", "default": "before"}]}
	_check(service.register_command(&"owner_a", definition, _handle).ok, "Register valid command")
	definition.title = "Mutated"
	definition.args[0].default = "after"
	var listed: Array = service.commands()
	_check(listed[0].title == "First" and listed[0].args[0].default == "before", "Registration owns descriptor snapshot")
	listed[0].args[0].default = "outside"
	_check(service.commands()[0].args[0].default == "before", "Command listing owns nested snapshot")
	_check(not service.register_command(&"owner_b", {"id": "one", "title": "Collision"}, _handle).ok, "Duplicate command ids rejected")
	_check(service.commands().size() == 1, "Duplicate registration remains atomic")
	service.register_command(&"owner_b", {"id": "two", "title": "Second"}, _handle)
	service.unregister_owner(&"owner_a")
	_check(service.commands().size() == 1 and service.commands()[0].id == "two", "Owner unregister preserves other owners")
	service.unregister_command(&"two")
	service.unregister_command(&"missing")
	_check(service.commands().is_empty(), "Unregister command is idempotent")
	_check(service.execute(&"missing").code == "not_found", "Unknown command rejects execution")
	service.clear()
	_check(not service.is_enabled() and service.history().is_empty(), "Clear resets registry history and debug gate")


func _test_definitions() -> void:
	var service: Variant = _service()
	var invalid: Array = [
		{}, {"id": "x", "title": ""}, {"id": "x", "title": "X", "risk": "fatal"},
		{"id": "x", "title": "X", "args": {}}, {"id": "x", "title": "X", "unknown": true},
		{"id": "x", "title": "X", "args": [12]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "number"}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "text"}, {"id": "a", "kind": "bool"}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "text", "required": "yes"}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "int", "min": 9, "max": 1}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "float", "max": INF}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "int", "min": 0.5}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "int", "default": "1.5"}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "dropdown"}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "dropdown", "options": [{"value": "v", "label": "V"}, {"value": "v", "label": "Again"}]}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "dropdown", "options": [], "depends_on": ["later"]}, {"id": "later", "kind": "text"}]},
		{"id": "x", "title": "X", "args": [{"id": "a", "kind": "dropdown", "options": [{"value": "v", "label": "V"}], "default": "missing"}]},
	]
	for index: int in invalid.size():
		_check(not service.register_command(&"owner", invalid[index], _handle).ok, "Malformed descriptor rejected %d" % index)
	_check(service.commands().is_empty(), "All invalid definitions leave registry empty")
	_check(not service.register_command(&"", {"id": "x", "title": "X"}, _handle).ok, "Empty owner rejected")
	_check(not service.register_command(&"owner", {"id": "x", "title": "X"}, Callable()).ok, "Missing handler rejected")
	_check(not service.register_command(&"owner", {"id": "x", "title": "X"}, _wrong_arity).ok, "Wrong callback signature rejected before invocation")


func _test_arguments() -> void:
	var service: Variant = _service()
	service.register_command(&"owner", {"id": "args", "title": "Arguments", "args": [
		{"id": "count", "kind": "int", "required": true, "min": 1, "max": 10},
		{"id": "scale", "kind": "float", "default": 1.0, "min": 0.0, "max": 4.0},
		{"id": "enabled", "kind": "bool", "default": false},
		{"id": "name", "kind": "text", "required": true},
		{"id": "note", "kind": "text_area"},
		{"id": "optional", "kind": "int"},
		{"id": "choice", "kind": "dropdown", "required": true, "options": [{"value": "a", "label": "Alpha"}]},
	]}, _handle)
	var values := {"count": "+002", "scale": "2.5", "name": "Name", "choice": "a"}
	var inspected: Dictionary = service.inspect_command(&"args", values)
	_check(inspected.ok and inspected.values.count == 2 and inspected.values.scale == 2.5 and inspected.values.enabled == false, "Arguments normalize to declared scalar types")
	_check(not inspected.values.has("optional") and inspected.values.note == "", "Optional empty numeric values omitted and text normalized")
	inspected.options.choice[0].value = "outside"
	_check(service.inspect_command(&"args", values).options.choice[0].value == "a", "Inspection options cannot mutate registered descriptor")
	var invalid: Array = [{"count": "1.0"}, {"count": 2.0}, {"count": "1e2"}, {"count": "12x"}, {"count": 0}, {"count": 11}, {"count": true}, {"count": "9223372036854775808"}, {"count": "-9223372036854775809"}, {"scale": INF}, {"scale": NAN}, {"scale": "NaN"}, {"scale": 5}, {"enabled": "false"}, {"name": "  "}, {"choice": "stale"}, {"unknown": 1}]
	for index: int in invalid.size():
		var changed_values := values.duplicate(true)
		changed_values.merge(invalid[index], true)
		_check(not service.execute(&"args", changed_values).ok, "Invalid argument rejected %d" % index)
	_check(not service.execute(&"args", {}).ok, "Missing required arguments rejected")
	_calls = 0
	_check(service.execute(&"args", values).ok and _calls == 1 and _lastValues.count == 2, "Handler receives validated values once")
	service.register_command(&"owner", {"id": "int64", "title": "Int64", "args": [{"id": "value", "kind": "int", "required": true}]}, _handle)
	_check(service.inspect_command(&"int64", {"value": "9223372036854775807"}).values.get("value") == 9223372036854775807, "Signed integer maximum preserved")
	_check(service.inspect_command(&"int64", {"value": "-9223372036854775808"}).values.get("value") == -9223372036854775807 - 1, "Signed integer minimum preserved")


func _test_live_callbacks() -> void:
	var service: Variant = _service()
	_providerMode = "ok"
	_availabilityMode = "ok"
	_available = true
	_liveOptions = [{"value": "a", "label": "Alpha"}]
	service.register_command(&"owner", {"id": "live", "title": "Live", "args": [
		{"id": "parent", "kind": "int", "required": true},
		{"id": "choice", "kind": "dropdown", "required": true, "depends_on": ["parent"]},
	]}, _handle, _options, _availability)
	_calls = 0
	_providerCalls = 0
	_check(service.inspect_command(&"live", {"parent": "3", "choice": "a"}).ok and _calls == 0, "Inspection never invokes the handler")
	_check(_previousValues == {"parent": 3}, "Provider sees only normalized previous values")
	_liveOptions = [{"value": "b", "label": "Beta"}]
	_check(service.execute(&"live", {"parent": "3", "choice": "a"}).code == "invalid_arguments" and _calls == 0, "Execution refreshes stale dropdown options")
	var provider_calls := _providerCalls
	_check(not service.inspect_command(&"live", {"parent": "bad", "choice": "b"}).ok and _providerCalls == provider_calls, "Invalid dependency never reaches option provider")
	for mode: String in ["failure", "malformed", "bad_options", "duplicate"]:
		_providerMode = mode
		var inspection: Dictionary = service.inspect_command(&"live", {"parent": 3, "choice": "b"})
		_check(not inspection.ok and inspection.options.choice.is_empty(), "Provider failure clears stale options: %s" % mode)
		_check(not service.execute(&"live", {"parent": 3, "choice": "b"}).ok and _calls == 0, "Provider failure blocks handler: %s" % mode)
	_providerMode = "ok"
	_check(service.inspect_command(&"live", {"parent": 3, "choice": "b"}).ok, "Provider recovery refreshes options")
	_available = false
	_check(service.execute(&"live", {"parent": 3, "choice": "b"}).code == "unavailable" and _calls == 0, "Availability is rechecked at execution")
	_available = true
	_availabilityMode = "malformed"
	_check(service.execute(&"live", {"parent": 3, "choice": "b"}).code == "callback_invalid", "Malformed availability response fails closed")
	_availabilityMode = "ok"
	_check(service.execute(&"live", {"parent": 3, "choice": "b"}).ok and _calls == 1, "Valid live command runs once after recovery")


func _test_execution_and_history() -> void:
	var service: Variant = _service(2)
	service.register_command(&"owner", {"id": "risky", "title": "Risky", "risk": "destructive"}, _handle)
	_calls = 0
	_check(service.execute(&"risky").code == "confirmation_required" and _calls == 0, "Risk confirmation enforced in service")
	_check(service.execute(&"risky", {}, true).ok and _calls == 1, "Confirmed risky command executes")
	service.register_command(&"owner", {"id": "reject", "title": "Rejected"}, _reject)
	_check(service.execute(&"reject").code == "rejected", "Business rejection remains a failure")
	service.register_command(&"owner", {"id": "malformed", "title": "Malformed"}, _malformed)
	_check(service.execute(&"malformed").code == "callback_invalid", "Malformed handler result fails closed")
	service.register_command(&"owner", {"id": "data", "title": "Data"}, _data)
	service.executed.connect(_mutate_signal)
	var result: Dictionary = service.execute(&"data")
	_check(result.data.nested[0].value == "original", "Signal listeners cannot mutate execute result")
	result.data.nested[0].value = "outside"
	var entries: Array = service.history()
	_check(entries.size() == 2 and entries[1].result.data.nested[0].value == "original", "History is bounded and separate from result")
	entries[1].result.data.nested[0].value = "outside"
	_check(service.history()[1].result.data.nested[0].value == "original", "History snapshots are deeply independent")
	_gm = service
	service.register_command(&"owner", {"id": "nested", "title": "Nested"}, _nested)
	_check(service.execute(&"nested").ok and _nestedResult.code == "busy", "Reentrant execution is blocked")
	_gm = null
	var debug := DebugScript.new()
	debug.setup(false, true)
	service.setup(debug, null, 0)
	service.register_command(&"owner", {"id": "disabled", "title": "Disabled"}, _handle)
	_calls = 0
	_check(service.execute(&"disabled").code == "disabled" and _calls == 0, "Debug gate blocks execution")
	debug.set_enabled(true)
	_check(service.execute(&"disabled").ok and _calls == 1 and service.history().is_empty(), "Enabled gate works with history disabled")
	debug.set_enabled(false)
	_check(not service.inspect_command(&"disabled").available, "Inspect follows live debug state")


func _test_callback_lifecycle() -> void:
	var service: Variant = _service()
	var probe := CallbackProbe.new()
	_check(service.register_command(&"probe", {"id": "freed", "title": "Freed"}, probe.handle).ok, "Live object callback registers")
	probe.free()
	_check(service.execute(&"freed").code == "callback_invalid", "Freed handler is rejected without invocation")
	probe = CallbackProbe.new()
	service.register_command(&"probe", {"id": "freed_provider", "title": "Freed provider", "args": [{"id": "choice", "kind": "dropdown", "required": true}]}, _handle, probe.options)
	service.register_command(&"probe", {"id": "freed_availability", "title": "Freed availability"}, _handle, Callable(), probe.handle)
	probe.free()
	_check(service.execute(&"freed_provider", {"choice": "a"}).code == "callback_invalid", "Freed provider cannot reuse cached options")
	_check(service.execute(&"freed_availability").code == "callback_invalid", "Freed availability cannot silently become unrestricted")
	_gm = service
	service.register_command(&"owner", {"id": "changed", "title": "Changed"}, _handle, Callable(), _remove_during_availability)
	_calls = 0
	_check(service.execute(&"changed").code == "command_changed" and _calls == 0, "Removing command during validation blocks handler")
	service.register_command(&"owner", {"id": "unsafe_data", "title": "Unsafe data"}, _unsafe_data)
	_check(service.execute(&"unsafe_data").code == "callback_invalid", "Mutable object result cannot enter snapshot history")
	service.register_command(&"owner", {"id": "clear", "title": "Clear"}, _clear_during_handler)
	_check(service.execute(&"clear").ok and service.history().is_empty() and not service.is_enabled(), "Clear during execution preserves teardown and empty history")
	_gm = null


func _test_metadata_diagnostics_and_signals() -> void:
	var service: Variant = _service()
	var counts := {"registry": 0, "changed": 0}
	service.registry_changed.connect(func() -> void: counts.registry += 1)
	service.changed.connect(func() -> void: counts.changed += 1)
	service.register_command(&"owner", {"id": "legacy", "title": "旧指令"}, _handle)
	var legacy: Dictionary = service.commands()[0]
	_check(legacy.section == "通用" and legacy.category == "通用" and legacy.scope == "global" and legacy.order == 0, "Legacy metadata receives compatible defaults")
	var definition := {"id": "meta", "title": "元数据", "section": "战局", "category": "资源", "scope": "target", "source": "核心", "target_name": "当前战局", "confirmation": "确定修改当前战局？", "order": -2}
	_check(service.register_command(&"owner", definition, _handle).ok, "Full display and confirmation metadata accepted")
	_check(service.commands()[1].confirmation == definition.confirmation and service.commands()[1].source == "核心", "Registered metadata is retained")
	_check(counts.registry == 2, "Successful registrations emit registry_changed")
	var changed_before: int = counts.changed
	service.toggle_favorite(&"meta")
	_check(counts.registry == 2 and counts.changed == changed_before + 1, "Favorite changes refresh without invalidating command registry")
	for index: int in 10:
		service.register_command(&"bad_owner", {"id": "bad", "title": "错误", "scope": "all"}, _handle)
	_check(service.diagnostics().size() == 1 and service.diagnostics()[0].owner == "bad_owner" and service.diagnostics()[0].code == "invalid_definition", "Repeated registration failures replace their owner and id diagnostic")
	_check(counts.registry == 2, "Registration diagnostics never announce a registry change")
	var diagnostics: Array = service.diagnostics()
	diagnostics[0].message = "mutated"
	_check(service.diagnostics()[0].message != "mutated", "Diagnostics are isolated snapshots")
	service.register_command(&"bad_owner", {"id": "bad", "title": "恢复"}, _handle)
	_check(service.diagnostics().is_empty() and counts.registry == 3, "Successful registration clears matching stale failure")
	for invalid: Dictionary in [{"scope": 1}, {"order": 2.5}, {"section": ""}, {"source": false}, {"target_name": []}, {"confirmation": 1}]:
		var bad := {"id": "invalid", "title": "错误"}
		bad.merge(invalid, true)
		_check(not service.register_command(&"invalid_owner", bad, _handle).ok, "Metadata types are validated: %s" % str(invalid))
	service.register_command(&"other_owner", {"id": "other", "title": ""}, _handle)
	service.unregister_owner(&"invalid_owner")
	_check(service.diagnostics().size() == 1 and service.diagnostics()[0].owner == "other_owner", "Owner cleanup removes only its diagnostics even without registered commands")
	service.clear_diagnostics(&"other_owner")
	_check(service.diagnostics().is_empty(), "Owner diagnostics can be cleared explicitly")
	service.unregister_command(&"meta")
	_check(counts.registry == 4 and service.is_favorite(&"meta"), "Unregistration changes registry but retains unavailable favorite")
	service.clear()
	_check(counts.registry == 5 and service.favorites().is_empty(), "Clear emits registry change and resets in-memory favorites")


func _test_favorites_and_storage() -> void:
	var path := "user://fgm-service-test-%s.bin" % str(Time.get_ticks_usec())
	var service: Variant = _service(2)
	var definition := {"id": "wide", "title": "宽整数", "section": "战局", "category": "验证", "scope": "target", "source": "服务测试", "target_name": "测试战局", "args": [{"id": "value", "kind": "int", "required": true}]}
	service.register_command(&"owner", definition, _handle)
	_check(not FileAccess.file_exists(path), "Default service setup does not create persistent storage")
	_check(service.set_storage_path(path).ok and FileAccess.file_exists(path), "Explicit project storage path initializes a versioned cache")
	_check(service.toggle_favorite(&"wide").ok and service.is_favorite(&"wide"), "Registered command can be favorited")
	var favorites: Array = service.favorites()
	_check(favorites[0].size() == 7 and favorites[0].target_name == "测试战局" and not favorites[0].has("values"), "Favorites store all display metadata but no argument values")
	favorites[0].title = "mutated"
	_check(service.favorites()[0].title == "宽整数", "Favorites return independent snapshots")
	service.execute(&"wide", {"value": "9223372036854775807"})
	service.execute(&"wide", {"value": "-9223372036854775808"})
	var rebuilt: Variant = _service(2)
	_check(rebuilt.set_storage_path(path).ok and rebuilt.commands().is_empty() and rebuilt.is_favorite(&"wide"), "New service restores unavailable favorites before command registration")
	var history: Array = rebuilt.history()
	_check(history.size() == 2 and history[0].values.value == 9223372036854775807 and history[1].values.value == -9223372036854775807 - 1, "Persistent history round-trips full signed int64 without JSON precision loss")
	_check(history[1].section == "战局" and history[1].source == "服务测试" and not history[1].time_text.is_empty(), "History retains target metadata and wall-clock time")
	_check(rebuilt.toggle_favorite(&"wide").ok and not rebuilt.is_favorite(&"wide"), "Unavailable favorite can still be removed")
	_check(not rebuilt.toggle_favorite(&"wide").ok, "Unregistered command cannot create a new favorite")
	rebuilt.register_command(&"owner", definition, _handle)
	rebuilt.execute(&"wide", {"value": 7})
	_check(rebuilt.history().size() == 2 and rebuilt.history()[1].sequence == 3, "Reloaded sequence continues monotonically while respecting history limit")
	var valid_bytes := FileAccess.get_file_as_bytes(path)
	var damaged := valid_bytes.duplicate()
	damaged[damaged.size() - 1] ^= 1
	_write_test_bytes(path, damaged)
	var current_history: Array = rebuilt.history()
	_check(not rebuilt.set_storage_path(path).ok and rebuilt.history() == current_history, "Corrupt cache cannot replace existing service state")
	_check(rebuilt.diagnostics().size() == 1 and rebuilt.diagnostics()[0].code == "storage_invalid", "Cache corruption is visible as a structured diagnostic")
	_write_test_bytes(path, valid_bytes)
	var saved: Dictionary = StorageScript.read(path).data
	var duplicate_sequence: Dictionary = saved.duplicate(true)
	duplicate_sequence.history[1].sequence = duplicate_sequence.history[0].sequence
	StorageScript.write(path, duplicate_sequence)
	_check(not rebuilt.set_storage_path(path).ok and rebuilt.history() == current_history, "Duplicate history sequence rejects the entire cache atomically")
	var invalid_schema: Dictionary = saved.duplicate(true)
	invalid_schema.version = 99
	StorageScript.write(path, invalid_schema)
	_check(not rebuilt.set_storage_path(path).ok, "Unknown storage version fails closed")
	invalid_schema = saved.duplicate(true)
	invalid_schema.history[0].values = []
	StorageScript.write(path, invalid_schema)
	_check(not rebuilt.set_storage_path(path).ok, "Malformed cached value types are rejected")
	invalid_schema = saved.duplicate(true)
	invalid_schema.history[0].values["value"] = "x".repeat(65537)
	StorageScript.write(path, invalid_schema)
	_check(not rebuilt.set_storage_path(path).ok, "Oversized cached strings are rejected without replacing state")
	_check(not rebuilt.set_storage_path("user://../outside.bin").ok and not rebuilt.set_storage_path("res://cache.bin").ok and not rebuilt.set_storage_path("relative-cache.bin").ok, "Storage rejects parent traversal, resources, and relative paths")
	_write_test_bytes(path, valid_bytes)
	_check(rebuilt.set_storage_path(path).ok and rebuilt.diagnostics().is_empty(), "Valid cache recovery clears storage diagnostics")
	rebuilt.register_command(&"owner", {"id": "typed_data", "title": "数值结果"}, _typed_data)
	rebuilt.execute(&"typed_data")
	var typed: Variant = _service()
	typed.set_storage_path(path)
	_check(typed.history().back().result.data.vector == Vector2(1.25, 2.5) and typed.history().back().result.data.bytes == PackedByteArray([1, 2, 255]), "Variant persistence preserves supported Godot result values")
	typed.execute(&"")
	_check(typed.diagnostics().is_empty(), "Missing empty command id cannot poison persistent history")
	typed.clear()
	var before_clear := FileAccess.get_file_as_bytes(path)
	rebuilt.clear()
	_check(FileAccess.get_file_as_bytes(path) == before_clear, "Clear never erases or rewrites persistent storage")
	var disabled_storage: Variant = _service()
	disabled_storage.set_storage_path(path)
	var previous_entries: Array = disabled_storage.history()
	disabled_storage.set_storage_path("")
	disabled_storage.execute(&"missing")
	_check(disabled_storage.history().size() == previous_entries.size() + 1 and FileAccess.get_file_as_bytes(path) == before_clear, "Empty path disables writes while preserving in-memory history")
	service.clear()
	disabled_storage.clear()
	var absolute_path := ProjectSettings.globalize_path(path + ".absolute")
	var absolute_service: Variant = _service()
	_check(absolute_service.set_storage_path(absolute_path).ok and FileAccess.file_exists(absolute_path), "Explicit absolute storage path supports isolated host diagnostics")
	absolute_service.register_command(&"owner", definition, _handle)
	absolute_service.toggle_favorite(&"wide")
	absolute_service.execute(&"wide", {"value": "9223372036854775807"})
	var absolute_rebuilt: Variant = _service()
	_check(absolute_rebuilt.set_storage_path(absolute_path).ok and absolute_rebuilt.is_favorite(&"wide") and absolute_rebuilt.history()[0].values.value == 9223372036854775807, "Absolute storage path round-trips favorites and precise history")
	absolute_service.clear()
	absolute_rebuilt.clear()
	DirAccess.remove_absolute(absolute_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".tmp"))


func _write_test_bytes(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


func _handle(values: Dictionary) -> Dictionary:
	_calls += 1
	_lastValues = values.duplicate(true)
	return {"ok": true, "message": "Done"}


func _wrong_arity() -> Dictionary:
	return {"ok": true}


func _options(_arg_id: StringName, previous_values: Dictionary) -> Variant:
	_providerCalls += 1
	_previousValues = previous_values.duplicate(true)
	match _providerMode:
		"failure":
			return {"ok": false, "message": "Provider unavailable"}
		"malformed":
			return null
		"bad_options":
			return {"ok": true, "options": ["bad"]}
		"duplicate":
			return {"ok": true, "options": [{"value": "a", "label": "A"}, {"value": "a", "label": "A again"}]}
	return {"ok": true, "options": _liveOptions}


func _availability(_values: Dictionary) -> Variant:
	if _availabilityMode == "malformed":
		return {"ok": "yes"}
	return {"ok": _available, "message": "Unavailable"}


func _reject(_values: Dictionary) -> Dictionary:
	return {"ok": false, "message": "Business rule rejected this command."}


func _malformed(_values: Dictionary) -> Variant:
	return "success"


func _data(_values: Dictionary) -> Dictionary:
	return {"ok": true, "data": {"nested": [{"value": "original"}]}}


func _typed_data(_values: Dictionary) -> Dictionary:
	return {"ok": true, "data": {"vector": Vector2(1.25, 2.5), "bytes": PackedByteArray([1, 2, 255])}}


func _nested(_values: Dictionary) -> Dictionary:
	_nestedResult = _gm.execute(&"data")
	return {"ok": true}


func _remove_during_availability(_values: Dictionary) -> Dictionary:
	_gm.unregister_command(&"changed")
	return {"ok": true}


func _unsafe_data(_values: Dictionary) -> Dictionary:
	return {"ok": true, "data": self}


func _clear_during_handler(_values: Dictionary) -> Dictionary:
	_gm.clear()
	_nestedResult = _gm.execute(&"clear")
	_check(_nestedResult.code == "busy", "Clear does not release active execution guard")
	return {"ok": true}


func _mutate_signal(entry: Dictionary) -> void:
	if entry.result.has("data"):
		entry.result.data.nested[0].value = "signal mutation"


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FGM: " + message)
