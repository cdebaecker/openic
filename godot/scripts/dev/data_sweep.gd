extends Node
## Development (sweep 1, docs/sweeps.md): loads every map as the field does (layers, tilesets, EVT,
## actors and their sprite sets, battle background) and prints one line per map with what did not
## load: "SWEEP <map> ..." and a "SWEEP total" line. An actor without a sprite is listed with its
## sprite set id; tools/sweep/data_refs.py tells which of those the original has none for either.
## Run: godot --headless --path godot -- --data-sweep

signal finished(next: String, args: Dictionary)

const FieldMap := preload("res://scripts/field/field_map.gd")
const FieldLogic := preload("res://scripts/field/field_logic.gd")
const Programs := preload("res://scripts/events/programs.gd")
const Actors := preload("res://scripts/events/actors.gd")
const BattleView := preload("res://scripts/battle/battle_view.gd")


func _ready() -> void:
	var bad := 0
	var maps := FieldMap.map_ids()
	var view := BattleView.new()
	for id: String in maps:
		var notes: Array = []
		var map = FieldMap.load_map(id)
		if map == null:
			print("SWEEP %s: the map does not load" % id)
			bad += 1
			continue
		var prog: Dictionary = Programs.load_map(id)
		if prog.is_empty():
			notes.append("no EVT program")
		else:
			var party := []
			for i in 3:
				party.append({"x": 0, "y": 0, "set": i})
			var field = FieldLogic.new(map, party, Vector2i.ZERO)
			var sprites: Array = []
			sprites.resize(32)
			Actors.load_actors(prog, field, sprites, party, 0, func(_n: int) -> bool: return false)
			var raw: PackedByteArray = prog["actors"]
			var none: Array = []
			for i in range(3, int(prog["raw"][17]) + 3):
				var slot: int = raw[16 + 8 * (i - 3) + 4]
				var set_id: int = raw[slot] if slot < 16 else 0xff
				if sprites[i]["set"] == null and set_id != 0xff:
					none.append("%d:set %d" % [i, set_id])
			if not none.is_empty():
				notes.append("actors without a sprite " + ", ".join(none))
		if map.info.get("battleMap") != null and not view.load_background(id):
			notes.append("no battle background")
		if not notes.is_empty():
			bad += 1
			print("SWEEP %s: %s" % [id, "; ".join(notes)])
	print("SWEEP total: %d maps, %d with notes" % [maps.size(), bad])
	get_tree().quit()
