extends SceneTree
## Compiles every GDScript sample, shader sample and asset of the skills in the Godot that runs this script.
## Started by scripts/check-godot.sh. Arguments: <skills dir> <extension_api.json> <project-names.txt>
##
## Samples are fragments, so they are completed before compiling: loose statements go into a
## function, and names that a real project would define become untyped stubs. What is left
## over is a sample that cannot work. Shaders are checked when the block has a shader_type. Prints one "FAIL<tab>file<tab>message" line per problem.

const BASES: PackedStringArray = ["Node", "Node3D", "Node2D", "CharacterBody3D", "CharacterBody2D", "RigidBody3D",
	"Area3D", "Control", "Skeleton3D", "SkeletonModifier3D", "Resource", "SceneTree", "RichTextLabel", "AudioStreamPlayer"]
const DECLARATIONS := "^(@|extends\\b|class_name\\b|signal\\b|enum\\b|const\\b|static\\b|func\\b|class\\b|var\\b)"
const MAX_ROUNDS := 60


class ErrorLog extends Logger:
	var errors: Array[Dictionary] = []

	func _log_error(_function: String, _file: String, line: int, code: String, rationale: String,
			_notify: bool, _type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		errors.append({line = line, text = rationale if rationale != "" else code})


var _log := ErrorLog.new()
var _methods := {} # Every method and global function of the engine.
var _known := {} # Names that project-names.txt lists for the current skill.
var _defined := {} # Functions, classes, signals and variables that the current skill defines.
var _failures := {}
var _samples := 0
var _shaders := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	OS.add_logger(_log)
	_read_api(args[1])
	_make_placeholders()
	var assets := 0
	for skill in DirAccess.get_directories_at(args[0]):
		_known.clear()
		for line in FileAccess.get_file_as_string(args[2]).split("\n"):
			var words := line.get_slice("#", 0).split(" ", false)
			if words.size() > 1 and words[0] == skill:
				for name in words.slice(1):
					_known[name] = true
		assets += _check_skill(args[0].path_join(skill), skill)
	for failure: String in _failures:
		print("FAIL\t", failure)
	print("CHECKED\t%d GDScript samples, %d shader samples, %d script files" % [_samples, _shaders, assets])
	quit()


func _read_api(path: String) -> void:
	var api: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for type: Dictionary in api.classes + api.builtin_classes:
		for method: Dictionary in type.get("methods", []):
			_methods[method.name] = true
	for function: Dictionary in api.utility_functions:
		_methods[function.name] = true
	# Part of the language, not of the engine API.
	for name in ["new", "preload", "load", "range", "len", "assert", "char", "ord", "convert", "type_exists",
			"is_instance_of", "print_debug", "print_stack", "get_stack", "inst_to_dict", "dict_to_inst", "Color8", "super"]:
		_methods[name] = true


## Samples preload files of an imagined project. These stand in for them.
func _make_placeholders() -> void:
	var node := Node3D.new()
	var scene := PackedScene.new()
	scene.pack(node)
	node.free()
	ResourceSaver.save(scene, "res://placeholder.tscn")
	ResourceSaver.save(PlaceholderTexture2D.new(), "res://placeholder_image.tres")
	ResourceSaver.save(AudioStreamWAV.new(), "res://placeholder_sound.tres")
	ResourceSaver.save(Resource.new(), "res://placeholder.tres")
	FileAccess.open("res://placeholder.gd", FileAccess.WRITE).store_string("extends RefCounted\n")
	FileAccess.open("res://placeholder.gdshader", FileAccess.WRITE).store_string("shader_type spatial;\n")


func _use_placeholders(code: String) -> String:
	var files := {
		"tscn|scn|glb|gltf": "placeholder.tscn", "png|jpg|webp|svg": "placeholder_image.tres",
		"ogg|wav|mp3": "placeholder_sound.tres", "tres|res": "placeholder.tres", "gdshader": "placeholder.gdshader", "gd": "placeholder.gd",
	}
	for extensions: String in files:
		code = RegEx.create_from_string("preload\\(\"res://[^\"]+\\.(?:%s)\"\\)" % extensions).sub(
				code, "preload(\"res://%s\")" % files[extensions], true)
	return code


func _check_skill(dir: String, skill: String) -> int:
	var samples: Array[Array] = [] # [file, code]
	var scripts: PackedStringArray = []
	_collect(dir, skill, samples, scripts)
	_defined.clear()
	var names := RegEx.create_from_string("(?m)\\b(?:func|class|class_name|signal|enum|const|var)\\s+(\\w+)")
	for sample in samples:
		for found in names.search_all(sample[1]):
			_defined[found.get_string(1)] = true
	for path in scripts:
		for found in names.search_all(FileAccess.get_file_as_string(path)):
			_defined[found.get_string(1)] = true
	for path in scripts:
		_check_file(path, skill)
	for sample in samples:
		_samples += 1
		_check_sample(sample[0], sample[1])
	return scripts.size()


func _collect(dir: String, label: String, samples: Array[Array], scripts: PackedStringArray) -> void:
	var fence := RegEx.create_from_string("(?ms)^```gdscript[^\\n]*\\n(.*?)^```")
	var shader_fence := RegEx.create_from_string("(?ms)^```(?:glsl|gdshader)[^\\n]*\\n(.*?)^```")
	for file in DirAccess.get_files_at(dir):
		var path := dir.path_join(file)
		if file.ends_with(".gd"):
			scripts.append(path)
		elif file.ends_with(".md"):
			for found in fence.search_all(FileAccess.get_file_as_string(path)):
				samples.append([label.path_join(file), found.get_string(1)])
			for found in shader_fence.search_all(FileAccess.get_file_as_string(path)):
				if found.get_string(1).contains("shader_type "):
					_check_shader(label.path_join(file), found.get_string(1))
	for sub in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(sub), label.path_join(sub), samples, scripts)


