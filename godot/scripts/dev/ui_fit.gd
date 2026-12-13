extends Node
## Development (sweep 12, docs/sweeps.md): every menu screen printed by the UI toolkit with every
## item, weapon, armour, spell, character, shop row, place and music title, in English and in
## French, against the same screen in Japanese (the layout the original's windows are made for).
## Run: godot --headless --path godot -- --ui-fit=<state block, e.g. ../work/route-emu/960.block>
## The screens are printed into a recording layer the way scripts/systems/ui_commands.gd prints
## them. Reported, one line per distinct text:
##   wraps     a line of a fixed-layout screen uses more lines than in Japanese (it reached the
##             window's right edge and went on below)
##   outside   text is printed below the window's last row (flowing messages wrap in Japanese
##             too; only leaving the window counts for them)
##   overlaps  a glyph is printed over another (an entry of a two-column list runs into the next
##             column, a name runs into the field after it)
##   shifted   a number of an aligned screen is not in the column it has in Japanese

signal finished(next: String, args: Dictionary)

const SYS := preload("res://scripts/systems/systems_model.gd")
const UiScreens := preload("res://scripts/systems/ui_screens.gd")
const UiToolkit := preload("res://scripts/systems/ui_toolkit.gd")
const GameState := preload("res://scripts/events/game_state.gd")
const MessageEngine := preload("res://scripts/events/message_engine.gd")


class Layer:
	var frames: Array = [[]]

	func put_pixel_value(pos: Vector2i, ch: String, _pixel: Variant) -> void:
		frames[-1].append([pos, ch])

	func clear_rect(_r: Variant) -> void:
		if not frames[-1].is_empty():
			frames.append([])


class Events:
	var windows: Array = []


class Host:
	var layer := Layer.new()
	var events := Events.new()
	var ui_boxes: Array = []
	var limit_y := 1 << 30   # the pixel row of the last text row of the window printed into

	func render() -> void:
		pass


var _scenes: Array = []   # [label, aligned, Callable(ui), flow]
var _seen := {}
var _findings := 0
var _counts := {}


func _scene(label: String, aligned: bool, fn: Callable, flow := false) -> void:
	_scenes.append([label, aligned, fn, flow])


## [frames, limit_y]
func _play(fn: Callable, lang: String) -> Array:
	GameText.language = lang
	var host := Host.new()
	fn.call(UiToolkit.new(host))
	return [host.layer.frames, host.limit_y]


func _open(ui: Object, win_name: String) -> Dictionary:
	var win: Dictionary = ui.open(win_name)
	ui.host.limit_y = MessageEngine.cell_pos(win, 0, int(win["h"]) - 1).y
	return win


static func _digit(ch: String) -> String:
	if ch.length() != 1:
		return ""
	var c := ch.unicode_at(0)
	if c >= 0x30 and c <= 0x39:
		return ch
	return ""   # (full-width digits are parts of names, not number fields)


## One printed frame: cells, rows used, glyphs printed over another, digit cells.
static func _measure(frame: Array) -> Dictionary:
	var cells := {}
	var over: Array = []
	var max_y := -1
	for p: Array in frame:
		var pos: Vector2i = p[0]
		var ch: String = p[1]
		if ch.strip_edges() == "" or ch == "　":
			continue
		if cells.has(pos) and cells[pos] != ch:
			over.append(pos)
		cells[pos] = ch
		max_y = maxi(max_y, pos.y)
	return {"cells": cells, "over": over, "max_y": max_y}


static func _row(cells: Dictionary, y: int) -> String:
	var xs: Array = []
	for pos: Vector2i in cells:
		if pos.y == y:
			xs.append(pos.x)
	xs.sort()
	var s := ""
	var last := -1000
	for x: int in xs:
		if last > -1000 and x - last > 12:
			s += " "
		s += cells[Vector2i(x, y)]
		last = x
	return s


static func _all_rows(cells: Dictionary) -> String:
	var ys := {}
	for pos: Vector2i in cells:
		ys[pos.y] = true
	var list: Array = ys.keys()
	list.sort()
	var parts := PackedStringArray()
	for y: int in list:
		parts.append(_row(cells, y))
	return " / ".join(parts)


