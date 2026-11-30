extends Node
## Development (sweep 28, docs/sweeps.md): the other actors of the field against the original.
## Run: godot --headless --path godot -- --field-actors-test=<traces folder>
## The traces of tools/field/trace.mjs record, as every field tick starts, each map actor's record
## (position, facing, flags, behaviour byte, timer, set, size) with its sprite's action, direction
## and next step, and the random draws (f_88e00) made until the next tick. For each tick the
## port is put in the recorded state, moves the party with the recorded input, then runs its
## actor loop (Actors.behave / respawn, as scripts/screens/field.gd does) on the recorded draws;
## every actor must then be as the next tick recorded it. A contact the port raises must be
## where the trace stops ticking (a battle or a talk starts).

signal finished(next: String, args: Dictionary)

const FieldMap := preload("res://scripts/field/field_map.gd")
const FieldLogic := preload("res://scripts/field/field_logic.gd")
const Actors := preload("res://scripts/events/actors.gd")


func _ready() -> void:
	var dir := ""
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--field-actors-test="):
			dir = arg.trim_prefix("--field-actors-test=")
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	var names: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".json") and (only == "" or f.get_basename() in only.split(",")):
			names.append(f.get_basename())
	names.sort()
	var total := 0
	var good := 0
	var traces := 0
	var moved := 0
	var draws := 0
	for name: String in names:
		var t: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(name + ".json")))
		if not t is Dictionary or t["ticks"].size() < 2 or not t["ticks"][0].has("actors"):
			continue
		var r: Array = _run(t)
		if r[1] == 0:
			continue
		traces += 1
		total += r[1]
		good += r[0]
		moved += r[3]
		draws += r[4]
		if r[0] != r[1]:
			print("%-14s %d/%d ticks  %s" % [name, r[0], r[1], r[2]])
	print("field actors test: %d traces, %d of %d ticks identical (%d actor moves, %d random draws)" % [traces, good, total, moved, draws])
	Audio.quit(0 if good == total else 1)


func _run(t: Dictionary) -> Array:
	var f0: Dictionary = t["frames"][0]
	var map = FieldMap.load_map(str(f0["map"]))
	if map == null:
		return [0, 0, "", 0, 0]
	var party: Array = f0["party"]
	var field = FieldLogic.new(map, party, Vector2i(f0["view"][0], f0["view"][1]))
	field.slide = f0["slideTable"].map(func(v: float) -> int: return int(v))
	field.last_trigger = f0["lastTrigger"]
	field.pending = f0["pendingTrigger"]
	field.auto_walk = f0["autoWalk"]
	field.mouse_mode = f0["mouseMode"]
	if f0.has("subView"):
		map.sub_origin = Vector2i(f0["subView"][0], f0["subView"][1])
	var sprites: Array = []
	for i in 32:
		sprites.append(Actors.new_sprite())
	# the actors' homes (respawn) come from the map's EVT
	var homes := {}
	var ev: Dictionary = map.event if map.event is Dictionary else {}
	for a: Dictionary in ev.get("actors", []):
		homes[3 + int(a["index"])] = Vector2i(int(a["x"]), int(a["y"]))
	var first_warp := INF
	for w in t["warps"]:
		first_warp = minf(first_warp, w["frame"])
	var ticks: Array = t["ticks"]
	var ok := 0
	var count := 0
	var first := ""
	var moves := 0
	var draws := 0
	var before: Array = party
	for j in ticks.size() - 1:
		var k: Dictionary = ticks[j]
		var nx: Dictionary = ticks[j + 1]
		if nx["frame"] >= first_warp or not k.has("rng"):
			break
		# the recorded state as the tick starts
		for i in 3:
			var p: Dictionary = before[i] if i < before.size() else {}
			if p.is_empty():
				continue
			var a = field.act[i]
			a.x = int(p["x"])
			a.y = int(p["y"])
			a.facing = int(p["facing"])
			a.step = int(p["step"])
			a.layer = int(p["layer"])
		var timers := {}
		for i in range(3, 32):
			field.act[i].flags = 0
			field.act[i].visible = 0
			sprites[i]["visible"] = 0
		for r: Array in k["actors"]:
			var i := int(r[0])
			var a = field.act[i]
			a.x = int(r[1])
			a.y = int(r[2])
			a.facing = int(r[3])
			a.flags = int(r[4])
			a.timer = int(r[6])
			a.w = int(r[8])
			a.h = int(r[9])
			a.layer = int(r[4]) & 1
			a.home = homes.get(i, Vector2i.ZERO)
			timers[i] = int(r[6])
			var s: Dictionary = sprites[i]
			var sset = Actors.sprite_set(int(r[7]))
			s["set"] = sset
			s["set_id"] = int(r[7])
			var attr: Array = Actors._attributes(sset)
			a.type = int(attr[9]) if attr.size() > 9 else -1
			s["beh"] = int(r[5])
			s["x"] = a.x
			s["y"] = a.y
			s["layer"] = a.layer
			s["visible"] = int(r[13]) if sset != null else 0
			a.visible = s["visible"]
			if sset != null:
				Actors.set_action(s, int(r[10]), int(r[11]))
				s["step"] = int(r[12])
		field.repel = int(k.get("repel", 0))
		field.tick(int(k["input"]), k.get("mouse"))
		field.view = Vector2i(k["view"][0], k["view"][1])
		# the actor loop of the field tick
		var q: Array = k["rng"]
		var at := [0]
		var bad_draw := [false]
		var rand := func(n: int) -> int:
			if at[0] >= q.size() or int(q[at[0]][0]) != n:
				bad_draw[0] = true
				return 0
			at[0] += 1
			return int(q[at[0] - 1][1])
		var contact := -1
		for i in range(3, 32):
			var s: Dictionary = sprites[i]
			if (int(s["visible"]) & 0x80) and s["set"] != null and (field.act[i].flags & 0x80):
				if Actors.behave(field, s, i, timers, rand) and contact < 0:
					contact = i
			elif field.act[i].flags & 0x40:
				Actors.respawn(field, s, i)
		field.clamp_actors()
		draws += at[0]
		# against the next tick's start
		var miss := ""
		if bad_draw[0] or at[0] != q.size():
			miss = "draws: the port took %d of the %d recorded%s" % [at[0], q.size(), " (another bound)" if bad_draw[0] else ""]
		for r: Array in nx["actors"]:
			var i := int(r[0])
			var a = field.act[i]
			var s: Dictionary = sprites[i]
			var tm: int = int(timers.get(i, a.timer)) if (a.flags & 0x80) else a.timer
			var got := [a.x, a.y, a.facing, a.flags, int(s.get("beh", 0)), tm]
			var want := [int(r[1]), int(r[2]), int(r[3]), int(r[4]), int(r[5]), int(r[6])]
			if s["set"] != null and (a.flags & 0x80) and (int(r[13]) & 0x80):
				got.append_array([int(s["dir"]), int(s["step"]), int(s["action"])])
				want.append_array([int(r[11]), int(r[12]), int(r[10])])
			if got != want and miss == "":
				miss = "actor %d: port %s, original %s (x, y, facing, flags, behaviour, timer, direction, step, action)" % [i, str(got), str(want)]
		for r: Array in k["actors"]:
			for r2: Array in nx["actors"]:
				if r[0] == r2[0] and (r[1] != r2[1] or r[2] != r2[2]):
					moves += 1
		count += 1
		if miss == "":
			ok += 1
		elif first == "":
			first = "first miss f%d: %s" % [int(k["frame"]), miss]
		before = k["party"]
	return [ok, count, first, moves, draws]