## Asking for the uniforms compiles the shader, also without a screen.
func _check_shader(file: String, code: String) -> void:
	_shaders += 1
	_log.errors.clear()
	var shader := Shader.new()
	shader.code = code
	shader.get_shader_uniform_list()
	for error in _log.errors:
		_fail(file, "shader: %s" % error.text)


## Complete scripts are loaded as they are. check-godot.sh copied them into the project.
func _check_file(path: String, skill: String) -> void:
	_log.errors.clear()
	var inside := path.get_slice("/" + skill + "/", 1)
	var script: GDScript = load("res://skills".path_join(skill).path_join(inside))
	if _log.errors.is_empty() and (script == null or not script.can_instantiate()):
		_fail(skill.path_join(inside), "does not compile")
	for error in _log.errors:
		_fail(skill.path_join(inside), error.text)


func _check_sample(file: String, code: String) -> void:
	_check_calls(file, code)
	code = _use_placeholders(code)
	# The name is not registered here, so references to it become stubs like all project names.
	code = RegEx.create_from_string("(?m)^class_name \\w+ extends").sub(code, "extends", true)
	code = RegEx.create_from_string("(?m)^class_name (?=\\w+)").sub(code, "#class_name ", true)
	code = RegEx.create_from_string("(?m)^@abstract class_name \\w+").sub(code, "@abstract class_name CheckedSample", true)
	var fixed_base := RegEx.create_from_string("(?m)^(@abstract class_name CheckedSample )?extends\\b").search(code) != null
	var best: PackedStringArray = []
	var least := INF
	for base in (PackedStringArray([""]) if fixed_base else BASES):
		var problems := _compile(_complete(code, base))
		if problems.is_empty():
			return
		var score := 0.0
		for problem in problems:
			# An engine function that is missing on this base means the wrong base was tried.
			var wrong_base := problem.contains("in base self") and _methods.has(problem.get_slice("\"", 1).get_slice("(", 0))
			score += 10.0 if wrong_base else 1.0
		if score < least:
			least = score
			best = problems
	for problem in best:
		_fail(file, problem)


## Calls on untyped values are not checked by the compiler, so look the names up.
func _check_calls(file: String, code: String) -> void:
	var clean := RegEx.create_from_string("\"[^\"\\n]*\"|'[^'\\n]*'|#[^\\n]*").sub(code, "", true)
	for found in RegEx.create_from_string("\\.([A-Za-z_]\\w*)\\s*\\(").search_all(clean):
		var name := found.get_string(1)
		if not (_methods.has(name) or _defined.has(name) or _known.has(name) or name[0] == name[0].to_upper()):
			_fail(file, "no method %s() in this Godot version" % name)


