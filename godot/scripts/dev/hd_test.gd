extends Node
## Development (sweep 24, docs/sweeps.md): every HD picture the game can ask for.
## Run: godot --headless --path godot -- --hd-test=<out dir>
##      python tools/sweep/hd_art.py <out dir>          (the pictures themselves, texel by texel)
## Everything that registers an index image for HD drawing is loaded as the game loads it: every
## map (tilesets, actors' and party's sprite sets, battle background), every sprite set id of the
## game's table, every battle sprite set,
## the frames and panel tiles, every event picture, every picture of the cutscene timelines.
## For each key: is there a baked picture (user://hd, built and current)? Then the reverse: baked
## pictures nothing asked for. The index images are written to <out dir> with list.json for the
## Python half, which checks each picture against its index image.

signal finished(next: String, args: Dictionary)

const HdArt := preload("res://scripts/hd/hd_art.gd")
const FieldMap := preload("res://scripts/field/field_map.gd")
const FieldLogic := preload("res://scripts/field/field_logic.gd")
const FieldScreenImage := preload("res://scripts/field/field_screen_image.gd")
const Programs := preload("res://scripts/events/programs.gd")
const Actors := preload("res://scripts/events/actors.gd")
const BattleView := preload("res://scripts/battle/battle_view.gd")
const BattleSpriteSet := preload("res://scripts/battle/battle_sprite_set.gd")


func _ready() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hd-test="):
			out = a.trim_prefix("--hd-test=")
	var fails := 0
	if not HdArt.built():
		print("FAIL the HD pictures are not built (or not for this game data): choose HD in the options first")
		Audio.quit(1)
		return
	HdArt.track = true
	# the field
	FieldScreenImage.new()
	var view := BattleView.new()
	for id: String in FieldMap.map_ids():
		var map = FieldMap.load_map(id)
		if map == null:
			continue
		var prog: Dictionary = Programs.load_map(id)
		if not prog.is_empty():
			var party := []
			for i in 3:
				party.append({"x": 0, "y": 0, "set": i})
			var sprites: Array = []
			sprites.resize(32)
			Actors.load_actors(prog, FieldLogic.new(map, party, Vector2i.ZERO), sprites, party, 0, func(_n: int) -> bool: return false)
		if map.info.get("battleMap") != null:
			view.load_background(id)
	# every sprite set a script can give an actor (the 256 ids of the game's table)
	for id in 256:
		Actors.sprite_set(id)
	# the battles: every sprite set of the game data
	var d := DirAccess.open(GameData.path("battle/sprites"))
	if d != null:
		for f in d.get_files():
			if f.ends_with(".json"):
				BattleSpriteSet.load_set(f.trim_suffix(".json"))
	var keys: Dictionary = HdArt.registered.duplicate()
	# loaded by the views when they first draw (scripts/field/field_view.gd), the event pictures
	# (scripts/screens/field.gd) and the cutscenes' (scripts/screens/cutscene.gd): by their rule
	var later := {"frame/window": "frame/window.idx.png", "ui/asdf": "ui/asdf.idx.png"}
	for p in GameData.json("gep/index.json").get("pictures", []):
		later["gep/" + str(p["idx"]).trim_suffix(".idx.png")] = "gep/" + str(p["idx"])
	for name: String in ["opening", "ending"]:
		for step in GameData.json("cutscenes/%s.json" % name).get("steps", []):
			for op in step["do"]:
				if op["op"] in ["loadPic", "loadGrp"]:
					var base := str(op["file"]).replace("\\", "/").get_basename()
					later["pic/" + base] = "pic/%s.idx.png" % base
	for key: String in later:
		if keys.has(key):
			continue
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(GameData.path(later[key]))) != OK:
			print("FAIL %s: no index image %s" % [key, later[key]])
			fails += 1
			continue
		img.convert(Image.FORMAT_R8)
		keys[key] = img
	# asked for and not baked
	var list: Array = []
	var kinds := {}
	for key: String in keys:
		var kind := key.get_slice("/", 0) + ("/" + key.get_slice("/", 1) if key.begins_with("battle/") else "")
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		var path := ProjectSettings.globalize_path(HdArt.file_of(key))
		if not FileAccess.file_exists(path):
			print("FAIL %s: asked for, no baked picture" % key)
			fails += 1
			continue
		var img: Image = keys[key]
		var idx := out.path_join(key + ".png")
		DirAccess.make_dir_recursive_absolute(idx.get_base_dir())
		var r8 := img.duplicate() as Image
		r8.convert(Image.FORMAT_R8)   # (saved as it is: red = the index)
		r8.save_png(idx)
		# pictures shown with doubled lines are baked from their doubled image
		# (tiles: baked one 16x16 tile at a time, each as if repeated around itself)
		list.append({"key": key, "index": idx, "hd": path, "lines": 2 if kind in ["pic", "gep"] else 1,
			"tiles": kind in ["data", "battle/backgrounds"] or key in ["frame/window", "ui/asdf"]})
	# baked and never asked for
	var baked := _pngs(ProjectSettings.globalize_path(HdArt.DIR), "")
	var dead := 0
	for key: String in baked:
		if not keys.has(key):
			dead += 1
			if dead <= 20:
				print("unused: %s is baked, nothing asks for it" % key)
	var f := FileAccess.open(out.path_join("list.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(list))
	f.close()
	print("hd test: %d keys asked for %s, %d baked pictures, %d asked for and missing, %d baked and unused" % [
		keys.size(), kinds, baked.size(), fails, dead])
	Audio.quit(1 if fails else 0)


func _pngs(dir: String, prefix: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for sub in d.get_directories():
		out.append_array(_pngs(dir.path_join(sub), prefix + sub + "/"))
	for f in d.get_files():
		if f.ends_with(".png"):
			out.append(prefix + f.trim_suffix(".png"))
	return out