func _report(lang: String, kind: String, label: String, text: String, ja: String) -> void:
	var key := lang + kind + text
	if _seen.has(key):
		return
	_seen[key] = true
	_findings += 1
	_counts[lang + " " + kind] = int(_counts.get(lang + " " + kind, 0)) + 1
	print("%s %s (%s): \"%s\" <- \"%s\"" % [lang, kind, label, text, ja])


func _compare(label: String, aligned: bool, flow: bool, ja_play: Array, tr_play: Array, lang: String) -> void:
	var ja: Array = ja_play[0]
	var tr: Array = tr_play[0]
	var limit: int = tr_play[1]
	for k in mini(ja.size(), tr.size()):
		var a := _measure(ja[k])
		var b := _measure(tr[k])
		if b["max_y"] > limit and a["max_y"] <= limit:
			_report(lang, "outside", label, _all_rows(b["cells"]), _all_rows(a["cells"]))
		if not flow and b["max_y"] > a["max_y"]:
			_report(lang, "wraps", label, _all_rows(b["cells"]), _all_rows(a["cells"]))
		if b["over"].size() > a["over"].size():
			var rows := {}
			for pos: Vector2i in b["over"]:
				rows[pos.y] = true
			for y: int in rows:
				_report(lang, "overlaps", label, _row(b["cells"], y), _row(a["cells"], y))
		if aligned:
			var rows := {}
			for pos: Vector2i in a["cells"]:
				var d := _digit(a["cells"][pos])
				if d != "" and _digit(str(b["cells"].get(pos, ""))) != d:
					rows[pos.y] = true
			for y: int in rows:
				_report(lang, "shifted", label, _row(b["cells"], y), _row(a["cells"], y))


func _list(ui: Object, win_name: String, header: int, cols: int, rows: int, items: Array) -> void:
	var win: Dictionary = _open(ui, win_name)
	var g: Dictionary = ui.list_geometry(header, items, cols)
	var top := 0
	while true:
		ui.list_draw(win, g, top, rows, items)
		top += rows
		if top >= int(g["total_rows"]):
			break


func _menu(ui: Object, win_name: String, header: int, items: Array) -> void:
	var win: Dictionary = _open(ui, win_name)
	ui.clear(win)
	ui.menu_layout(win, header, items)


func _lines(ui: Object, win_name: String, lines: Array, widen := 0, flow := false) -> void:
	var win: Dictionary = _open(ui, win_name)
	ui.clear(win)
	ui.print_lines(win, lines, widen, flow)


## A static screen: the whole of it, then each line alone (which names the line that wraps).
func _static(label: String, aligned: bool, win_name: String, lines: Array, widen := 0) -> void:
	_scene(label, aligned, func(ui: Object) -> void: _lines(ui, win_name, lines, widen))
	for l: PackedByteArray in lines:
		_scene(label + " line", false, func(ui: Object) -> void: _lines(ui, win_name, [l], widen))


func _state_scenes(block: PackedByteArray, tag: String) -> void:
	var st := GameState.new(block)
	st.block = block.duplicate()
	var s := UiScreens.new(st, SYS)
	for mode in 4:
		_scene("item list " + tag, true, func(ui: Object) -> void: _list(ui, "itemList", 0, 1, 8, s.item_entries(mode)[0]))
	_scene("sell list " + tag, true, func(ui: Object) -> void: _list(ui, "shopList", 0, 1, 8, s.item_entries(3)[0]))
	for slot in 3:
		_static("magic header " + tag, true, "magicHead", s.magic_header(slot))
		_scene("spell list " + tag, false, func(ui: Object) -> void: _list(ui, "magicList", 0, 2, 6, s.spell_entries(slot)[0]))
		_scene("equip header " + tag, true, func(ui: Object) -> void:
			var head: Dictionary = _open(ui, "equipHead")
			var h: Dictionary = s.equip_header(slot)
			ui.clear(head)
			for k in (h["bonus"] as Array).size():
				ui.print_at(head, 25, 2 + k, h["bonus"][k])
			ui.menu_layout(head, 2, h["items"]))
		for row in 5:
			_scene("equip list " + tag, true, func(ui: Object) -> void: _list(ui, "equipList", 0, 1, 6, s.equip_entries(s.member(slot), row)[0]))
		_static("personal data " + tag, true, "personal", s.personal_lines(slot))
	_static("skills " + tag, true, "skills", s.skill_lines())
	_static("battle strength " + tag, true, "strength", s.strength_lines())
	_static("party status " + tag, true, "magicNone", s.party_status_lines())
	_scene("character choice " + tag, false, func(ui: Object) -> void: _menu(ui, "charsel", 0, s.charsel_items([0x80, 0x80, 0x80])))