## Turns a fragment into a script: declarations stay, loose statements go into a function.
func _complete(code: String, base: String) -> String:
	var declaration := RegEx.create_from_string(DECLARATIONS)
	var function := RegEx.create_from_string("^(@\\w+(\\(.*?\\))?\\s+)*(static\\s+)?(func|var|const)\\s+(\\w+)")
	var strings := RegEx.create_from_string("\"[^\"\\n]*\"|#.*")
	var top: PackedStringArray = []
	var loose: PackedStringArray = []
	var seen := {}
	var in_loose := false
	var depth := 0 # Open brackets of a statement that continues on the next line.
	var tabs := code.contains("\n\t")
	for line in code.split("\n"):
		if depth == 0 and line != "" and not line[0] in ["\t", " ", "#", ")", "]", "}"]:
			in_loose = declaration.search(line) == null or (line.begins_with("var ") and line.contains("await "))
			var named := function.search(line)
			if named:
				var name := named.get_string(5)
				seen[name] = seen.get(name, 0) + 1
				if seen[name] > 1: # A "before" and an "after" version in one sample.
					var keyword := named.get_string(4) + " "
					line = line.replace(keyword + name, "%s%s_%d" % [keyword, name, seen[name]])
		var clean := strings.sub(line, "", true)
		for bracket in ["(", "[", "{"]:
			depth += clean.count(bracket)
		for bracket in [")", "]", "}"]:
			depth -= clean.count(bracket)
		(loose if in_loose else top).append(line)
	var out: PackedStringArray = []
	if base != "":
		out.append("extends " + base)
	out.append_array(top)
	if not loose.is_empty():
		var indent := "\t" if tabs else "    "
		out.append("func _sample_statements():")
		for line in loose:
			out.append(indent + line if line.strip_edges() != "" else "")
		out.append(indent + "pass")
	return "\n".join(out) + "\n"


## Compiles, adds stubs for names a project would define, and repeats until nothing changes.
func _compile(source: String) -> PackedStringArray:
	var missing_name := RegEx.create_from_string("Identifier \"(\\w+)\" not declared")
	var missing_type := RegEx.create_from_string("Could not find (?:base class|type) \"(\\w+)\"")
	var missing_function := RegEx.create_from_string("Function \"(\\w+)\\(\\)\" not found in base self")
	var stubbed := {}
	for i in MAX_ROUNDS:
		_log.errors.clear()
		var script := GDScript.new()
		script.source_code = source
		if script.reload() == OK and _log.errors.is_empty():
			return []
		var changed := false
		var hard: PackedStringArray = []
		for error in _log.errors:
			var text: String = error.text
			var found := missing_type.search(text)
			var is_type := found != null
			if found == null:
				found = missing_name.search(text)
			if found:
				var name := found.get_string(1)
				is_type = is_type or _is_type_name(name)
				if stubbed.has(name):
					continue
				if is_type and not _defined.has(name) and not _known.has(name):
					hard.append("unknown class or autoload %s" % name)
				stubbed[name] = true
				source = _stub(source, name, is_type)
				changed = true
				continue
			found = missing_function.search(text)
			if found and (_defined.has(found.get_string(1)) or _known.has(found.get_string(1))):
				if not stubbed.has(found.get_string(1)):
					stubbed[found.get_string(1)] = true
					source += "func %s(...args): return args\n" % found.get_string(1)
					changed = true
				continue
			if text.contains("Cannot infer the type of"):
				var lines := source.split("\n")
				var at: int = error.line - 1
				if at >= 0 and at < lines.size() and lines[at].contains(":="):
					lines[at] = lines[at].replace(":=", "=")
					source = "\n".join(lines)
					changed = true
					continue
			hard.append(text.trim_prefix("Parse Error: ").trim_prefix("Compile Error: "))
		if not hard.is_empty():
			return hard
		if not changed:
			break
	return ["does not compile"]


func _is_type_name(name: String) -> bool:
	return name[0] != "_" and name[0] == name[0].to_upper() and name != name.to_upper()


func _stub(source: String, name: String, is_type: bool) -> String:
	var rules := {
		"(?m)^(@abstract class_name CheckedSample )?extends %s\\b.*$": "$1extends Node",
		"\\[[^\\[\\]]*\\b%s\\b(\\.\\w+)*(, *[\\w.]+)?\\](?=\\s*(=|,|\\)|:|$|\\n))": "",
		"(->\\s*)%s\\b(\\.\\w+)*": "$1Variant",
		"(:\\s*)%s\\b(\\.\\w+)*(?=\\s*(=|,|\\)|:|$|\\n|in\\b))": "$1Variant",
		"\\s+as\\s+%s\\b": "",
		"\\bis\\s+(not\\s+)?%s\\b": "!= null",
	}
	if is_type:
		for rule: String in rules:
			source = RegEx.create_from_string(rule % name).sub(source, rules[rule], true)
	return source + "static var %s\n" % name


func _fail(file: String, message: String) -> void:
	_failures["%s\t%s" % [file, message.strip_edges().replace("\n", " ")]] = true
