extends Node
## Development (sweep 16, docs/sweeps.md): every battle message in English and French.
## Run: godot --headless --path godot -- --battle-fit=<battle golden.json>
## Two sets of messages go through the battle screen's own expansion (template of the glossary,
## names, numbers, word wrap):
##   - every message of every golden battle with its recorded arguments;
##   - every template with every combatant name in its name slots and the largest numbers.
## Reported, one line per distinct text:
##   rows      the message needs more rows than the message window has
##   wide      a line is wider than the window (a word longer than a line)
##   japanese  Japanese text left in the translated message (no glossary template, or a name
##             without a translation)

signal finished(next: String, args: Dictionary)

const BattleScreen := preload("res://scripts/battle/battle_screen.gd")
const BD := preload("res://scripts/battle/battle_data.gd")
const GameState := preload("res://scripts/events/game_state.gd")


class Layer:
	func put_pixel_value(_pos: Vector2i, _ch: String, _pixel: Variant) -> void:
		pass

	func clear_rect(_r: Variant) -> void:
		pass


class Events:
	var windows: Array = []


class Field:
	var state := GameState.new()
	var layer := Layer.new()
	var events := Events.new()
	var ui_boxes: Array = []

	func render() -> void:
		pass


var _seen := {}
var _counts := {}
var _checked := 0


func _check(screen: Object, lang: String, tmpl: PackedByteArray, args: Dictionary, what: String) -> void:
	var bytes: PackedByteArray = screen._expand(tmpl, args)
	if bytes.is_empty():
		return
	_checked += 1
	var text := GameText.decode(bytes)
	var why := PackedStringArray()
	var lines := text.split("\n")
	if lines.size() > BattleScreen.MESSAGE.size.y:
		why.append("rows %d" % lines.size())
	# columns: two per character of a two-byte code
	var row := 0
	var i := 0
	var kana := false
	while i < bytes.size():
		var c := bytes[i]
		if c == 0x0a:
			row = 0
			i += 1
			continue
		if (c >= 0x81 and c <= 0x9f) or (c >= 0xe0 and c <= 0xfc):
			if i + 1 < bytes.size() and ((c == 0x82 and bytes[i + 1] >= 0x9f) or c == 0x83 or c >= 0x88):
				kana = true
			row += 2
			i += 2
		else:
			row += 1
			i += 1
		if row > BattleScreen.MESSAGE.size.x - 2 and not why.has("wide"):
			why.append("wide")
	if kana:
		why.append("japanese")
	if why.is_empty():
		return
	var key := lang + ",".join(why) + text
	if _seen.has(key):
		return
	_seen[key] = true
	for w: String in why:
		var k := lang + " " + w.split(" ")[0]
		_counts[k] = int(_counts.get(k, 0)) + 1
	print("%s %s (%s): \"%s\"" % [lang, ", ".join(why), what, text.replace("\n", " / ")])


func _ready() -> void:
	var file := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--battle-fit="):
			file = arg.trim_prefix("--battle-fit=")
	var screen: Object = BattleScreen.new(Field.new())
	screen.data = BD.load_battle_data()
	var data: Dictionary = screen.data
	# name ids of table 0 (combatants)
	var ids: Array[int] = []
	var raw: PackedByteArray = data["raw"]
	var a: int = data["off"][0]
	while a + 4 < raw.size() and raw[a] != 0xff:
		ids.append(raw[a])
		a += 5
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file)) if file != "" else {"cases": []}
	for lang: String in ["en", "fr"]:
		GameText.language = lang
		for c: Dictionary in golden["cases"]:
			for e: Dictionary in c["log"]:
				if str(e["t"]) == "msg":
					_check(screen, lang, screen._log_template(e), e["args"], str(c["name"]))
		for addr: int in data["messages"]:
			var tmpl: PackedByteArray = screen._template(addr)
			# attack names (爪, 機銃 ...) are in the same list: they only appear in a message's slot
			var plain := GameText.decode(tmpl)
			if GameText.name_of(plain) != plain:
				continue
			for id: int in ids:
				for id2: int in [ids[0], id]:
					_check(screen, lang, tmpl, {"d9e": 65535, "da0": 65535, "da2": 65535, "db0": id, "db2": id2, "db4": id,
						"db6": 0, "db8": 0, "dba": 0}, "template $%x" % addr)
	var parts := PackedStringArray()
	for k: String in _counts:
		parts.append("%s %d" % [k, _counts[k]])
	print("battle fit: %d messages checked, %d findings (%s)" % [_checked, _seen.size(), ", ".join(parts)])
	get_tree().quit(0 if _seen.is_empty() else 1)
