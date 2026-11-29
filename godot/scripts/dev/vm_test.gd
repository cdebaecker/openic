extends Node
## Development: replays the golden logs of the reference VM (tools/events/vm/golden.mjs: random
## programs and real scripts, stub host) through the GDScript VM and compares every instruction,
## builtin call and return, the final status and the final state block.
## Run: godot --headless --path godot -- --vm-test=<golden.json> [--vm-dump=<folder>]
## The file of tools/sweep/vm_all.mjs (every entry of every program, several start states and host
## answers) has the MD5 of each log instead of the log; --vm-dump writes the port's log of the
## first failing cases there.

signal finished(next: String, args: Dictionary)

const VM := preload("res://scripts/events/vm.gd")
const GameState := preload("res://scripts/events/game_state.gd")
const Programs := preload("res://scripts/events/programs.gd")


class StubHost:
	var log := PackedStringArray()
	var stub := "a"   # the host builtins' answer: a = (arg0 + n) & 0xffff, z = 0, o = 1

	func builtin(n: int, args: Array[int], _vm) -> int:
		if stub == "z":
			return 0
		if stub == "o":
			return 1
		return (args[0] + n) & 0xffff

	func message(_offset: int, _vm) -> void:
		pass

	func warp(_info: Dictionary, _vm) -> void:
		pass

	func trace(e: Dictionary) -> void:
		match e["e"]:
			"i":
				log.append("%d,%d,%d,%d,%d,%d,%d" % [e["pc"], e["op"], e["depth"], e["t"], e["v"], e["r0"], e["nest"]])
			"s":
				log.append("s%d:%s" % [e["n"], ",".join(e["args"].map(func(x: int) -> String: return str(x)))])
			"r":
				log.append("r%d:%d" % [e["n"], e["value"]])


func _ready() -> void:
	var file := ""
	var dump := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--vm-test="):
			file = arg.trim_prefix("--vm-test=")
		if arg.begins_with("--vm-dump="):
			dump = arg.trim_prefix("--vm-dump=")
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	var main := Programs.load_scn("IC_MAIN.SCN")
	var maps := {"CONSULT.SCN": Programs.load_scn("CONSULT.SCN")}
	var states: Array = golden.get("states", [])
	var ok := 0
	var instr := 0
	var instr_ok := 0
	var shown := 0
	for c: Dictionary in golden["cases"]:
		var pname: String = c["prog"]
		var prog: Dictionary = main if pname == "IC_MAIN.SCN" else maps.get(pname, {})
		if prog.is_empty():
			prog = Programs.load_map(pname)
			maps[pname] = prog
		if c["patch"] != null:
			prog = prog.duplicate()
			var code: PackedByteArray = prog["code"].duplicate()
			var patch := Marshalls.base64_to_raw(c["patch"]["b64"])
			for i in patch.size():
				code[int(c["patch"]["at"]) + i] = patch[i]
			prog["code"] = code
		var map_prog: Dictionary = prog if prog["kind"] == "map" else maps.get("A00", Programs.load_map("A00"))
		var host := StubHost.new()
		host.stub = str(c.get("stub", "a"))
		var state := GameState.new()
		var si := int(c.get("state", -1))
		if si >= 0 and si < states.size() and states[si] != null:
			var start := Marshalls.base64_to_raw(states[si])
			for k in mini(start.size(), state.block.size()):
				state.block[k] = start[k]
		var vm := VM.new(prog, state, host, {"main": main, "map": map_prog})
		var status: String = await vm.run(int(c["entry"]), int(c.get("r0", -1)), 20000)
		if c.has("hash"):
			# the log's MD5 only (tools/sweep/vm_all.mjs)
			instr += int(c["lines"])
			if host.log.size() == int(c["lines"]) and status == c["status"] and "\n".join(host.log).md5_text() == c["hash"] \
					and Marshalls.raw_to_base64(state.block).md5_text() == c["block"]:
				ok += 1
				instr_ok += int(c["lines"])
			else:
				if shown < 40:
					print("%s: status %s/%s, log %d/%d lines" % [c["name"], status, c["status"], host.log.size(), int(c["lines"])])
				if dump != "" and shown < 12:
					DirAccess.make_dir_recursive_absolute(dump)
					var f := FileAccess.open(dump.path_join(str(c["name"]).replace("/", "_").replace("@", "_") + ".log"), FileAccess.WRITE)
					f.store_string("\n".join(host.log) + "\nstatus " + status + "\n")
				shown += 1
			continue
		var want: Array = c["log"]
		var same: bool = host.log.size() == want.size() and status == c["status"] \
			and Marshalls.raw_to_base64(state.block) == c["block"]
		var first := -1
		for i in mini(host.log.size(), want.size()):
			if host.log[i] == want[i]:
				instr_ok += 1
			elif first < 0:
				first = i
		instr += want.size()
		if same and first < 0:
			ok += 1
		elif shown < 8:
			shown += 1
			var at := first if first >= 0 else mini(host.log.size(), want.size())
			var mine := host.log[at] if at < host.log.size() else "-"
			var theirs: String = want[at] if at < want.size() else "-"
			print("%s: status %s/%s, log %d/%d, first difference at %d: godot %s reference %s" % [
				c["name"], status, c["status"], host.log.size(), want.size(), at, mine, theirs])
	print("vm cases %d/%d, log lines %d/%d" % [ok, golden["cases"].size(), instr_ok, instr])
	get_tree().quit()