func _ready() -> void:
	var file := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-fit="):
			file = arg.trim_prefix("--ui-fit=")
	var base := FileAccess.get_file_as_bytes(file)
	var tables: Dictionary = GameData.json("data/systems.json")
	var n_i: int = tables["items"].size()
	var n_w: int = tables["weapons"].size()
	var n_a: int = tables["armour"].size()
	# every code the tables have, 48 per bag; every character in a party at level 99 (all spells),
	# every weapon and armour equipped in turn
	var codes: Array[int] = []
	for c in range(1, n_i):
		codes.append(c)
	for c in range(1, n_w):
		codes.append(0x200 + c)
	for c in range(1, n_a):
		codes.append(0x300 + c)
	# equipped: the weapons and armour the game has (an empty slot of the table, never obtainable,
	# has a type byte past the type names: the personal data would show a shop's name)
	var wv: Array[int] = []
	var av: Array[int] = []
	for c in range(1, n_w):
		if tables["weapons"][c].get("name") != null:
			wv.append(c)
	for c in range(1, n_a):
		if tables["armour"][c].get("name") != null:
			av.append(c)
	var parties := [[0, 1, 2], [3, 4, 5], [6, 7, 0]]
	var rounds := maxi(ceili(codes.size() / 48.0), maxi(n_w, n_a))
	for round in rounds:
		var b := base.duplicate()
		for i in 48:
			var k := round * 48 + i
			var code := codes[k] if k < codes.size() else 0
			if round * 48 < codes.size():
				b.encode_u16(GameState.OFF_ITEMS + 4 * i, code)
				b.encode_u16(GameState.OFF_ITEMS + 4 * i + 2, 9999 if code else 0)
		var party: Array = parties[round % 3]
		b[GameState.OFF_PARTY_COUNT] = 0
		b[GameState.OFF_PARTY_COUNT + 1] = 3
		for i in 3:
			b[GameState.OFF_PARTY + 2 * i] = 0
			b[GameState.OFF_PARTY + 2 * i + 1] = party[i]
		for c in 8:
			var o := GameState.OFF_CHARS + 40 * c
			b[o + 3] = 99
			b[o + 23] = wv[(round + c) % wv.size()]
			for a in 4:
				b[o + 24 + a] = av[(round + c + a) % av.size()]
		_state_scenes(b, "state %d" % round)

	var s0 := UiScreens.new(GameState.new(base), SYS)
	_scene("command menu", false, func(ui: Object) -> void: _menu(ui, "command", 0, s0.command_menu()))
	_scene("status menu", false, func(ui: Object) -> void: _menu(ui, "statusMenu", 0, s0.status_menu()))
	_scene("system menu", false, func(ui: Object) -> void: _menu(ui, "system", 0, s0.system_menu()))
	for save: bool in [true, false]:
		_scene("load menu", false, func(ui: Object) -> void: _menu(ui, "load", 2, s0.load_menu(save)))
	_scene("discard menu", false, func(ui: Object) -> void: _menu(ui, "discard", 0, s0.discard_menu()))
	_scene("confirm menu", false, func(ui: Object) -> void: _menu(ui, "confirm", 0, s0.confirm_menu()))
	_scene("spell mode menu", false, func(ui: Object) -> void: _menu(ui, "spellMode", 1, s0.spell_mode_menu()))
	_scene("item command row", false, func(ui: Object) -> void: _list(ui, "itemCmd", 1, 3, 1, s0.item_command_row()))
	_scene("money", true, func(ui: Object) -> void: _lines(ui, "money", [s0.money_line()], 2))
	for a: int in [0x7e8b8, 0x80e7b]:
		_scene("message", false, func(ui: Object) -> void:
			var w: Dictionary = _open(ui, "magicNone")
			ui.print_bytes(w, s0.cstr(a), true), true)
	_scene("speeds", false, func(ui: Object) -> void:
		var win: Dictionary = _open(ui, "speed")
		ui.menu_layout(win, 0, s0.speed_lines())
		win["w"] += 2
		for r in 3:
			ui.print_at(win, 13, 4 + r, UiScreens.speed_marker(8 if r else 0))
		win["w"] -= 2)
	for on: bool in [true, false]:
		_scene("switches", false, func(ui: Object) -> void: _menu(ui, "switches", 2, s0.switch_items([on, on, on, on])))
	for title: Variant in tables["music"]:
		_scene("music menu", false, func(ui: Object) -> void:
			var win: Dictionary = _open(ui, "bgm")
			ui.clear(win)
			ui.print_bytes(win, s0.bgm_text(str(title)))
			ui.print_at(win, 36, 0, PackedByteArray([0x81, 0xa3]))
			ui.print_at(win, 36, 5, PackedByteArray([0x81, 0xa5])))
	var sums := []
	for p: Dictionary in tables["places"]:
		sums.append({"level": 99, "place": p["name"], "map": p["id"]})
		if sums.size() == 8:
			var eight := sums.duplicate()
			_scene("save slots", false, func(ui: Object) -> void: _menu(ui, "slots", 2, s0.slot_items(true, eight)))
			sums = []
	sums.append(null)
	var rest := sums.duplicate()
	_scene("save slots", false, func(ui: Object) -> void: _menu(ui, "slots", 2, s0.slot_items(true, rest)))
	for shop: Dictionary in tables["shops"]:
		var names: Array = []
		for c: Dictionary in shop["categories"]:
			names.append(GameText.encode_sjis(str(c["name"])))
		_scene("shop categories", false, func(ui: Object) -> void: _list(ui, "shopCat", 0, 1, 6, names))
		for n in (shop["strings"] as Array).size():
			_scene("shop line", false, func(ui: Object) -> void: _lines(ui, "shopMsg", [GameText.encode_sjis(str(shop["strings"][n]))], 0, true), true)
		for cat: Dictionary in shop["categories"]:
			var entries: Array = []
			for row: Dictionary in cat.get("rows", []):
				for code: int in row["codes"]:
					entries.append(s0.shop_entry(code, SYS.new().item_price(code)))
					if not (code & 0xff):
						continue
					for qi in 5:
						_scene("shop offer", false, func(ui: Object) -> void:
							var offer: Array = s0.shop_offer(code, [1, 10, 100, 1000, 9999][qi], SYS.new().shop_total(code, qi))
							if qi == 3:
								offer.push_front(GameText.encode_sjis(str(shop["strings"][6])))
							offer.append(GameText.encode_sjis(str(shop["strings"][4])))
							_lines(ui, "shopMsg", offer, 0, true), true)
			if not entries.is_empty():
				_scene("shop list", true, func(ui: Object) -> void: _list(ui, "shopList", 0, 1, 8, entries))
	# sold items: the offer for every code the bag can hold
	for code: int in codes:
		_scene("sell offer", false, func(ui: Object) -> void: _lines(ui, "shopMsg", s0.shop_offer(code, 9999, SYS.new().shop_total(code, 4, true)), 0, true), true)

	print("%d screens" % _scenes.size())
	for sc: Array in _scenes:
		var ja := _play(sc[2], "ja")
		for lang: String in ["en", "fr"]:
			_compare(sc[0], sc[1], sc[3], ja, _play(sc[2], lang), lang)
	var parts := PackedStringArray()
	for k: String in _counts:
		parts.append("%s %d" % [k, _counts[k]])
	print("ui fit: %d findings (%s)" % [_findings, ", ".join(parts)])
	get_tree().quit(0 if _findings == 0 else 1)
