extends SceneTree
## Compiles all scripts of a project, or only the given ones, and reports every error.
##
##   godot --headless --path my_project --script /path/to/validate-gdscript.gd
##   godot --headless --path my_project --script /path/to/validate-gdscript.gd -- res://player.gd
##
## Exit code 1 when a script has errors. Unlike `godot --check-only`, it knows the autoloads
## of the project. Run `godot --headless --import` first, so that global classes are known.


class ErrorLog extends Logger:
	var errors: PackedStringArray = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d: %s" % [file, line, rationale if rationale else code])


func _initialize() -> void:
	var log := ErrorLog.new()
	OS.add_logger(log)
	var paths := OS.get_cmdline_user_args()
	if paths.is_empty():
		_collect("res://", paths)
	var failed := 0
	for path in paths:
		log.errors.clear()
		var script := load(path) as GDScript
		if script == null or not log.errors.is_empty():
			failed += 1
			print("INVALID: ", path)
	print("%d scripts, %d invalid" % [paths.size(), failed])
	OS.remove_logger(log)
	quit(1 if failed else 0)


func _collect(dir: String, paths: PackedStringArray) -> void:
	if dir.trim_suffix("/") == "res://addons" or FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			paths.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			_collect(dir.path_join(sub), paths)
