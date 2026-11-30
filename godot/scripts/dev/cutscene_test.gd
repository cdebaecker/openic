extends Node
## Development: every map cutscene through the port's player (scripts/events/cutscene.gd) against
## the logs of the reference player (tools/sweep/cutscenes_all.mjs, which describes the set-up:
## party of three below the first trigger, a host that does nothing).
## Run: godot --headless --path godot -- --cutscene-test=<cutscenes_all.json> [--cutscene-dump=<folder>]
## The camera is the field's (FieldLogic.camera_at), as in the game.

signal finished(next: String, args: Dictionary)

const Cutscene := preload("res://scripts/events/cutscene.gd")
const Actors := preload("res://scripts/events/actors.gd")
const Programs := preload("res://scripts/events/programs.gd")
const FieldMap := preload("res://scripts/field/field_map.gd")
const FieldLogic := preload("res://scripts/field/field_logic.gd")


class Host:
	var log := PackedStringArray()
	var limit := 4000
	var requests := 0
	var field
	var part1 := PackedByteArray()
	var count := 0
	var sprites: Array = []
	var n_actors := 3
	var party_size := 3
	var view: Vector2i:
		get:
			return field.view
		set(v):
			field.view = v
	var bounds := Rect2i()
	var triggers: Array = []
	var pending_trigger := -1
	var picture_mode := 0
	var resume_pending := false
	var wait_vsyncs := 5

	func frame(vsyncs: int) -> void:
		var parts := PackedStringArray(["frame %d view %d,%d" % [vsyncs, field.view.x, field.view.y]])
		for i in n_actors:
			var s: Dictionary = sprites[i]
			parts.append("%d:%d,%d,%d,%d,%d,%d,%d" % [i, s["x"], s["y"], s["action"], s["dir"], s["frame"], s["visible"], s["layer"]])
		log.append(" ".join(parts))

	func redraw() -> void:
		log.append("redraw")

	func message_cutscene(key: int, window: int) -> void:
		log.append("message %d %d" % [key, window])

	func wait_click() -> void:
		log.append("waitClick")

	func clear_window() -> void:
		log.append("clearWindow")

	func continue_message() -> void:
		log.append("continueMessage")

	func close_windows() -> void:
		log.append("closeWindows")

	func close_picture() -> void:
		log.append("closePicture")

	func picture(n: int) -> void:
		log.append("picture %d" % n)

	func music_fade_out(n: int) -> void:
		log.append("musicFadeOut %d" % n)

	func music_keep_alive() -> void:
		pass

	func music_start() -> void:
		log.append("musicStart")

	func sound(n: int) -> void:
		log.append("sound %d" % n)

	func palette(colours: Dictionary) -> void:
		log.append("palette %d" % colours.size())

	func restore_palette() -> void:
		log.append("restorePalette")

	func map_anim(slot: int, code: int, value: int) -> void:
		log.append("mapAnim %d %d %d" % [slot, code, value])

	func map_anim_done(_slot: int, _code: int, pass_no: int) -> bool:
		return pass_no >= 2


func _ready() -> void:
	var file := ""
	var dump := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cutscene-test="):
			file = arg.trim_prefix("--cutscene-test=")
		if arg.begins_with("--cutscene-dump="):
			dump = arg.trim_prefix("--cutscene-dump=")
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	var ok := 0
	var shown := 0
	var cases: Array = golden["cases"]
	for c: Dictionary in cases:
		var id: String = c["map"]
		var px := int(c["px"])
		var py := int(c["py"])
		var map = FieldMap.load_map(id)
		var prog := Programs.load_map(id)
		var party := []
		for k in 3:
			party.append({"x": px, "y": py + k, "set": k})
		var host := Host.new()
		host.field = FieldLogic.new(map, party, Vector2i(maxi(0, px - 11), maxi(0, py - 10)))
		host.sprites.resize(32)
		Actors.load_actors(prog, host.field, host.sprites, party, 0, func(_n: int) -> bool: return false)
		host.part1 = prog["part1"]
		host.count = prog["cutscene_count"]
		host.n_actors = int(prog["raw"][17]) + 3
		host.triggers = Programs.entries(prog)["triggers"]
		host.pending_trigger = 0 if not host.triggers.is_empty() else -1
		host.bounds = Rect2i(0, 0, map.width * 2, map.height * 2)
		var cs := Cutscene.new(host)
		await cs.run(int(c["n"]))
		var text := "\n".join(host.log)
		if text.md5_text() == c["hash"]:
			ok += 1
		else:
			shown += 1
			if shown <= 40:
				print("DIFF %s cutscene %d: %d lines (reference %d)" % [id, c["n"], host.log.size(), c["lines"]])
			if dump != "" and shown <= 60:
				DirAccess.make_dir_recursive_absolute(dump)
				var f := FileAccess.open(dump.path_join("%s_%d.txt" % [id, c["n"]]), FileAccess.WRITE)
				f.store_string(text)
				f.close()
	print("cutscenes: %d/%d identical" % [ok, cases.size()])
	get_tree().quit(0 if ok == cases.size() else 1)
