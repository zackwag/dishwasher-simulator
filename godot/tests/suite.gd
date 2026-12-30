extends SceneTree
## Runs every test_ method of the script that extends this, or those matching a filter.

var failures := 0
var current := ""
var _errors := ScriptErrors.new()


## A script error only ends the function it's in, so without this the test would pass.
class ScriptErrors extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1


func _initialize() -> void:
	OS.add_logger(_errors)
	_run_all.call_deferred()


func _run_all() -> void:
	var filter := OS.get_cmdline_user_args()
	var count := 0
	for method in get_method_list():
		if method.name.begins_with("test_") and (filter.is_empty() or filter[0] in method.name):
			current = method.name
			var before := failures
			await call(current)
			failures += _errors.count
			_errors.count = 0
			count += 1
			print("%s %s" % ["ok  " if failures == before else "FAIL", current])
	print("%d tests, %d failures" % [count, failures])
	quit(1 if failures or count == 0 else 0)


func check(passed: bool, about: Variant = "") -> void:
	if not passed:
		failures += 1
		var line: int = get_stack()[1].line if get_stack().size() > 1 else 0
		print("  %s line %d: %s" % [current, line, about])
