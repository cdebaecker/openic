extends Node
## Development (sweep 18, docs/sweeps.md): the party's place after a door or a warp, on every map,
## against the original's f_7a100 called in the emulator (node tools/sweep/arrivals_emu.mjs):
## every trigger of the map as the destination (and one the map does not have), the four facings,
## offsets in the trigger left that are negative, inside, equal to its size and larger.
## Run: godot --headless --path godot -- --arrivals-test=<json>

signal finished(next: String, args: Dictionary)

const Field := preload("res://scripts/screens/field.gd")
const FieldMap := preload("res://scripts/field/field_map.gd")


func _ready() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--arrivals-test="):
			path = a.trim_prefix("--arrivals-test=")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var cases := 0
	var bad := 0
	var bad_maps := {}
	for id: String in data["maps"]:
		var m: Dictionary = data["maps"][id]
		var map = FieldMap.load_map(id)
		if map == null:
			print("FAIL %s: the map does not load" % id)
			bad += 1
			continue
		if map.triggers.size() != int(m["triggers"]):
			print("FAIL %s: %d triggers, the original has %d" % [id, map.triggers.size(), int(m["triggers"])])
			bad += 1
		for c: Array in m["cases"]:
			cases += 1
			var f := int(c[1])
			var tiles: Array = Field.arrival_party(map.triggers, int(c[0]), f, Vector2i(int(c[2]), int(c[3])), m.get("widths", [2, 2, 2]))
			var lead: Vector2i = tiles[0]
			var ok := true
			for k in 3:
				var p: Vector2i = tiles[k]
				if p != Vector2i(int(c[4 + 3 * k]), int(c[5 + 3 * k])) or f != int(c[6 + 3 * k]):
					ok = false
			if not ok:
				bad += 1
				bad_maps[id] = int(bad_maps.get(id, 0)) + 1
				if int(bad_maps[id]) <= 3:
					print("FAIL %s trigger %d facing %d offset %d,%d: leader %s, the original %d,%d facing %d (then %d,%d and %d,%d)" % [
						id, int(c[0]), f, int(c[2]), int(c[3]), lead, int(c[4]), int(c[5]), int(c[6]), int(c[7]), int(c[8]), int(c[10]), int(c[11])])
	print("arrivals test: %d maps, %d cases, %d differ%s" % [data["maps"].size(), cases, bad,
		"" if bad_maps.is_empty() else " (maps: %s)" % ", ".join(bad_maps.keys())])
	Audio.quit(1 if bad else 0)
