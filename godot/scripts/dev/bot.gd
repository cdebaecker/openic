extends Node
## Development: a bot that plays the port as a player does, through the input actions only (the
## bindings' actions sent with Input.parse_input_event: arrows, confirm, cancel), from the splash
## and the title's "Start with the opening" to the ending. Nothing is fired, warped, given or
## skipped: the opening and every cutscene play, every line is clicked through, doors are walked
## into, battles are fought with the command selector, lists and target cursor.
## Run: godot --headless --path godot -- --bot [--bot-route=@tools/route/opening.txt+@tools/route/story.txt]
##   [--bot-out=<dir>] [--bot-speed=<x>] [--bot-no-explore]
## What the bot may read is what a player sees or knows: the map and the actors on it, the open
## window and its cursor (scripts/dev/bot_view.gd, published by each input point), the party.
## What it knows of the story is a walkthrough: the route file (story_route.gd's steps) says which
## door, person or answer moves the story on; its development shortcuts (lv, gear, give, go, set)
## are not taken: levels come from fighting.
## On every map, unless --bot-no-explore, before the walkthrough's next step: it talks to every
## person once per story chapter (var 4), opens every chest and fights every wandering enemy once
## per visit (not when the party is weak: then it walks on).
## Prints "BOT ..." lines; at the end "BOT end ..." with the counts.

const BotView := preload("res://scripts/dev/bot_view.gd")
const StoryRoute := preload("res://scripts/dev/story_route.gd")
const GameState := preload("res://scripts/events/game_state.gd")
const UiCommands := preload("res://scripts/systems/ui_commands.gd")
const SYS := preload("res://scripts/systems/systems_model.gd")
const BM := preload("res://scripts/battle/battle_model.gd")
const FieldMap := preload("res://scripts/field/field_map.gd")
## The rail's stations (AK2 D-Town, BK2 West Ward, CK2 Jura Ward): each one's t1 is the ride, a menu
## of the three in this order with its own "Get off" (f_12e); the party arrives on the other's t1.
const RIDES := ["AK2", "BK2", "CK2"]
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const ARROWS := ["ui_up", "ui_right", "ui_down", "ui_left"]
## frames without progress before a field goal is given up
const GIVE_UP := 3000
## The maps whose people open a shop (builtin 35 service(n), n >= 2; sweep 10's list)
## The pharmacies (their counters run service(3), the 薬／護符の店; H21 runs all three): the
## shops that sell HP pills, as their signs say.
const PHARMACIES := ["B12", "C12", "E12", "F12", "H21", "I12"]
## The people who top up the party's pills when talked to (item(n, (k - w0)) in a talk
## script; J5X's 薬師カイ, 20 銀丹 and 3 qi medicines, then service(1); the only ones)
const SUPPLIERS := {"J5X": [3, 4]}
## 銀丹 held below which the party goes back to a supplier near: half of the 20 given (at 20 the
## first battle on the way out sent it back again, twelve times, s160)
const SUPPLY_SHORT := 10
const SHOPS := ["A02", "B11", "B12", "C10", "C11", "C12", "E10", "E11", "E12", "F10", "F11", "F12", "H21",
	"I10", "I11", "I12"]

var _main: Node
var _route: PackedStringArray = []
var _step := 0
var _answers: Array = []        # queued answers for the script menus (m steps)
var _intent := -1               # the command menu item the bot opened it for
var _menu_key := ""             # topic menus: the next item each time the same menu comes back
var _menu_pick := 0
var _ride_goal := ""   # the map a walk off the walkthrough heads for (the rail's menu answer)
var _spot_rot := {}   # "map/trigger" -> the next answer for a scripted spot's menu off the walkthrough
var _chest_tries := {}   # "map/actor/var4" -> tries at a chest that stays closed
var _from_walk := ""   # the walkthrough's map of an auto_ block (its save point may be elsewhere)
var _auto_dump := false   # a block to write at the next field turn
var _auto_var4 := 0       # the milestone of the last one
var _walls := {}   # "map/var4" -> {actor: true}: people walked into on the way elsewhere
var _no_walls := false
var _door_retry := 0   # a walkthrough door crossed again after it only ran a scene
var _reaching := {}   # the goal being walked to (for the menus met on the way)
var _held := -1                 # the arrow held (index in ARROWS)
var _out := "user://bot"
var _explore := true
var _from := ""
var _talked := {}               # "map/actor/var4"
var _fought := {}               # "map/actor/var4": fought once per story chapter, as the talks
var _backs := 0                 # walks back to the walkthrough's map for the current step
var _skipped := {}              # goals given up this visit
var _visit_map := ""
var _arrived_on := -1            # the trigger the party arrived on (a door's way back)
var _hist := []                 # [var4, map, step] at each walkthrough step played
var _cur_step := 0              # the walkthrough step being played
var _last_var4 := -1
var _lost := {}                 # step -> event battles lost there
var _last_what := ""            # the last _reach's outcome
var _grind := {}                # training before a lost step: {step, gain, base, trips}
var _errand := {}               # a walk to the shops: {home, maxd, visited, hops}
var _shop_first := false
var _gear_list := false
var _shopped_money := -1        # money when the bot last went shopping
var _battle_choice := {}
var _counts := {"talks": 0, "chests": 0, "battles": 0, "won": 0, "lost": 0, "fled": 0, "doors": 0,
	"gave_up": 0, "frames": 0}
var _done := false
var _title_mode := false
var _shop_plan: Array = []      # {cat, code, qi}: the buys left in the open shop
var _shop_planned := false
var _sell_slots := []   # bag slots to sell at this counter before buying (the 40 item slots full)
var _selling := false
var _equip_plan: Array = []     # {slot, row, code, char}: equipment bought, to put on
var _equip_slot := -1
var _saved := {}                # the bot's state at its last save: {step, map, talked}
var _save_done := false
var _heal := {}                 # the pill being used from the ITEM command
var _once := {}                 # a route stretch for one visit of a map: {start, map, left}
var _mheal := {}                # a heal cast from the MAGIC command: {caster, spell, idx, phase}
var _mheal_tries := 0
var _heal_pills := 0
var _heal_tries := 0
var _check_var4 := -1           # var 4 at the walkthrough's last check
var _walk_map := ""             # where the walkthrough's last step left the party
var _walk_var4 := -1
var _links := {}                # "map/trigger" -> the map it led to (doors walked through, and the way back: the
                                # trigger a door's arrival is on, to where the party came from)
var _path: Array = []           # [cell, direction] of the walk being followed
var _trace := OS.get_environment("BOT_TRACE") != ""
var _dumped := ""
var _dumped_flood := ""


func _ready() -> void:
	_main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.path = "user://settings_bot.cfg"   # the player's options are not touched
	Settings.quick_saves = false
	# the bot's saves (save points) are its own, not the player's
	UiCommands.SAVE_DIRS = ["user://bot/saves/disk0", "user://bot/saves/user"]
	UiCommands.QUICK_FILE = "user://bot/saves/quick/QUICK.DAT"
	for d: String in UiCommands.SAVE_DIRS:
		DirAccess.make_dir_recursive_absolute(d)
		DirAccess.remove_absolute(d.path_join("ISV0.DAT"))
	var speed := 12.0
	var spec := "@tools/route/opening.txt+@tools/route/story.txt"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bot-route="):
			spec = arg.trim_prefix("--bot-route=")
		elif arg.begins_with("--bot-out="):
			_out = arg.trim_prefix("--bot-out=")
		elif arg.begins_with("--bot-speed="):
			# at most 12: faster, a step can carry the party past a door's strip (B22's lift doors
			# fired under the party's back and left it stuck at the wall)
			speed = minf(arg.trim_prefix("--bot-speed=").to_float(), 12.0)
		elif arg == "--bot-no-explore":
			_explore = false
		elif arg.begins_with("--bot-from="):
			_from = arg.trim_prefix("--bot-from=")
		elif arg == "--bot-gear":
			_gear_list = true   # development: the weapons and who can hold them, on the first map, then quit
		elif arg == "--bot-shop":
			_shop_first = true   # development: a shopping trip on the first map, as after a battle lost
		elif arg == "--bot-doors":
			# development: every map's direct doors, one line a map, then quit
			var t0 := Time.get_ticks_msec()
			DirAccess.make_dir_recursive_absolute(_out)
			var fa := FileAccess.open(_out.path_join("doors.txt"), FileAccess.WRITE)
			var gr := _door_graph()
			for id: String in gr:
				fa.store_line("%s %s" % [id, " ".join((gr[id] as Array).map(func(d: Array) -> String:
					return "%d>%s/%d" % d))])
				var m = FieldMap.load_map(id)
				fa.store_line("  " + " ".join(m.triggers.map(func(t: Dictionary) -> String:
					return "(%d,%d,%d,%d,%s,%x)" % [t["x"], t["y"], t["w"], t["h"], _dest(t), t["flags"]])))
			fa.close()
			print("BOT doors: %d maps in %d ms" % [gr.size(), Time.get_ticks_msec() - t0])
			get_tree().quit()
			return
	_route = StoryRoute.parse(spec)
	_links_from_notes(spec)
	DirAccess.make_dir_recursive_absolute(_out)
	_speed = speed
	Settings.game_speed = speed
	Settings._apply_speed()
	if _from != "":
		# development: on from one of the bot's milestone dumps (the walkthrough from the step
		# after that dump)
		_step = _route.find("dump=" + _from.get_file()) + 1
		if _from.get_file().begins_with("auto_"):
			# auto_<step>_<walkthrough's map>.block: the save point may be off the walkthrough's map
			var parts := _from.get_file().get_basename().split("_")
			_step = parts[1].to_int()
			_from_walk = parts[2] if parts.size() > 2 else ""
		_visit_map = "-"
		_main.show_screen("field", {"block": _from})
	else:
		_main.show_screen("splash")
	await _run()
	_say("end map %s var4 %d steps %d/%d %s" % [_map_id(), _var4(), _step, _route.size(), JSON.stringify(_counts)])
	Audio.quit(0)


## The walkthrough's notes name where its doors lead ("t15  # F60 -> F00"): script doors whose
## destination the map files do not give are ways for the planner from the start, as if crossed
## (a run from a block saved on C10 had no way back to F00).
func _links_from_notes(spec: String) -> void:
	var re := RegEx.create_from_string("^t(\\d+)\\s+#\\s*([A-Z0-9]{3})\\s*->\\s*([A-Z0-9]{3})")
	for part in spec.split("+@"):
		var path := part.trim_prefix("@")
		if not path.is_absolute_path():
			path = ProjectSettings.globalize_path("res://").path_join("..").path_join(path).simplify_path()
		if not FileAccess.file_exists(path):
			continue
		for line in FileAccess.get_file_as_string(path).split("\n"):
			var m := re.search(line.strip_edges())
			if m != null:
				var key := "%s/%s" % [m.get_string(2), m.get_string(1)]
				if not _links.has(key):
					_links[key] = m.get_string(3)


func _say(t: String) -> void:
	print("BOT ", t)


# --- input -----------------------------------------------------------------------------------------

func _send(action: String, on: bool) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = on
	Input.parse_input_event(e)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
		_counts["frames"] += 1


func _press(action: String) -> void:
	_hold(-1)
	_send(action, true)
	await _frames(2)
	_send(action, false)
	await _frames(3)


var _speed := 1.0
var _slowed := false


func _slow(on: bool) -> void:
	if on == _slowed:
		return
	_slowed = on
	Settings.game_speed = 1.0 if on else _speed
	Settings._apply_speed()


func _trigger_near(f: Node, x: int, y: int, r: int) -> bool:
	for t: Dictionary in f.map.triggers:
		var tx: int = t["x"]
		var ty: int = t["y"]
		if x + 1 >= tx - r and x <= tx + int(t["w"]) + r and y >= ty - r and y <= ty + int(t["h"]) + r:
			return true
	return false


func _hold(d: int) -> void:
	if d >= 0:
		var f := _field()
		if f != null and f.map != null:
			var ld = f.field.act[0]
			_slow(_trigger_near(f, ld.x, ld.y, 4))
	if d == _held:
		return
	if _held >= 0:
		_send(ARROWS[_held], false)
	_held = d
	if d >= 0:
		_send(ARROWS[d], true)


# --- what is on screen ---------------------------------------------------------------------------------

func _screen() -> Node:
	var s: Node = _main._screen
	return s if s != null and is_instance_valid(s) else null


func _screen_name() -> String:
	var s := _screen()
	return s.get_script().resource_path.get_file().get_basename() if s != null else ""


func _field() -> Node:
	var s := _screen()
	return s if s != null and _screen_name() == "field" else null


func _map_id() -> String:
	var f := _field()
	return f.map.id if f != null and f.map != null else "-"


func _var4() -> int:
	var f := _field()
	return f.state.get_var16(4) if f != null and f.state.block.size() > 8 else -1


## The player has the field: nothing runs, nothing waits for an answer.
func _free(f: Node) -> bool:
	return f.map != null and not f._busy and not f._waiting and f._battle == null and not f.ended \
		and BotView.point.is_empty() and not f.events.busy


# --- the main loop -------------------------------------------------------------------------------------

## Every map's direct doors (a destination and flags bit 7 clear): map -> [[trigger, dest, arrival
## trigger], ...]. Read once from the map files, as the walk between maps needs them.
var _graph := {}
func _door_graph() -> Dictionary:
	if not _graph.is_empty():
		return _graph
	for id: String in FieldMap.map_ids():
		var m = FieldMap.load_map(id)
		var l := []
		if m != null:
			for k in m.triggers.size():
				var t: Dictionary = m.triggers[k]
				if _dest(t) != "" and not (int(t["flags"]) & 0x80):
					l.append([k, _dest(t), (int(t["flags"]) & 0xff) - 1])
				elif _dest(t) == id or _dest(t) == "---":
					l.append([k, id, -2])   # a script door within the map (B22 t2 / t3, B20's elevators)
		_graph[id] = l
	return _graph


func _run() -> void:
	var idle := 0
	while not _done:
		await _frames(1)
		var p: Dictionary = BotView.point
		if not p.is_empty():
			_hold(-1)
			await _answer(p)
			idle = 0
			continue
		match _screen_name():
			"splash":
				await _press("confirm")
			"title":
				if _visit_map != "":
					# a game over: back to the last save point, as a player would
					_counts["lost"] += 1
					if _saved.is_empty() or _counts["lost"] > 30:
						_say("FAIL game over on %s, step %d, %s" % [_visit_map, _step,
							"no save yet" if _saved.is_empty() else "too many"])
						return
					_say("game over on %s: continue from the save on %s (step %d)" % [_visit_map, _saved["map"], _saved["step"]])
					_visit_map = ""
				await _title()
			"options":
				await _press("cancel")
			"cutscene":
				pass   # the opening and the ending play to their end
			"field":
				var f := _field()
				if f.ended:
					_say("ending reached at step %d (map %s)" % [_step, _map_id()])
					await _watch_ending()
					return
				if _free(f):
					idle = 0
					await _field_turn(f)
				else:
					idle += 1
			"missing_data":
				_say("FAIL no game data")
				return
		if idle > 200000:
			_say("FAIL stuck: the field has been busy for 200000 frames")
			return


## After builtin 5(99) the ending plays; the bot lets it play to the title.
func _watch_ending() -> void:
	var n := 0
	while _screen_name() != "title" and n < 400000:
		await _frames(1)
		n += 1
		if not BotView.point.is_empty():
			await _press("confirm")
	_say("ending watched (%d frames), back on the %s" % [n, _screen_name()])


func _title() -> void:
	var t: Node = _screen()
	if t._items.is_empty():
		return
	var want := "mode_original" if t._items == t.MODE_ITEMS else "continue" if not _saved.is_empty() else "opening"
	var i := -1
	for k in t._items.size():
		if t._items[k][2] == want:
			i = k
	if i < 0:
		return
	var n := 0
	while t._selected != i and n < 20:
		await _press("ui_down")
		n += 1
	await _press("confirm")
	await _frames(10)


# --- answering the game --------------------------------------------------------------------------------

func _answer(p: Dictionary) -> void:
	match str(p["kind"]):
		"click":
			await _press("confirm")
		"choose":
			await _pick_rows(p, _choose_answer(p))
		"menu":
			await _menu(p)
		"list":
			await _list(p)
		"battle_cmd":
			await _battle_cmd(p)
		"target":
			await _target(p)
		_:
			await _press("cancel")


## Script menus (VM builtin 24, yes / no prompts): the walkthrough's queued answer, else the first
## item, and the next item each time the same menu comes back (topic menus: every topic is asked).
## The walkthrough's next menu answer is for this menu: one met on the walkthrough's own walk (or
## its scene), not on a shopping trip or a talk while exploring (A02's counter took the answer
## queued for AK2's ride; A3B's shop list the bartender's "See Airen").
func _walk_answer() -> bool:
	return not _answers.is_empty() and _errand.is_empty() and (_reaching.is_empty() \
		or str(_reaching.get("why", "")).begins_with("walkthrough"))


func _choose_answer(p: Dictionary) -> int:
	if _walk_answer():
		_menu_key = ""
		var a := clampi(int(_answers.pop_front()), 0, int(p["n"]) - 1)
		_say("menu (script, %d items): the walkthrough's answer %d" % [int(p["n"]), a])
		return a
	if _want_save:
		var texts: Array = p.get("texts", [])
		for i in texts.size():
			var t := str(texts[i]).to_upper()
			if t.contains("SAVE") or t.contains("ＳＡＶＥ") or t.contains("セーブ"):
				_say("menu (script, %d items): %s, to save" % [int(p["n"]), str(texts[i])])
				return i
	if _want_save:
		var texts0: Array = p.get("texts", [])
		for i in texts0.size():
			var t0 := str(texts0[i]).to_upper()
			if t0.contains("SAVE") or t0.contains("ＳＡＶＥ") or t0.contains("セーブ"):
				_say("menu (script, %d items): %s, to save" % [int(p["n"]), str(texts0[i])])
				return i
	var f := _field()
	if not _reaching.is_empty() and str(_reaching.get("kind", "")) == "trigger" and f != null and f.map != null \
			and not str(_reaching.get("why", "")).begins_with("walkthrough"):
		var ti := int(_reaching["i"])
		if RIDES.has(f.map.id) and ti == 1 and int(p["n"]) == RIDES.size() and _ride_goal != "":
			# the rail: the station nearest the walk's goal
			var best := -1
			var best_d := 1 << 20
			for si in RIDES.size():
				var stn: String = RIDES[si]
				if stn == f.map.id:
					continue
				var dd := 0
				if stn != _ride_goal:
					var hh := _hops(stn, [_ride_goal], 1)
					dd = 1 << 19 if hh.is_empty() else int(hh[2])
				if dd < best_d:
					best_d = dd
					best = si
			if best >= 0:
				_say("menu (rail on %s): to %s, for %s" % [f.map.id, RIDES[best], _ride_goal])
				return best
		if ti < f.map.triggers.size() and _dest(f.map.triggers[ti]) == "" and not SHOPS.has(f.map.id):
			# a scripted spot's menu off the walkthrough (not a shop's counter: its SIVA terminal) (AK2's ride: "Get off" first): the next
			# answer each time the spot is tried again
			var sk := "%s/%d" % [f.map.id, ti]
			# (from the second answer: the first is mostly "Cancel", H51's lift t10 "Cancel / Up /
			# Down" was left after one try, s131)
			var rot := int(_spot_rot.get(sk, 1))
			_spot_rot[sk] = rot + 1
			_say("menu (script, %d items) on spot %s: answer %d" % [int(p["n"]), sk, rot % int(p["n"])])
			return rot % int(p["n"])
	var key: String = p.get("key", "")
	_menu_pick = (_menu_pick + 1) % int(p["n"]) if key == _menu_key else 0
	_menu_key = key
	return _menu_pick


## Up / down until the cursor (p.sel, live) is on item `want`, then confirm.
func _pick_rows(p: Dictionary, want: int) -> void:
	var n := 0
	var serial: int = p["serial"]
	while BotView.point.get("serial", -1) == serial and int(p["sel"]) != want and n < 60:
		await _press("ui_down" if int(p["sel"]) < want or int(p["sel"]) < 0 else "ui_up")
		n += 1
	if BotView.point.get("serial", -1) == serial:
		await _press("confirm")


## A list of several columns: rows down or up, then the column, to the cell of that index.
func _pick_cell(p: Dictionary, want: int) -> void:
	var serial: int = p["serial"]
	var cols := maxi(1, int(p.get("cols", 1)))
	var n := 0
	while BotView.point.get("serial", -1) == serial and n < 80:
		var sel := int(p["sel"])
		if sel < 0:
			await _press("ui_down")
			n += 1
			continue
		var at := int(p.get("top", 0)) * cols + sel
		if at == want:
			break
		if at / cols != want / cols:
			await _press("ui_down" if at / cols < want / cols else "ui_up")
		else:
			await _press("ui_right" if at % cols < want % cols else "ui_left")
		n += 1
	if BotView.point.get("serial", -1) == serial:
		await _press("confirm")


var _spell_rows: Array = []
func _spell_data(sp: int) -> Dictionary:
	if _spell_rows.is_empty():
		_spell_rows = GameData.json("data/systems.json").get("spells", [])
	return _spell_rows[sp] if sp < _spell_rows.size() else {}


func _mp(f: Node, c: int) -> int:
	return f.state.le16(GameState.OFF_CHARS + 40 * c + 10)


## The field heals a member of the party can cast (栄気 +50 ... 完栄気 full), cheapest of those
## that make up most of what is missing: {caster slot, spell, cost, name}, or none.
const HEAL_SPELLS := [[10, 50], [11, 100], [12, 300], [13, 9999]]
## In battle: the member (record 0-2) furthest below half its HP, and the healing spell of record
## `idx` for it (the cheapest that makes up 80 % of the gap, else the strongest it has the qi for).
func _battle_heal(f: Node, b: Dictionary, idx: int) -> Dictionary:
	var BMm = f._battle.BM
	var ids: Array = SYS.party(f.state)
	var c: int = ids[idx] if idx < ids.size() else -1
	if c < 0 or c > 7:
		return {}
	var worst := -1
	var worst_r := 0.5
	var gap := 0
	for m: int in ids.size():
		var cm: int = ids[m]
		if cm < 0 or cm > 7:
			continue
		var hpm: int = BMm.br_get16(b, m, BMm.R.HP)
		var mx: int = maxi(1, f.state.le16(GameState.OFF_CHARS + 40 * cm + 12))
		if hpm > 0 and float(hpm) / mx < worst_r:
			worst = m
			worst_r = float(hpm) / mx
			gap = mx - hpm
	if worst < 0:
		return {}
	var sl: Variant = SYS.spell_list(f.state, c)
	if sl == null:
		return {}
	var known := []
	for col: Array in [sl["left"], sl["right"]]:
		for sp: Dictionary in col:
			known.append(int(sp["spell"]))
	var mp := _mp(f, c)
	var best := []
	for hs in HEAL_SPELLS:
		var sp: int = hs[0]
		var cost: int = 0 if c == 6 else int(_spell_data(sp).get("cost", 0))
		if not known.has(sp) or cost > mp:
			continue
		best = hs
		if int(hs[1]) >= gap * 0.8:
			break
	if best.is_empty():
		return {}
	return {"cmd": 4, "spell": int(best[0]), "item": 0, "target": worst}


func _magic_heal_plan(f: Node, below: float) -> Dictionary:
	var party: Array = f.state.party_ids()
	var missing := 0
	for c in party:
		if _short(f, int(c), below):
			var o := GameState.OFF_CHARS + 40 * int(c)
			missing = maxi(missing, f.state.le16(o + 12) - f.state.le16(o + 14))
	if missing <= 0 or f.commands == null:
		return {}
	var best := {}
	for slot in party.size():
		var c: int = int(party[slot])
		if c < 0 or _member_hp(f, c) <= 0.0:
			continue
		var ids: Array = f.commands.screens.spell_entries(slot)[1]
		for hs in HEAL_SPELLS:
			var sp: int = hs[0]
			if not ids.has(sp):
				continue
			var cost: int = 0 if c == 6 else int(_spell_data(sp).get("cost", 0))
			if c != 6 and _mp(f, c) < cost:
				continue
			# (the first spell that makes up 80 % of the worst gap, else the strongest one known)
			var good: bool = int(hs[1]) >= missing * 0.8
			if best.is_empty() or (good and not bool(best["good"])) or (good == bool(best["good"]) and \
					(cost < int(best["cost"]) if good else int(hs[1]) > int(best["heals"]))):
				best = {"caster": slot, "spell": sp, "cost": cost, "heals": int(hs[1]), "good": good,
					"name": str(_spell_data(sp).get("name", sp))}
	return best


func _menu(p: Dictionary) -> void:
	var win: String = p.get("win", "")
	# (nor the MAGIC command's own: a heal cast on J30 took the statue's answer, s171)
	if _walk_answer() and _mheal.is_empty() \
			and win not in ["command", "charsel", "equipHead", "shopQty", "confirm", "load", "slots", "spellMode"]:
		var a := int(_answers.pop_front())
		_say("menu %s: the walkthrough's answer %d" % [win, a])
		await _pick_rows(p, a)
		return
	if win == "command" and _intent >= 0:
		var want := _intent
		_intent = -1
		await _pick_rows(p, want)
		return
	if win == "charsel" and not _mheal.is_empty():
		# MAGIC: the caster first, then each member short while the qi lasts
		var fm := _field()
		if _mheal["phase"] == "caster":
			_mheal["phase"] = "list"
			await _pick_rows(p, int(_mheal["caster"]))
			return
		if _mheal["phase"] == "target":
			var party_m: Array = fm.state.party_ids()
			var caster_c: int = int(party_m[int(_mheal["caster"])])
			var who_m := -1
			if caster_c == 6 or _mp(fm, caster_c) >= int(_mheal["cost"]):
				for slot in party_m.size():
					if _short(fm, int(party_m[slot]), float(_mheal.get("below", 0.8))):
						who_m = slot
						break
			if who_m >= 0:
				_say("heal: %s on %s" % [_mheal["name"], _char_name(int(party_m[who_m]))])
				await _pick_rows(p, who_m)
				return
			_mheal["phase"] = "done"
		await _press("cancel")
		return
	if win == "spellMode" and not _mheal.is_empty():
		_mheal["phase"] = "target"
		await _pick_rows(p, 0)   # ［術効果］ 個別: one member at a time
		return
	if win == "charsel" and not _heal.is_empty():
		# ITEM > use: the next member below 80 % HP (90 % before a step lost) while the pills last
		var f := _field()
		var party: Array = f.state.party_ids()
		var who := -1
		if f.state.item_count(int(_heal["code"])) > 0:
			for slot in party.size():
				if _short(f, int(party[slot]), float(_heal.get("below", 0.8))):
					who = slot
					break
		if who < 0:
			_heal = {}
			await _press("cancel")
		else:
			await _pick_rows(p, who)
		return
	if win == "charsel":
		# EQUIP: the member of the next planned change, else done
		if _equip_plan.is_empty():
			await _press("cancel")
		else:
			_equip_slot = int(_equip_plan[0]["slot"])
			await _pick_rows(p, _equip_slot)
		return
	if win == "equipHead":
		if _equip_plan.is_empty() or _equip_plan[0]["slot"] != _equip_slot:
			await _press("cancel")
		else:
			await _pick_rows(p, int(_equip_plan[0]["row"]))
		return
	if win == "load":
		# a save point (save) or the title's Continue (load): disk 1's slot 0, once
		if _save_done and not (p.get("save", false) and _want_save):
			await _press("cancel")
		else:
			await _pick_rows(p, 1)
		return
	if win == "slots":
		_save_done = true
		if p.get("save", false):
			_saved = {"step": _step, "map": _map_id(), "talked": _talked.duplicate(), "var4": _var4(),
				"walk_map": _walk_map, "progress": _progress(_field()) if _field() != null else 0}
			_say("saved on %s at step %d" % [_map_id(), _step])
			_want_save = false
			# on the field, a block to start later runs from: at each save (training's levels and
			# money kept: a run stopped after hours of it went back to the milestone's first save)
			_auto_dump = true
		else:
			_step = int(_saved["step"])
			_talked = _saved["talked"].duplicate()
			_answers = []
		await _pick_rows(p, 0)
		return
	if win == "shopQty" and _selling:
		await _pick_rows(p, mini(4, int(p.get("n", p.get("count", 5))) - 1))   # all of them
		return
	if win == "confirm" and _selling:
		_say("shop: sell %s" % str(_sell_slots.pop_front()))
		await _pick_rows(p, 0)
		return
	if win == "shopQty" and not _shop_plan.is_empty():
		await _pick_rows(p, int(_shop_plan[0]["qi"]))
		return
	if win == "confirm" and not _shop_plan.is_empty():
		var it: Dictionary = _shop_plan.pop_front()
		_say("shop: buy %s x%d (%d HD of %d)" % [_item_name(int(it["code"])), SYS.QUANTITIES[int(it["qi"])],
			SYS.item_price(int(it["code"])) * SYS.QUANTITIES[int(it["qi"])], _field().state.money()])
		await _pick_rows(p, 0)
		return
	_say("menu %s (%d items) not handled: cancelled" % [win, int(p["count"])])
	await _press("cancel")


func _list(p: Dictionary) -> void:
	var want := -1
	var win: String = p.get("win", "")
	if _walk_answer() and not p.has("list") and _shop_plan.is_empty() and _heal.is_empty() \
			and win not in ["equipList", "itemCmd", "itemList", "shopList"]:
		# the walkthrough's answer (the terminal's lists, ...)
		want = int(_answers.pop_front())
		_say("list %s: the walkthrough's answer %d" % [win, want])
	elif p.get("list", "") == "fieldSpell":
		if _mheal.is_empty() or _mheal["phase"] != "list":
			await _press("cancel")
			return
		_mheal["phase"] = "mode"
		await _pick_cell(p, (p["ids"] as Array).find(int(_mheal["spell"])))
		return
	elif win == "shopCat" and p.has("shop"):
		if not _shop_planned:
			_shop_planned = true
			_plan_shopping(p["shop"])
		want = int(_shop_plan[0]["cat"]) if not _shop_plan.is_empty() else -1
		if not _sell_slots.is_empty():
			var cats: Array = p["shop"]["categories"]
			for k in cats.size():
				if cats[k].get("sell", false):
					want = k
					_selling = true
					break
			if not _selling:
				_sell_slots = []
		if want < 0:
			await _press("cancel")
			return
	elif win == "shopList" and p.has("sell"):
		var slots: Array = p["sell"]
		want = -1 if _sell_slots.is_empty() else slots.find(int(_sell_slots[0]))
		if want < 0:
			_sell_slots = []
			_selling = false
			await _press("cancel")
			return
	elif win == "shopList" and p.has("codes"):
		if _shop_plan.is_empty() or (p["codes"] as Array).find(int(_shop_plan[0]["code"])) < 0:
			await _press("cancel")   # this category's buys are done
			return
		want = (p["codes"] as Array).find(int(_shop_plan[0]["code"]))
	elif win == "itemCmd":
		if _heal.is_empty():
			await _press("cancel")
			return
		want = 0   # use
	elif win == "itemList" and p.has("codes"):
		want = (p["codes"] as Array).find(int(_heal.get("code", -1)))
		if want < 0:
			_heal = {}
			await _press("cancel")
			return
		_say("heal: %s" % _item_name(int(_heal["code"])))
	elif win == "equipList" and p.has("cands"):
		var it: Dictionary = _equip_plan.pop_front()
		var cands: Array = p["cands"]
		for k in cands.size():
			if int(cands[k]["code"]) == int(it["code"]):
				want = k
		if want >= 0:
			_say("equip: %s on %s" % [_item_name(int(it["code"])), _char_name(int(it["char"]))])
	elif p.get("list", "") == "spell":
		want = (p["ids"] as Array).find(int(_battle_choice.get("spell", 0)))
	elif p.get("list", "") == "item":
		want = (p["codes"] as Array).find(int(_battle_choice.get("item", 0)))
	if want < 0:
		_say("list %s (%d items) not handled: cancelled" % [p.get("list", p.get("win", "")), int(p["total"])])
		await _press("cancel")
		return
	var cols: int = p["cols"]
	var serial: int = p["serial"]
	var n := 0
	while BotView.point.get("serial", -1) == serial and n < 200:
		var cur: int = int(p["top"]) * cols + int(p["sel"]) if int(p["sel"]) >= 0 else -1
		if cur == want:
			await _press("confirm")
			return
		if cur < 0 or want / cols > cur / cols:
			await _press("ui_down")
		elif want / cols < cur / cols:
			await _press("ui_up")
		elif want % cols > cur % cols:
			await _press("ui_right")
		else:
			await _press("ui_left")
		n += 1


# --- battles -------------------------------------------------------------------------------------------

## The decision is the one the unattended route makes (battle_screen._auto_command: the first enemy
## the attack can reach, a pill below 40 % HP, the costliest offensive spell when the attack is
## refused); the bot then gives it through the selector, the list and the target cursor.
func _battle_cmd(p: Dictionary) -> void:
	var f := _field()
	if f == null or f._battle == null or not p.has("battle"):
		await _press("confirm")
		return
	_battle_choice = f._battle._auto_command(p["battle"], int(p["idx"]), int(p["attempt"]))
	var b: Dictionary = p["battle"]
	if int(_battle_choice["cmd"]) == 2 and int(p["attempt"]) >= 2 and not int(b.get("event", 0)) \
			and (p["codes"] as Array).has(3) and (_fleeing or not _party_can_fight(f, b)):
		# the attack refused (no ammunition) and no spell, and nobody else can fight: away from an
		# ordinary battle, as a player would (guarding only lets a poison wear the party down, C50's
		# Solid); while another member still can, this one guards
		_battle_choice = {"cmd": 3, "spell": 0, "item": 0, "target": 0}
		if not _fleeing:
			_fleeing = true
			_counts["fled"] += 1
			var held := []
			for c: int in SYS.party(f.state):
				var g := _gun(f.state.block[SYS.char_off(c) + SYS.C_WEAPON]) if c >= 0 and c < 8 else []
				held.append("%d:%s" % [c, "-" if g.is_empty() else "%d/%d" % [
					f.state.item_count(int(g[0])) + f.state.item_count(int(g[0]) | 0x100), int(g[1])]])
			_say("battle: nobody can attack (rounds held/a shot %s), the party flees" % " ".join(held))
	var BMm = f._battle.BM
	if int(p["attempt"]) == 0 and int(_battle_choice["cmd"]) != 5:
		# a partner below 40 % of its HP (not down) while this member is not: a pill for the
		# partner, as a player passes one (the game's auto command heals only the member whose
		# turn it is: event battle 8 on I5X lost with 48 銀丹 held, one member down, s149)
		var ids: Array = SYS.party(f.state)
		var worst := -1
		var worst_r := 0.4
		for m: int in ids.size():
			var c: int = ids[m]
			if m == int(p["idx"]) or c < 0 or c > 7:
				continue
			var hpm: int = BMm.br_get16(b, m, BMm.R.HP)
			var mx: int = maxi(1, f.state.le16(GameState.OFF_CHARS + 40 * c + 12))
			if hpm > 0 and float(hpm) / mx < worst_r:
				worst = m
				worst_r = float(hpm) / mx
		if worst >= 0:
			for code in [4, 3, 2, 1]:
				if f.state.item_count(code) > 0:
					_battle_choice = {"cmd": 5, "spell": 0, "item": code, "target": worst}
					break
	if int(p["attempt"]) == 0 and (p["codes"] as Array).has(4):
		# a member below half its HP and this one knows a healing spell it has the qi for: cast it
		# before a pill goes (pills are 20 at most after 960, Kai's; battle 9 on J6Y lost with the
		# party's qi unused, s177)
		var hs := _battle_heal(f, b, int(p["idx"]))
		if not hs.is_empty():
			_battle_choice = hs
	if int(_battle_choice["cmd"]) == 5 and int(_battle_choice["item"]) in [3, 4] and not int(b.get("event", 0)) \
			and f.state.item_count(2) > 0:
		_battle_choice["item"] = 2   # (金丹 and 神丹 kept for the event battles)
	if int(_battle_choice["cmd"]) == 1:
		# the weakest foe the attack can reach: all on one (foes that heal each other: J20 at 910,
		# the party's blows split over two, each back to full between, s156)
		var fl: Array = []
		BMm._count_row(b, 3, 5, 7, fl)
		var weakest := -1
		var wh := 1 << 30
		for e in fl:
			var eh: int = BMm.br_get16(b, int(e), BMm.R.HP)
			if eh > 0 and eh < wh:
				wh = eh
				weakest = int(e)
		if weakest >= 0:
			_battle_choice["target"] = weakest
	# an ordinary battle the party makes no headway in: away, as a player would (J20 at 910: a
	# foe that heals 100 a turn held the party 6700 turns at 300-500 HP, s155)
	var foe_sum := 0
	for e: int in BMm._list_alive(b, 3, 5):
		foe_sum += BMm.br_get16(b, e, BMm.R.HP)
	if foe_sum < _foe_best:
		_foe_best = foe_sum
		_foe_still = 0
	else:
		_foe_still += 1
	if _foe_still > 60 and not int(b.get("event", 0)) and (p["codes"] as Array).has(3):
		if _foe_still == 61:
			_say("battle: no headway in 60 turns (foes at %d HP), the party flees" % foe_sum)
			_counts["fled"] += 1
		_battle_choice = {"cmd": 3, "spell": 0, "item": 0, "target": 0}
	var hp_now: int = BMm.br_get16(b, int(p["idx"]), BMm.R.HP)
	if _turn_hp.has(int(p["idx"])) and int(_turn_hp[int(p["idx"])]) - hp_now > _hit_max:
		_hit_max = int(_turn_hp[int(p["idx"])]) - hp_now   # the most HP a member lost between two turns
	_turn_hp[int(p["idx"])] = hp_now
	if _trace:
		var foes := []
		for e: int in BMm._list_alive(b, 3, 5):
			foes.append("%d:%d" % [e, BMm.br_get16(b, e, BMm.R.HP)])
		var mates := []
		for m: int in 3:
			mates.append(BMm.br_get16(b, m, BMm.R.HP))
		_say("  battle turn: member %d HP %d (party %s), foes %s, pills %s, choice %s" % [int(p["idx"]),
			BMm.br_get16(b, int(p["idx"]), BMm.R.HP), str(mates), " ".join(foes),
			str([1, 2, 3, 4].map(func(c: int) -> int: return f.state.item_count(c))), str(_battle_choice)])
	var want: int = (p["codes"] as Array).find(int(_battle_choice["cmd"]))
	if want < 0:
		want = (p["codes"] as Array).find(2)   # defend
	await _pick_rows(p, maxi(want, 0))


func _target(p: Dictionary) -> void:
	var t: int = int(_battle_choice.get("target", 0))
	var cands: Array = p["cands"]
	var serial: int = p["serial"]
	var all := (t & 0x80) != 0
	var k := cands.find(t & 0x7f)
	if k < 0:
		k = 0
	var n := 0
	while BotView.point.get("serial", -1) == serial and n < 40:
		if bool(p["all"]) != all:
			await _press("ui_up" if all else "ui_down")
			if bool(p["all"]) != all:
				break   # not allowed: the cursor keeps its mode
		elif not all and int(p["k"]) != k:
			await _press("ui_right")
		else:
			break
		n += 1
	if BotView.point.get("serial", -1) == serial:
		await _press("confirm")


# --- the field -------------------------------------------------------------------------------------------

## One decision with the field free: the walkthrough's checks and answers, then this map's people,
## chests and enemies, then the walkthrough's next walk.
func _write_block(f: Node, path: String) -> void:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa != null:
		var pb: PackedByteArray = f.party_actor_bytes()   # also writes the map id and view
		var block: PackedByteArray = f.state.block.duplicate()
		for k in pb.size():
			block[GameState.OFF_PARTY_POS + k] = pb[k]
		fa.store_buffer(block)


func _field_turn(f: Node) -> void:
	if _auto_dump and _out != "":
		# the first save of a new milestone: a dump block (--bot-from=<out>/auto_<step>.block goes
		# on from this step), the bot's own way past the route's dump= steps
		_auto_dump = false
		_auto_var4 = _var4()
		var ap := _out.path_join("auto_%d_%s.block" % [_step, _walk_map])
		_write_block(f, ap)
		_say("dumped %s (var4 %d)" % [ap, _var4()])
	_shop_planned = false
	_sell_slots = []
	_selling = false
	_shop_plan = []
	_save_done = false
	_menu_key = ""   # a menu met again in a later script starts from its first item again (yes)
	if not _equip_plan.is_empty():
		_intent = 2   # EQUIP
		await _press("btn_return")
		await _settle(f)
		_equip_plan = []
		return
	if await _heal_now(f):
		return
	if f.map.id != _visit_map:
		_heal_tries = 0   # (three heals that did nothing stopped them for good: s108's training, a member at 0 HP)
		if not _grind.is_empty():
			# training: the map's enemies are back (they come back on each entry)
			for k in _fought.keys():
				if str(k).begins_with(f.map.id + "/"):
					_fought.erase(k)
		if _visit_map != "" and f.field.last_trigger >= 0:
			var rk := "%s/%d" % [f.map.id, f.field.last_trigger]
			if not _links.has(rk):
				_links[rk] = _visit_map
			# the door arrived on leads back, now (E30's t1: E3B in the map data, a script's warp to E3X
			# from 660; the bot shopping after a battle lost there found no way back, s106)
			_links_now[rk] = [_visit_map, _var4()]
		if not _errand.is_empty() and SHOPS.has(f.map.id):
			# shopping: its people are talked to again (the shopkeeper opens the shop)
			for k in _talked.keys():
				if str(k).begins_with(f.map.id + "/"):
					_talked.erase(k)
		if _visit_map == "-" and _from != "":
			# the block the run started from is the game's save until the bot saves: a loss goes
			# back to it, and to its step (s141 lost on I52 after I5B's terminal and went on from
			# step 190, the save on I10 being from before the door lock was released)
			_block_at = [_step, f.map.id, _var4()]
		_visit_map = f.map.id
		_arrived_on = f.field.last_trigger
		if _arrived_on < 0 and _last_door.size() == 2:
			# arrived beside the trigger, not on it (B54 -> B20): the door's arrival trigger
			for e in _door_graph().get(_last_door[0], []):
				if int(e[0]) == int(_last_door[1]) and e[1] == f.map.id and int(e[2]) >= 0:
					_arrived_on = int(e[2])
		_inner_used = {}
		_probed = ""
		_skipped = {}
		_say("on %s (t%d) var4 %d party %s lv %s HP %s money %d" % [f.map.id, _arrived_on, _var4(),
			str(f.state.party_ids()), str(_levels(f)), str(_hp(f)), f.state.money()])
		if not _once.is_empty() and str(_once["map"]) != "":
			if f.map.id != str(_once["map"]):
				_once["left"] = true
			elif _once.has("left"):
				_once.erase("left")
				if _step > int(_once["start"]):
					_say("back on %s inside a one-visit stretch: again from step %d" % [f.map.id, int(_once["start"])])
					_step = int(_once["start"])
					_answers = []
	# the story went back: an event battle lost, the game restored its checkpoint (memory). Back to
	# the walkthrough's step at that point; the step that lost is played again after training
	var v4 := _var4()
	if (_last_var4 >= 0 and v4 < _last_var4) or _restored:
		_restored = false
		var at := -1
		if not _saved.is_empty() and str(_saved["map"]) == f.map.id and int(_saved.get("var4", v4)) == v4:
			at = int(_saved["step"])   # the bot's own save (a shop's terminal) was restored
		elif _saved.is_empty() and not _block_at.is_empty() and str(_block_at[1]) == f.map.id \
				and int(_block_at[2]) == v4:
			at = int(_block_at[0])   # the block the run started from
		for pass_m in (0 if at >= 0 else 2):
			for h in range(_hist.size() - 1, -1, -1):
				if int(_hist[h][0]) == v4 and (pass_m == 1 or str(_hist[h][1]) == f.map.id):
					at = int(_hist[h][2])
					break
			if at >= 0:
				break
		if at < 0:
			_say("FAIL the story went back to %d on %s: no walkthrough step there" % [v4, f.map.id])
			_done = true
			return
		if str(_reaching.get("why", "")) == "fight" and str(_reaching.get("key", "")) != "":
			# an enemy on the map that beat the party: not before three levels more (the game back
			# at the save each time, I52's actor 3 three times at 830, s148)
			_fight_lost[str(_reaching["key"])] = _levels(f).min()
			_say("lost to %s: again from level %d" % [_reaching["key"], _levels(f).min() + 3])
		_lost[_cur_step] = int(_lost.get(_cur_step, 0)) + 1
		_counts["lost"] += 1
		_crossed = ["", -1]   # (the losing door is not crossed: E50's t1, lost, taken for done on E10, s122)
		_explored = {}   # (what was learnt through them since the save is gone)
		_say("lost at step %d (%s), the game back at var4 %d on %s: walkthrough from step %d, training %d levels first" % [
			_cur_step, _route[_cur_step], v4, f.map.id, at, 3 * int(_lost[_cur_step])])
		if int(_lost[_cur_step]) > 10:
			_say("FAIL lost step %d %d times" % [_cur_step, _lost[_cur_step]])
			_done = true
			return
		# the training is done where the party came onto the losing step's map (its way out reachable),
		# not at the step itself (an elevator or a hall may have cut it off by then)
		# (the step after the last one played on another map: a menu answer or a check before the
		# map's first walk is part of it)
		var gs := at
		var lm := ""
		for h in range(_hist.size() - 1, -1, -1):
			if int(_hist[h][2]) > _cur_step:
				continue
			if lm == "":
				lm = str(_hist[h][1])
			elif str(_hist[h][1]) != lm or int(_hist[h][2]) < at:
				gs = maxi(at, int(_hist[h][2]) + 1)
				break
		_grind = {"step": gs, "gain": 3 * int(_lost[_cur_step]), "trips": 0}
		_step = at
		_probe(f)
		var near := _hops(f.map.id, SHOPS)
		if not near.is_empty():
			_errand = _new_errand(f, int(near[2]) + 8)
		# the walkthrough goes on on the map its step was played on (the save restored may be a
		# shop's, C10, off the walkthrough's way)
		_walk_map = f.map.id
		for h in range(_hist.size() - 1, -1, -1):
			if int(_hist[h][2]) == at:
				_walk_map = str(_hist[h][1])
				break
		if not _saved.is_empty() and int(_saved["step"]) == at and str(_saved["map"]) == f.map.id:
			_walk_map = str(_saved.get("walk_map", _walk_map))
		_walk_var4 = v4
		_check_var4 = v4
		_answers = []
		_fought = {}
	_last_var4 = v4
	# (short of what is given near here: the supplies first, not the next fight or guarded chest;
	# J30 at 960, actors 8-11 and chest 5 one after the other, the pills gone, s158-s159)
	if _explore and not (_errand.is_empty() and _short_near_supplier(f, false)):
		var g := _next_goal(f)
		if not g.is_empty():
			await _reach(f, g)
			return
	# the story moved on by itself (a person talked to while exploring ran the walkthrough's next
	# scene): on to the walkthrough's check of that point
	if _var4() != _check_var4:
		var checks := 0
		for j in range(_step, _route.size()):
			if _route[j].begins_with("var4="):
				if _route[j].substr(5).to_int() == _var4():
					if j > _step:
						_say("the story is at %d already: walkthrough steps %d-%d skipped (%s)" % [_var4(), _step, j - 1,
							" ".join(_route.slice(_step, j))])
					_step = j
					break
				checks += 1
				if checks >= 3:
					break
	# the steps that need no walking
	while _step < _route.size():
		var st := _route[_step]
		if not _grind.is_empty() and _step >= int(_grind["step"]):
			break   # the training first (a menu's answer is for after it)
		if st.begins_with("m") and st.length() > 1 and st[1].is_valid_int():
			for a in st.substr(1).split("."):
				_answers.append(a.to_int())
		elif st.begins_with("map="):
			if f.map.id != st.substr(4):
				_say("FAIL step %d expects map %s, on %s" % [_step, st.substr(4), f.map.id])
				_done = true
				return
		elif st.begins_with("var") and st.contains("="):
			var kv := st.substr(3).split("=")
			if f.state.get_var16(kv[0].to_int()) != kv[1].to_int():
				_say("FAIL step %d expects %s, have %d" % [_step, st, f.state.get_var16(kv[0].to_int())])
				_done = true
				return
			if kv[0] == "4":
				_check_var4 = kv[1].to_int()
		elif st.begins_with("dump="):
			var path := st.substr(5)
			if path.is_relative_path():
				path = _out.path_join(path)
			_write_block(f, path)
		elif st == "once{":
			# a stretch for one visit of the map (J30's statues: its ALWAYS turns them back and
			# walls t3 off again on each entry): left before its end, it is walked again from here
			_once = {"start": _step + 1, "map": ""}   # the map of its first step, when it is walked
		elif st == "}once":
			_once = {}
		elif _cheat(st):
			_say("step %d %s: a development shortcut, not taken" % [_step, st])
		else:
			break
		_step += 1
	if _step >= _route.size():
		_say("walkthrough done on %s" % f.map.id)
		_done = true
		return
	# off the walkthrough's map (a door crossed on the way, a scene that moved the party) with the
	# story where it was: back through a door known to lead there
	if _var4() != _walk_var4 or _walk_map == "":
		_walk_map = f.map.id if _from_walk == "" else _from_walk
		_from_walk = ""
		_walk_var4 = _var4()
	elif f.map.id != _walk_map and _crossed[0] == _walk_map and _step < _route.size() \
			and _route[_step] == "t%d" % int(_crossed[1]):
		# the walkthrough's door crossed on the way to something else (FK3's t1 on the way to actor 6:
		# its callMain(530) took the party to F50 with the story where it was, s103): that step is done
		_say("walkthrough %s on %s crossed on the way: on %s" % [_route[_step], _walk_map, f.map.id])
		_hist.append([_var4(), _walk_map, _step])
		_step += 1
		_walk_map = f.map.id
		_crossed = ["", -1]
	# shopping: a shop next to the walkthrough's map with money earned since the last visit, or the
	# nearest shops after an event battle lost
	if _gear_list:
		var tb: Dictionary = SYS.tables()
		for c: int in f.state.party_ids():
			_say("gear: %d holds %x, mask %x" % [c, f.state.block[SYS.char_off(c) + SYS.C_WEAPON],
				f.state.block[SYS.char_off(c) + SYS.C_MASK]])
		for w in tb["weapons"].size():
			var d: int = tb["weapons"][w]["data_offset"]
			if not d:
				continue
			var who := []
			for c: int in f.state.party_ids():
				if f.state.block[SYS.char_off(c) + SYS.C_MASK] & (1 << (SYS._raw(d + 4) & 31)):
					who.append(c)
			_say("gear: w %x atk %d ammo %d burst %d single %d price %d held by %s" % [w, _power(0, w),
				SYS._raw(d + 5) & 15, SYS._raw(d + 6), SYS._raw(d + 7), SYS.item_price(0x200 | w), str(who)])
		get_tree().quit()
		return
	if _shop_first:
		_shop_first = false
		_probe(f)
		var near0 := _hops(f.map.id, SHOPS)
		if not near0.is_empty():
			_errand = _new_errand(f, int(near0[2]) + 8)
	# rounds low (or hurt with no pills): to the shops within 8 doors, once a part of a map; a party
	# that cannot fight any more (no shot left, or hurt with no pills) goes however far they are
	var unfit := _pills_out(f) or _no_shot(f)
	if not _errand.is_empty() and _pills_out(f) and not _errand.has("pills") and not _no_shot(f):
		# a trip set out with pills, and they ran out on the way (F60 at 530: a shopping trip
		# across it back to C10, one of the party at 0 HP, lost): the nearest pharmacy instead
		_say("hurt, no pills on a trip: the nearest pharmacy instead")
		_errand = {}
		_unfit_checked = ""
	var pills_low: bool = _pills_low(f) and f.state.money() != _pills_trip_money   # (once, if nothing was bought)
	# (once topped up, the step first: the random battles on the two maps back to J30 took more
	# than half of the 20 given, and the party turned back again without trying it, s163)
	# (nor inside a stretch for one visit while the party can fight: leaving it undoes it, J30's
	# statues turned back after each trip, s175)
	if _errand.is_empty() and (unfit or ((_pills_low(f) or _short_near_supplier(f)) and _supply_hold != _step \
			and not _in_once(f))) and not _no_shot(f):
		# pills given, not sold: the one who tops them up, nearer than any pharmacy (after 960
		# the shops are out of reach, J30's battles lost with 15 000 HD and no pills, s156)
		_probe(f)
		var sup := [f.map.id, -1, 0] if SUPPLIERS.has(f.map.id) else _hops(f.map.id, SUPPLIERS.keys(), _arrived_on)
		var ph := _hops(f.map.id, PHARMACIES, _arrived_on)
		var sk := "%s/%d/%d" % [f.map.id, _arrived_on, f.state.item_count(2)]
		# (given for nothing: whenever short of what is given and it is near, as a player would;
		# J30 at 960 set out on with 13 銀丹, five battles, lost, s157)
		var short_only: bool = not unfit and not _pills_low(f)   # (short of the need only: near ones)
		if not sup.is_empty() and (ph.is_empty() or int(ph[2]) > int(sup[2]) + 2) \
				and (not short_only or int(sup[2]) <= 2) \
				and int(_supply_tries.get(sk, 0)) < 3:
			_supply_tries[sk] = int(_supply_tries.get(sk, 0)) + 1
			if str(sup[0]) == f.map.id:
				for j: int in SUPPLIERS[f.map.id]:
					if j < f.events.n_actors and f.field.act[j].visible == 0x80:
						_say("pills low: to %s's actor %d, who gives them" % [f.map.id, j])
						_backs = 0   # (the walks back from it are the supplies', not the party taken off the map, s161)
						_supply_hold = _step
						await _reach(f, {"kind": "actor", "i": j, "why": "supplies"})
						return
			else:
				_say("pills low: to %s (%d doors), where they are given" % [sup[0], int(sup[2])])
				await _reach(f, {"kind": "trigger", "i": int(sup[1]), "why": "supplies (to %s)" % sup[0]})
				return
	if _errand.is_empty() and (_ammo_low(f) or unfit or pills_low) and f.state.money() >= 300 \
			and (_ammo_checked != _probed_key(f) or (unfit and (_unfit_checked != _probed_key(f) or not _grind.is_empty()))):
		# (training stays in one part of a map: out of pills there it went on with a member at 0 HP
		# and 21 000 HD, E50 at 660, s109)
		_probe(f)
		_ammo_checked = _probed_key(f)
		if unfit:
			_unfit_checked = _probed_key(f)
		var pool_a: Array = SHOPS
		if (pills_low or _pills_out(f)) and not _ammo_low(f) and not _no_shot(f):
			pool_a = SHOPS.filter(func(m: String) -> bool: return _sells_pills(m))   # (A02 sells none)
		var near_a := _hops(f.map.id, pool_a, _arrived_on)
		if near_a.is_empty() and pool_a != SHOPS:
			near_a = _hops(f.map.id, SHOPS, _arrived_on)   # (a shop not looked at yet may sell them)
		if near_a.is_empty() and unfit:
			# no way known to a shop: the doors not crossed at this point of the story, nearest first,
			# as a player looks for the way (EK6's t1 is E30 in the map data, E20 from 660: from E50
			# the shops were out of reach, the party trained on with pills out)
			var ex := _explore_door(f)
			_say("unfit (pills out %s, no shot %s) on %s/%d: no shops known from here%s" % [_pills_out(f), _no_shot(f),
				f.map.id, _arrived_on, (", trying %s/t%d" % [ex[0], ex[1]]) if not ex.is_empty() else ", nothing left to try"])
			if ex.is_empty() and _trace:
				_say("  edges %s/%d %s; E31/7 %s; E31 parts %s; links %s" % [f.map.id, _arrived_on,
					str(_edges(f.map.id, _arrived_on)), str(_edges("E3X", 1)), str(_regions.get("E3X", [])),
					str(_links.keys())])
			if not ex.is_empty():
				_unfit_checked = ""
				if str(ex[0]) == f.map.id:
					# (only the door walked to now: one on another map marked when its first hop was
					# walked was skipped on arrival, nothing left to try on E30, s123)
					_explored["%s/%d/%d" % [ex[0], ex[1], _var4()]] = true
				await _reach(f, {"kind": "trigger", "i": int(ex[2]), "why": "looking for the shops"})
				return
		if not near_a.is_empty() and (int(near_a[2]) <= 8 or unfit):
			_say("%s: to the shops (%s, %d doors)" % ["ammunition low" if _ammo_low(f) else \
				("hurt, no pills" if _pills_out(f) else "pills low"),
				near_a[0], int(near_a[2])])
			_errand = _new_errand(f, int(near_a[2]) + 2)
			if not _errand.is_empty() and (_pills_out(f) or pills_low):
				_errand["pills"] = true
			if pills_low:
				_pills_trip_money = f.state.money()
	if _errand.is_empty() and f.map.id == _walk_map and f.state.money() >= _shopped_money + 1000 \
			and _near_checked != _probed_key(f):
		_probe(f)
		_near_checked = _probed_key(f)   # once a visit (and part of the map)
		var near := _hops(f.map.id, SHOPS, _arrived_on)
		if not near.is_empty() and int(near[2]) <= 1:
			_errand = _new_errand(f, 1)
	if not _errand.is_empty():
		if SHOPS.has(f.map.id) and not (_errand["visited"] as Array).has(f.map.id):
			# the counter: a scripted spot (B11 t1: "Welcome.", service(2)), each once
			var done: Dictionary = _errand.get_or_add("spots", {})
			for k in f.map.triggers.size():
				var sk := "%s/%d" % [f.map.id, k]
				if _dest(f.map.triggers[k]) == "" and not done.has(sk):
					done[sk] = true
					await _reach(f, {"kind": "trigger", "i": k, "why": "shop counter"})
					return
			if _want_save and int(_errand.get("phase", 2)) == 2:
				for j in range(3, f.events.n_actors):
					var ak := "%s/a%d" % [f.map.id, j]
					var a = f.field.act[j]
					if not done.has(ak) and (a.flags & 0x80) and a.visible == 0x80 and _want_save:
						done[ak] = true
						await _reach(f, {"kind": "actor", "i": j, "why": "save point?"})
						return
			(_errand["visited"] as Array).append(f.map.id)
			_shopped_money = f.state.money()
		if int(_errand["phase"]) == 2 and f.state.money() < 100 and not _want_save and not _errand.has("home_only"):
			_errand["home_only"] = true   # nothing more to buy with what is left: home
		var pool: Array = SHOPS if int(_errand["phase"]) == 1 else _errand["to_buy"]
		var left := [] if _errand.has("home_only") else \
			pool.filter(func(m: String) -> bool: return not (_errand["visited"] as Array).has(m))
		_probe(f)
		var to := _hops(f.map.id, left, _arrived_on)
		var goal := ""
		if not to.is_empty():
			var from_home := _hops(_errand["home"], [to[0]], int(_errand["arr"]))
			# (a shop the way from home does not know, found from here: I20's spot t6 set the party
			# down beside I10-I12's doors, and the trip went home with none, s139)
			if (not from_home.is_empty() and int(from_home[2]) <= int(_errand["maxd"])) \
					or (from_home.is_empty() and int(to[2]) <= 2):
				goal = to[0]
		if goal != "":
			pass
		elif int(_errand["phase"]) == 1 and not (_errand["visited"] as Array).is_empty() and not _errand.has("home_only"):
			# every shop looked at: back to them to buy
			_errand["phase"] = 2
			_errand["to_buy"] = (_errand["visited"] as Array).duplicate()
			_errand["visited"] = []
			_errand["spots"] = {}
			_say("shopping: the lists of %s seen, %d HD" % [", ".join(_errand["to_buy"]), f.state.money()])
			return
		elif to.is_empty() and not left.is_empty() and not SHOPS.has(f.map.id) and _free_spot(f) >= 0:
			# no known way on from this part: a scripted spot first (C20's elevators)
			await _reach(f, {"kind": "trigger", "i": _free_spot(f, true), "why": "shopping (no way known: spot)"})
			return
		elif f.map.id != _errand["home"]:
			goal = _errand["home"]
		elif int(_errand["arr"]) >= 0 and not _region_of(f.map.id, _arrived_on).is_empty() \
				and not _region_of(f.map.id, _arrived_on).has(int(_errand["arr"])):
			# home, but in another part of it (B22's lower floor): a door within the map
			for e in _edges(f.map.id, _arrived_on):
				if e[1] == f.map.id and int(_errand["hops"]) < 60:
					_errand["hops"] = int(_errand["hops"]) + 1
					await _reach(f, {"kind": "trigger", "i": int(e[0]), "why": "shopping (home's other part)"})
					return
		_errand["hops"] = int(_errand["hops"]) + 1
		# the same place a third time: a way that loops (B53's card room and B5X's hatch room are
		# closed off until the story goes on)
		var seen: Dictionary = _errand.get_or_add("seen", {})
		var here_key := "%s/%d" % [f.map.id, _arrived_on]
		seen[here_key] = int(seen.get(here_key, 0)) + 1
		if int(seen[here_key]) > 3 and goal != _errand["home"]:
			_say("shopping: %s again, no way out of here" % here_key)
			goal = _errand["home"] if f.map.id != _errand["home"] else ""
			_errand["home_only"] = true
		if goal == "" or int(_errand["hops"]) > 60:
			if not (_errand["visited"] as Array).is_empty() or int(_errand["hops"]) > 1:
				_say("shopping done (%s), back on %s with %d HD" % [", ".join(_errand["visited"]), f.map.id, f.state.money()])
			_errand = {}
			_shopped_money = f.state.money()   # not again before more is earned
		else:
			var k := _first_hop(f, goal)
			if k < 0:
				_say("shopping: no way from %s to %s" % [f.map.id, goal])
				_errand = {}
				_shopped_money = f.state.money()
			else:
				_backs = 0
				await _reach(f, {"kind": "trigger", "i": k, "why": "shopping (to %s)" % goal})
				if _last_what.begins_with("NO PATH"):
					_no_way(f, k)   # another way next turn
				return
	if not _grind.is_empty() and _grind.has("at") and _errand.is_empty() and _step >= int(_grind["step"]) \
			and f.map.id != str(_grind["at"]) and not _grind.has("on_at"):
		# training moved to a map with battles: there first
		var hop := _first_hop(f, str(_grind["at"]))
		if hop >= 0:
			_backs = 0
			await _reach(f, {"kind": "trigger", "i": hop, "why": "training (to %s)" % _grind["at"]})
			return
		_grind.erase("at")
	if not _grind.is_empty() and _grind.has("at") and f.map.id == str(_grind["at"]):
		_grind["on_at"] = true
	elif not _grind.is_empty() and _grind.has("on_at") and _errand.is_empty():
		# out by the door for the battles' return: straight back in
		_grind.erase("on_at")
		var hop2 := _first_hop(f, str(_grind["at"]))
		if hop2 >= 0:
			_backs = 0
			await _reach(f, {"kind": "trigger", "i": hop2, "why": "training (back in %s)" % _grind["at"]})
			return
	if f.map.id != _walk_map and not (not _grind.is_empty() and _grind.has("at") and f.map.id == str(_grind["at"])):
		var back := _first_hop(f, _walk_map)
		_backs += 1
		if _backs > 12:
			_say("FAIL taken off the walkthrough's map %s 12 times at step %d" % [_walk_map, _step])
			_done = true
			return
		if back < 0 and _back_looks < 40:
			# no way known back: the doors and spots not tried at this point of the story, as a
			# player looks for the way (I20's main part is left by a spot, I11 -> I20 -> ? at 830, s140)
			var ex := _explore_door(f)
			if not ex.is_empty():
				_back_looks += 1
				_backs -= 1
				_say("no known door back from %s to %s: trying %s/t%d" % [f.map.id, _walk_map, ex[0], ex[1]])
				if str(ex[0]) == f.map.id:
					_explored["%s/%d/%d" % [ex[0], ex[1], _var4()]] = true
				await _reach(f, {"kind": "trigger", "i": int(ex[2]), "why": "looking for the way back"})
				return
		if back < 0:
			_say("FAIL on %s, the walkthrough is on %s: no known door back" % [f.map.id, _walk_map])
			_say("  arrived on %d, region %s, edges %s, F60 edges %s, links %s" % [_arrived_on,
				str(_region_of(f.map.id, _arrived_on)), str(_edges(f.map.id, _arrived_on)), str(_edges("F60", 0)),
				str(_links.keys().filter(func(k: String) -> bool: return k.begins_with("F60") or k.begins_with("C00")))])
			_done = true
			return
		await _reach(f, {"kind": "trigger", "i": back, "why": "back to " + _walk_map})
		return
	# training before a step that lost: the enemies here, then out and in again (they come back)
	if not _grind.is_empty() and _step >= int(_grind["step"]):
		var lv := 0
		for l in _levels(f):
			lv += int(l)
		if not _grind.has("base"):
			_grind["base"] = lv
			# the money earned since the last shops: spent first (the checkpoint took back what
			# was bought before the battle lost, not what was earned since)
			if f.state.money() >= _shopped_money + 1000 and _errand.is_empty():
				_probe(f)
				var near := _hops(f.map.id, SHOPS, _arrived_on)
				if not near.is_empty():
					_errand = _new_errand(f, int(near[2]) + 8)
					_say("shopping before step %d with %d HD" % [_step, f.state.money()])
					return
		var xp := 0
		for c: int in f.state.party_ids():
			if c >= 0 and c <= 7:
				var o: int = SYS.char_off(c)
				xp += f.state.block[o] | (f.state.block[o + 1] << 8) | (f.state.block[o + 2] << 16)
		if xp > int(_grind.get("xp", xp)):
			_grind["gained"] = int(_grind["trips"])
		_grind["xp"] = xp
		if lv > int(_grind.get("lv", lv)):
			_grind["saved_lv"] = int(_grind.get("saved_lv", int(_grind["base"])))
		_grind["lv"] = lv
		# every 8 trips with a level more than at the last save: to a save point and back (a battle
		# lost would take the training back to the checkpoint)
		if int(_grind["trips"]) > 0 and int(_grind["trips"]) % 8 == 0 and lv > int(_grind.get("saved_lv", int(_grind["base"]))) \
				and _errand.is_empty() and int(_grind.get("save_trip", -1)) != int(_grind["trips"]):
			_grind["save_trip"] = int(_grind["trips"])
			_grind["saved_lv"] = lv
			_want_save = true
			_probe(f)
			var near_t := _hops(f.map.id, SHOPS, _arrived_on)
			if not near_t.is_empty():
				_say("training: to a save point (%s, %d doors) at levels %s" % [near_t[0], int(near_t[2]), str(_levels(f))])
				_errand = _new_errand(f, int(near_t[2]) + 2)
				if not _errand.is_empty(): _errand["save"] = true
				return
		if lv < int(_grind["base"]) + int(_grind["gain"]) and int(_grind["trips"]) < 40 \
				and int(_grind["trips"]) - int(_grind.get("gained", 0)) < 6 \
				and _arrived_on >= 0 and _arrived_on < f.map.triggers.size() and _dest(f.map.triggers[_arrived_on]) != "":
			_grind["trips"] = int(_grind["trips"]) + 1
			_backs = 0   # the trips back in are the training's, not a walk taken off the map
			if int(_grind["trips"]) % 2 == 1:
				# across the map and back for random battles (out by a door and in again met none
				# once the map's people were fought: E50 at 660, s108)
				var far := _far_cell(f)
				if far.x >= 0:
					await _reach(f, {"kind": "cell", "i": -1, "x": far.x, "y": far.y, "why": "training (lv %d of %d): across" % [lv,
						int(_grind["base"]) + int(_grind["gain"])]})
					if not _last_what.begins_with("NO PATH"):
						return
			await _reach(f, {"kind": "trigger", "i": _arrived_on, "why": "training (lv %d of %d): out" % [lv,
				int(_grind["base"]) + int(_grind["gain"])]})
			if not _last_what.begins_with("NO PATH"):
				return
		if lv < int(_grind["base"]) + int(_grind["gain"]) and int(_grind["trips"]) < 40 and not _grind.has("at"):
			# no battles here (IK5 at 830: six trips and no experience, training done at the same
			# levels, event battle 8 lost again, s151): the map with the most battles at this point
			# of the story
			var best := ""
			var bn := 2
			for bk: String in _battles_on:
				var parts := bk.split("/")
				if parts[1].to_int() == _var4() and parts[0] != f.map.id and not SHOPS.has(parts[0]) \
						and int(_battles_on[bk]) > bn and not _hops(f.map.id, [parts[0]], _arrived_on).is_empty():
					best = parts[0]
					bn = int(_battles_on[bk])
			if best != "":
				_grind["at"] = best
				_grind["gained"] = int(_grind["trips"])
				_say("training: no battles on %s, to %s (%d battles there)" % [f.map.id, best, bn])
				return
		_say("training done before step %d: levels %s (%d trips)" % [_step, str(_levels(f)), int(_grind["trips"])])
		_grind = {}
		# kept by a save (a lost battle restores the last save or checkpoint): the shops' SIVA
		# terminals ("Exit / SAVE / District info / SIVA Net"), the money spent on the way
		_want_save = true
		_probe(f)
		var near_s := _hops(f.map.id, SHOPS, _arrived_on)
		if not near_s.is_empty():
			_say("to a save point (%s, %d doors)" % [near_s[0], int(near_s[2])])
			_errand = _new_errand(f, int(near_s[2]) + 2)
			if not _errand.is_empty(): _errand["save"] = true
		return   # the walkthrough's steps from there, next turn
	var st := _route[_step]
	var n := st.substr(1).to_int()
	_hist.append([_var4(), f.map.id, _step])
	_cur_step = _step
	_step += 1
	match st[0]:
		"t":
			if n >= f.map.triggers.size():
				_say("FAIL step %s: %s has no such trigger" % [st, f.map.id])
				_done = true
				return
			var map_t: String = f.map.id
			var v4_t: int = _var4()
			if not _once.is_empty() and str(_once["map"]) == "":
				_once["map"] = map_t
			var to_t: String = _dest(f.map.triggers[n])
			var gw := {"kind": "trigger", "i": n, "why": "walkthrough " + st}
			_probe(f)
			var reg_w := _region_of(map_t, _arrived_on)
			# (a path planned now first: the parts were worked out before a scripted spot opened a
			# wall, F50's t6 -> t1 in s105)
			if to_t != "" and not reg_w.is_empty() and not reg_w.has(n) \
					and not _on_trigger(f.map.triggers[n], f.field.act[0].x, f.field.act[0].y) \
					and _plan_pass(f, gw, false) < 0:
				# a door known not to be in this part: round by the map graph or its spots, not a walk
				# over the other triggers (F20 at 530: from the lower part the walk to t16 crossed
				# t9, t5 and t0 into F10, then back up by t6)
				gw["skip"] = true
			await _reach(f, gw)
			if not _last_what.begins_with("fought"):
				_supply_hold = -1   # the step tried: supplies again when short
			# (not a walk a random battle ended: J30's t1 at 960, one battle on the way and the
			# party went back again, the step never reached, s168)
			# (or any door step given up before its trigger fired: E50's t1 after a battle on the way, the
			# party stuck on the stairs, was taken for done, s107)
			if _field() == f and f.map != null and f.map.id == map_t and _var4() == v4_t \
					and _step == _cur_step + 1 and not _last_what.begins_with("NO PATH") \
					and ((to_t != "" and to_t != map_t) or (f.field.last_trigger != n and _last_what != "fired")):
				# (a spot that fired and warped within the map is done: the last trigger is then the
				# one it set the party on, J20's t24 to t21's room taken again and again, s153)
				# a door to another map that only ran a scene (A3B's t1 after 510: a talk first):
				# the step again, not the next one on the wrong map
				# (a walk a random battle ended is not a try: E31's t7 at 660, five battles on the way
				# and the step was taken for done, the next one fired E31's own t1, s112)
				if not _last_what.begins_with("fought"):
					_door_retry += 1
				if _door_retry <= 4:
					_step = _cur_step
					_hist.pop_back()
			else:
				_door_retry = 0
		"a", "W":
			await _reach(f, {"kind": "actor", "i": n, "why": "walkthrough " + st})
		"o":
			await _reach(f, {"kind": "actor", "i": n, "why": "walkthrough " + st})
		"c":
			_say("walkthrough %s: the command menu, item %d" % [st, n])
			_intent = n
			await _press("btn_return")   # Return on the field: the command menu
			await _settle(f)
		"w":
			await _frames(n)
		_:
			_say("WARN unknown step " + st)


# --- shops and equipment ------------------------------------------------------------------------------

## What to buy in this shop, from the lists of the shops seen (as a player reads them, prices
## included): the money is shared out among the members, weapons first, then body armour (each
## member the best that its share pays for, then the rest raises them in turn), a gun priced with 40
## shots of its rounds; then ammunition and healing pills. What another shop of the trip sells is
## bought there. On a trip's first look at shops not seen yet, nothing is bought (they are all looked
## at first). The equipping follows on the field.
func _plan_shopping(shop: Dictionary) -> void:
	var f := _field()
	var st: GameState = f.state
	_shop_seen[f.map.id] = shop
	_shop_plan = []
	if int(_errand.get("phase", 2)) == 1:
		_say("shop: %d HD, looking at the lists" % st.money())
		return
	var money: int = st.money()
	var tb: Dictionary = SYS.tables()
	var sources := {}
	for m: String in _errand.get("to_buy", []):
		if _shop_seen.has(m) and not (_errand["visited"] as Array).has(m):
			sources[m] = _shop_seen[m]
	sources[f.map.id] = shop
	var sold := {}   # code -> [map, category index]; this shop's first
	for m: String in sources:
		var cats: Array = sources[m]["categories"]
		for k in cats.size():
			if cats[k].get("sell", false):
				continue
			for row: Dictionary in cats[k].get("rows", []):
				for code: int in row["codes"]:
					if code & 0xff and (not sold.has(code) or m == f.map.id):
						sold[code] = [m, k]
	# ten HP pills kept for before the gear (s69: a laser cannon took 6050 of 6875 HD at C11, then
	# the pharmacy had nothing to sell to a party with one pill left)
	var pill_keep := 0
	var pill_kept := 0
	var pill_tens := 0
	# a pill that heals less than a round's hits only loses ground (F60 at 530: 100 a round, 救丹
	# 50; a battle lost with 36 held): 銀丹 then, ten of them up to half the money
	# (when ten 銀丹 fit: else 救丹 as before, not nothing: s98 crossed F60 with none, 661 HD)
	var weak := _hit_max > 50 and sold.has(2) and 10 * SYS.item_price(2) <= money / 2
	var held_p: int = (0 if weak else st.item_count(1)) + st.item_count(2) + st.item_count(3) + st.item_count(4)
	for code in [3, 2, 1]:
		if weak and code == 1:
			continue
		# (救丹 only, the hits over 50: up to 60 of them, ten for 300 HD out of 56 000 ran out on
		# the way to I52, s147)
		var p_max := 50 if code != 1 else (60 if _hit_max > 50 else 30)
		if sold.has(code) and held_p < p_max:
			# the best pill whose ten fit a third of the money (not the best sold, then none: s68
			# went into F60 with one pill and lost); 救丹's tens up to 30 held (50 HP each: ten
			# did not last F60 at level 16, s74)
			var ten := 10 * SYS.item_price(code)
			# (ten 救丹 whatever the money when fewer than ten pills are held: s99 left the pharmacy
			# with none and 651 HD, ten being more than a third of it)
			if ten <= money / (2 if weak and code == 2 else 3) or (code == 1 and held_p < 10 and ten <= money):
				pill_kept = code
				# (the better pills' tens up to 50 held within that money: ten 銀丹 ran out between
				# I51 and I52 at 830, the way back to the shops eight doors long, s147)
				pill_tens = clampi(mini((50 - held_p + 9) / 10, (money / (2 if weak and code == 2 else 3)) / ten), 1, 4) \
					if code != 1 else clampi(mini((p_max - held_p + 9) / 10, (money / 3) / ten), 1, 6)
				pill_keep = ten * pill_tens
				break
	money -= pill_keep
	var party: Array = st.party_ids()
	var buys := []   # {code, slot, row, char} or {code, qi}
	var reserved := 0   # set aside for a new gun's first rounds and the gunners' shots
	var shots := {}   # ammunition code -> rounds the gunners want (40 shots each)
	for row in [0, 1]:
		if row == 1:
			# before body armour: 40 shots for each member who will hold a gun (they share the
			# rounds; armour on a party without rounds only makes the battles it runs from longer)
			var first := {}   # ammunition code -> rounds already set aside with a new gun
			for slot in party.size():
				var c: int = party[slot]
				if c == 4 or c == 6 or c > 7:
					continue
				var w: int = st.block[SYS.char_off(c) + SYS.C_WEAPON]
				var bought := false
				for b: Dictionary in buys:
					if int(b["slot"]) == slot:
						w = int(b["code"]) & 0xff
						bought = true
				var g := _gun(w)
				if not g.is_empty():
					shots[g[0]] = int(shots.get(g[0], 0)) + 40 * int(g[1])
					if bought:
						first[g[0]] = int(first.get(g[0], 0)) + 40 * int(g[1])
			for a: int in shots:
				var ac := a if sold.has(a) else (a | 0x100 if sold.has(a | 0x100) else 0)
				var want: int = int(shots[a]) - st.item_count(a) - st.item_count(a | 0x100) - int(first.get(a, 0))
				if ac and want > 0:
					var cost: int = mini(money, want * SYS.item_price(ac))
					money -= cost
					reserved += cost
		# the members this row is for, and what is better than theirs: [code, power, cost]
		var needs := []
		for slot in party.size():
			var c: int = party[slot]
			if c == 4 or c == 6 or c > 7 or (row == 1 and c == 5):
				continue
			var o: int = SYS.char_off(c)
			var cur: int = _power(row, st.block[o + (SYS.C_WEAPON if row == 0 else SYS.C_ARMOUR)])
			var opts := []
			for code: int in sold:
				if (code >> 8) != 2 + row:
					continue
				var idx: int = code & 0xff
				var cost: int = SYS.item_price(code)
				if row == 0:
					var d: int = tb["weapons"][idx]["data_offset"] if idx < tb["weapons"].size() else 0
					if not d or not (st.block[o + SYS.C_MASK] & (1 << (SYS._raw(d + 4) & 31))):
						continue
					var g := _gun(idx)
					if not g.is_empty():
						# a gun is priced with 40 shots of its rounds: what it costs to use (C50: the
						# machine gun's 9-round bursts for three members spent more than the battles paid)
						var ammo: int = g[0]
						var ac := ammo if sold.has(ammo) else (ammo | 0x100 if sold.has(ammo | 0x100) else 0)
						if not ac:
							continue   # a gun without rounds
						cost += 40 * int(g[1]) * SYS.item_price(ac)
				else:
					var cat: int = SYS._armour_raw(idx).z
					if not (cat == 0 or (cat == 5 and c == 3)):
						continue
				if _power(row, idx) > cur:
					opts.append([code, _power(row, idx), cost])
			if not opts.is_empty():
				needs.append({"slot": slot, "c": c, "opts": opts, "pick": []})
		# each its share, then the rest raises them in turn
		for n in needs.size():
			var share: int = money / (needs.size() - n)
			var best := []
			for o: Array in needs[n]["opts"]:
				if int(o[2]) <= share and (best.is_empty() or int(o[1]) > int(best[1])):
					best = o
			if not best.is_empty():
				needs[n]["pick"] = best
				money -= int(best[2])
		for nd: Dictionary in needs:
			var had: int = int(nd["pick"][2]) if not (nd["pick"] as Array).is_empty() else 0
			var best: Array = nd["pick"]
			for o: Array in nd["opts"]:
				if int(o[2]) <= money + had and (best.is_empty() or int(o[1]) > int(best[1])):
					best = o
			if not best.is_empty():
				money += had - int(best[2])
				nd["pick"] = best
		for nd: Dictionary in needs:
			if not (nd["pick"] as Array).is_empty():
				var code: int = nd["pick"][0]
				reserved += int(nd["pick"][2]) - SYS.item_price(code)   # the rounds, bought below
				buys.append({"code": code, "slot": nd["slot"], "row": row, "char": nd["c"]})
	# ammunition for the guns the members will hold (ten HP pills kept for first: a party out of
	# pills goes on hurt; C5B, after the money went on a gun and its rounds)
	money += reserved
	var guns := {}
	for slot in party.size():
		var c: int = party[slot]
		if c == 4 or c == 6 or c > 7:
			continue
		var w: int = st.block[SYS.char_off(c) + SYS.C_WEAPON]
		for b: Dictionary in buys:
			if b.has("slot") and int(b["slot"]) == slot and int(b["row"]) == 0:
				w = int(b["code"]) & 0xff
		var d: int = tb["weapons"][w]["data_offset"] if w and w < tb["weapons"].size() else 0
		if d and SYS._raw(d + 5) & 15:
			guns[(SYS._raw(d + 5) & 15) + 0x11] = true
	for code: int in guns:
		for alt in [code, code | 0x100]:
			if sold.has(alt) and st.item_count(alt) < 300:
				var have: int = st.item_count(code) + st.item_count(code | 0x100)
				if SYS.item_price(alt) * 100 <= money / 2:
					money -= SYS.item_price(alt) * 100
					buys.append({"code": alt, "qi": 2})
					have += 100
				# cheap rounds: hundreds more, up to 500 held, while they cost a tenth of the money
				# (handgun rounds at 1 HD, 100 a trip: each training stint on E50 ended six doors back
				# at E10 for more, s121)
				var h := 0
				while have < 500 and h < 4 and SYS.item_price(alt) * 100 <= money / 10:
					money -= SYS.item_price(alt) * 100
					buys.append({"code": alt, "qi": 2})
					have += 100
					h += 1
				# then tens while the money lasts, up to the gunners' shots (at least 50 rounds)
				var n := 0
				while SYS.item_price(alt) * 10 <= money and n < 30 \
						and have < maxi(50, int(shots.get(code, 0))):
					money -= SYS.item_price(alt) * 10
					buys.append({"code": alt, "qi": 1})
					have += 10
					n += 1
	for t in pill_tens:
		buys.append({"code": pill_kept, "qi": 1})
	# 金丹 one by one when the hits are over 150 (its ten cost 60 000): event battle 8 on I5X at
	# 830 hits for 200-300, 銀丹 heals 100, three tries lost with the enemy at 38-1480 HP, s150
	if sold.has(3) and _hit_max > 150:
		var g := 0
		while st.item_count(3) + g < 10 and SYS.item_price(3) <= money / 3:
			money -= SYS.item_price(3)
			buys.append({"code": 3, "qi": 0})
			g += 1
	for code in [4, 3, 2, 1, 6, 5]:   # pills: HP +9999 / 300 / 100 / 50, MP +200 / 50
		if sold.has(code) and st.item_count(code) < 10 and SYS.item_price(code) * 10 <= money / 2:
			money -= SYS.item_price(code) * 10
			buys.append({"code": code, "qi": 1})
	if not _lost.is_empty():
		# after a battle lost: some HP pills whatever is left (the party goes into it again whole)
		for code in [3, 2, 1]:
			if sold.has(code) and st.item_count(code) < 5 and SYS.item_price(code) * 10 <= money:
				money -= SYS.item_price(code) * 10
				buys.append({"code": code, "qi": 1})
				break
	# this shop's part of it
	var later := []
	for b: Dictionary in buys:
		var src: Array = sold[int(b["code"])]
		if src[0] != f.map.id:
			later.append("%s at %s" % [_item_name(int(b["code"])), src[0]])
			continue
		_shop_plan.append({"cat": src[1], "code": b["code"], "qi": int(b.get("qi", 0))})
		if b.has("slot"):
			_equip_plan.append({"slot": b["slot"], "row": b["row"], "code": b["code"], "char": b["char"]})
	# the lists are walked category by category, in the plan's order within each
	_shop_plan.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["cat"] < b["cat"])
	# room in the bag: the 40 item slots full refuse a buy ("full", f_80c6a; s137 bought nothing at
	# B11 for hours with 48 items held). Spare weapons and armour are sold first, the cheapest first,
	# for the new codes and the gear a new piece takes off (two more).
	_sell_slots = []
	var free := 0
	var held := {}
	for i in 40:
		if SYS.slot_count(st, i) == 0 or not (SYS.slot_code(st, i) & 0xff):
			free += 1
		else:
			held[SYS.slot_code(st, i)] = true
	var need := 0
	var new_codes := {}
	for x: Dictionary in _shop_plan:
		if not held.has(int(x["code"])) and not new_codes.has(int(x["code"])):
			new_codes[int(x["code"])] = true
			need += 1
	if not _shop_plan.is_empty() and need + 2 > free:
		var spare := []
		for i in 40:
			var c := SYS.slot_code(st, i)
			if SYS.slot_count(st, i) > 0 and (c & 0xff) and (c >> 8) >= 2 and not SYS.is_key_item(c) \
					and not new_codes.has(c) and SYS.item_price(c) > 0:
				spare.append(i)
		spare.sort_custom(func(a: int, b: int) -> bool:
			return SYS.item_price(SYS.slot_code(st, a)) < SYS.item_price(SYS.slot_code(st, b)))
		_sell_slots = spare.slice(0, need + 2 - free)
		if not _sell_slots.is_empty():
			_say("shop: %d slots free for %d new, selling %s" % [free, need,
				", ".join(_sell_slots.map(func(i: int) -> String: return _item_name(SYS.slot_code(st, i))))])
	_say("shop: %d HD, plan %s%s" % [st.money(), str(_shop_plan.map(func(x: Dictionary) -> String:
		return "%s x%d" % [_item_name(int(x["code"])), SYS.QUANTITIES[int(x["qi"])]])),
		(", later " + ", ".join(later)) if not later.is_empty() else ""])


var _shop_seen := {}   # shop map -> its lists (BotView's "shop"), as seen at its counter


## A shopping trip from here: the shops within maxd doors of it, looked at first unless all were
## seen before (phase 1), then visited again to buy (phase 2).
func _new_errand(f: Node, maxd: int) -> Dictionary:
	if not _returnable(f.map.id):
		_say("no shopping from %s: no door known back into it" % f.map.id)
		return {}
	var e := {"home": f.map.id, "arr": _arrived_on, "maxd": maxd, "visited": [], "hops": 0, "phase": 2, "to_buy": []}
	for m: String in SHOPS:
		var h := _hops(f.map.id, [m], _arrived_on)
		if not h.is_empty() and int(h[2]) <= maxd:
			if not _shop_seen.has(m):
				e["phase"] = 1
			(e["to_buy"] as Array).append(m)
	if int(e["phase"]) == 1:
		e["to_buy"] = []
	# a shop's terminal on the way: save there when levels or money were gained since the last save
	# (a battle lost goes back to it: the training and its money with it)
	if _progress(f) > int(_saved.get("progress", -1)):
		_want_save = true
	return e


## What a save keeps that matters to the bot: the party's levels, and money in 500s.
func _progress(f: Node) -> int:
	var n: int = f.state.money() / 500
	for c: int in f.state.party_ids():
		if c >= 0 and c < 8:
			n += 100 * f.state.block[SYS.char_off(c) + SYS.C_LEVEL]
	return n


## Pills from the ITEM command for a member below half HP (below 90 % before a step that lost a
## battle: the party goes into it whole); true when the menu was opened.
func _heal_now(f: Node) -> bool:
	var before_lost := _grind.is_empty() and _lost.keys().any(func(k: int) -> bool: return k >= _step and k - _step <= 4)
	var code := _heal_code(f, 0.9 if before_lost else 0.5)
	var pills := 0
	for pc in [1, 2, 3, 4]:
		pills += f.state.item_count(pc)
	if pills < _heal_pills:
		_heal_tries = 0   # the last one was taken: only a heal that did nothing counts as a try
	_heal_pills = pills
	# the qi first (a spell of 栄気 casts on the field for what it costs, the pills only given 20
	# at a time after 960: J30's walk lost with the pills gone and the party's qi full, s170)
	var mh := _magic_heal_plan(f, 0.9 if before_lost else 0.5)
	if mh.is_empty() or _mheal_tries >= 3:
		if mh.is_empty():
			_mheal_tries = 0
	else:
		_mheal_tries += 1
		mh["phase"] = "caster"
		mh["below"] = 0.9 if before_lost else 0.8
		_mheal = mh
		_intent = 0   # MAGIC
		await _press("btn_return")
		await _settle(f)
		_mheal = {}
		return true
	if code and _heal_tries < 3:
		_heal_tries += 1
		_heal = {"code": code, "below": 0.9 if before_lost else 0.8}
		_intent = 1   # ITEM
		await _press("btn_return")
		await _settle(f)
		_heal = {}
		return true
	if not code:
		_heal_tries = 0
	return false


## A member to heal on the field: below the share given, or with no more HP than one battle here
## took (F60 at 530: 90 a round on member 1, a battle begun at 56 HP lost with 40 pills held).
func _short(f: Node, c: int, below: float) -> bool:
	if c < 0 or c > 7:
		return false
	var o := GameState.OFF_CHARS + 40 * c
	var hp: int = f.state.le16(o + 14)
	var loss: int = int(_fight_loss.get(f.map.id, 0)) if f.map else 0
	var missing: int = f.state.le16(o + 12) - hp
	# (never at full HP: twice F60's loss is above anyone's maximum, and the ITEM menu picked a
	# whole member again and again, s91–s93)
	return missing > 0 and (_member_hp(f, c) < below \
		or (loss > 0 and hp > 0 and (missing >= 80 or (hp <= 2 * loss and missing >= 20))))
	# (80: most of a 銀丹's 100, not half of it: after 960 the pills are given 20 at a time, and
	# top-ups of 30-50 after each battle on J22 left none for J30's, s169)


var _fight_loss := {}   # map -> the most HP a member lost in one battle there
var _hp_start := {}
var _turn_hp := {}    # battle member -> HP at its last turn
var _hit_max := 0     # the most HP a member lost in one round of a battle


func _member_hp(f: Node, c: int) -> float:
	if c < 0 or c > 7:
		return 1.0
	var o := GameState.OFF_CHARS + 40 * c
	return float(f.state.le16(o + 14)) / maxf(1.0, f.state.le16(o + 12))


## The pill for the most hurt member below half HP (the smallest that makes up the loss, else the
## strongest held), or 0.
func _heal_code(f: Node, below := 0.5) -> int:
	var worst := -1
	var lack := 0
	for c: int in f.state.party_ids():
		if _short(f, c, below):
			var o := GameState.OFF_CHARS + 40 * c
			var l: int = f.state.le16(o + 12) - f.state.le16(o + 14)
			if l > lack:
				lack = l
				worst = c
	if worst < 0:
		return 0
	var best := 0
	for code_hp: Array in [[1, 50], [2, 100], [3, 300], [4, 9999]]:
		if f.state.item_count(code_hp[0]) > 0:
			best = code_hp[0]
			if code_hp[1] >= lack:
				break
	return best


## A weapon's attack (row 0) or a body armour's defence (row 1).
func _power(row: int, idx: int) -> int:
	if not idx:
		return 0
	if row == 0:
		var tb: Dictionary = SYS.tables()
		var d: int = tb["weapons"][idx]["data_offset"] if idx < tb["weapons"].size() else 0
		return SYS._raw(d + 2) | (SYS._raw(d + 3) << 8) if d else 0
	return SYS._armour_raw(idx).x


func _item_name(code: int) -> String:
	var f := _field()
	if f == null or f.commands == null:
		return "item %x" % code
	return GameText.decode(f.commands.screens.item_name(code)).strip_edges() + " (%x)" % code


func _char_name(c: int) -> String:
	var f := _field()
	if f == null or f.commands == null:
		return "char %d" % c
	return GameText.decode(f.commands.screens.char_name(c)).strip_edges()


func _cheat(st: String) -> bool:
	for c in ["lv", "gear", "give", "go", "setw", "setb", "heal"]:
		if st.begins_with(c):
			return true
	return false


func _levels(f: Node) -> Array:
	var r := []
	for c: int in f.state.party_ids():
		if c >= 0 and c < 8:
			r.append(f.state.block[GameState.OFF_CHARS + GameState.CHAR_SIZE * c + 3])
	return r


func _hp(f: Node) -> Array:
	var r := []
	for c: int in f.state.party_ids():
		if c >= 0 and c < 8:
			var o := GameState.OFF_CHARS + 40 * c
			r.append("%d/%d" % [f.state.le16(o + 14), f.state.le16(o + 12)])
	return r


## The weakest member's HP, as a fraction of the maximum.
func _hp_ratio(f: Node) -> float:
	var r := 1.0
	for c: int in f.state.party_ids():
		if c >= 0 and c < 8:
			var o := GameState.OFF_CHARS + 40 * c
			r = minf(r, float(f.state.le16(o + 14)) / maxf(1.0, f.state.le16(o + 12)))
	return r


## This map's next person to talk to, chest to open or enemy to fight.
func _next_goal(f: Node) -> Dictionary:
	var lead = f.field.act[0]
	var best := {}
	var best_d := 1 << 30
	var acts: Array = f.events.entries.get("actors", [])
	# a party that cannot fight (no shot left, or hurt with no pills) opens no chest (some hold an
	# enemy) and seeks no enemy: the shops first (C5B: a chest's battle again and again, fled each
	# time, until the last member fell)
	var unfit := _pills_out(f) or _no_shot(f)
	if not _errand.is_empty() and _pills_out(f) and not _errand.has("pills") and not _no_shot(f):
		# a trip set out with pills, and they ran out on the way (F60 at 530: a shopping trip
		# across it back to C10, one of the party at 0 HP, lost): the nearest pharmacy instead
		_say("hurt, no pills on a trip: the nearest pharmacy instead")
		_errand = {}
		_unfit_checked = ""
	for i in range(3, f.events.n_actors):
		var a = f.field.act[i]
		if not (a.flags & 0x80) or not (int(f.events.sprites[i]["visible"]) & 0x80):
			continue
		var key := "%s/%d" % [f.map.id, i]
		if _skipped.has(key):
			continue
		var why := ""
		if a.type in [0, 2] and i - 3 < acts.size() and int(acts[i - 3]["talk"]) != 0:
			if not _talked.has("%s/%d" % [key, _var4()]):
				why = "talk"
		elif a.type == 3:
			var recs: PackedByteArray = f.events.prog.get("actors", PackedByteArray())
			var o := 16 + 8 * (i - 3)
			# (at most 3 tries a chapter: F60's actor 17 holds a battle won each time, the chest
			# never marked open: a money loop, not a chest)
			if o + 8 <= recs.size() and not f.state.chest_open(recs[o + 5]) and not unfit \
					and int(_chest_tries.get("%s/%d" % [key, _var4()], 0)) < 3:
				why = "chest"
		elif a.type == 4 and not _fought.has("%s/%d" % [key, _var4()]) and _hp_ratio(f) > 0.5 and not unfit \
				and _levels(f).min() >= int(_fight_lost.get(key, -99)) + 3:
			# (one that beat the party: again three levels on, the loss took back what was earned
			# since the save: I52's actors 8 and 3 at 830, 4000-5000 HP each, s148)
			why = "fight"
		if why == "":
			continue
		var d: int = absi(a.x - lead.x) + absi(a.y - lead.y)
		if d < best_d:
			best_d = d
			best = {"kind": "actor", "i": i, "why": why, "key": key}
	return best


## Walk to a goal with the field running (the arrow held is re-planned every tick) until it is
## reached: a talk ran, a chest opened, a battle started, the trigger fired or the map changed.
func _reach(f: Node, g: Dictionary) -> void:
	var map0: String = f.map.id
	var defeats0 := int(f.get_meta("defeats", 0))
	var var40 := _var4()   # (a door's story script can set the next milestone on the way)
	var arr0 := _arrived_on
	if _trace:
		_say("  reach %s %s %d (step %d, arrived on t%d)" % [g["why"], g["kind"], int(g["i"]), _step, _arrived_on])
	_reaching = g
	var talks0: int = f.events.talks
	var battles0: int = _counts["battles"]
	var frames := 0
	var last := Vector2i(-1, -1)
	var still := 0
	var i: int = g["i"]
	# a trigger is done once the field has fired it (f_79b3a's "last fired"); standing on it already
	# fired, the leader steps off first
	var armed: bool = g["kind"] != "trigger" or f.field.last_trigger != i
	var fired := false
	var no_path := false
	var unstick := 0
	var backoff := 0
	var rearms := 0
	var visits := {}
	var trail := []
	var seen := Vector2i(f.field.act[0].x, f.field.act[0].y)
	var jumped := false   # moved across the map at once: an inner door, a script's warp
	var busy_n := 0
	var talks_step: int = f.events.talks
	var busy_at := Vector2i(-1, -1)
	var switches := 0
	var pressed := {}
	_path = []
	if g.get("skip", false):
		no_path = true   # (not walked: a door known not to be in this part)
	while frames < GIVE_UP and not no_path:
		if not is_instance_valid(f) or _field() != f or f.map == null or f.map.id != map0:
			break
		if f.field.last_trigger >= 0 and map0 == _walk_map:
			# (on the walkthrough's map only: F50's arrival door, t0, replaced FK3's t1 in s104)
			_crossed = [map0, f.field.last_trigger]
		if not _free(f):
			_hold(-1)
			# something answered the walk: a script, a talk, a battle. On the way to a door, a talk
			# with someone in the way or a battle is not the door: the walk goes on
			var at_goal: bool = g["kind"] != "trigger" or f.field.last_trigger == i
			# a contact battle on the step onto the trigger: the trigger is marked fired but its
			# script did not run (B5X's hatch): off it and on again
			var battle_on_goal: bool = g["kind"] == "trigger" and at_goal and f._battle != null
			if _trace:
				_say("  busy at %s, last trigger %d pending %d, var4 %d" % [str(Vector2i(lead_x(f), f.field.act[0].y)),
					f.field.last_trigger, f.field.pending, _var4()])
			var bpos := Vector2i(f.field.act[0].x, f.field.act[0].y)
			busy_n = busy_n + 1 if bpos == busy_at else 0
			busy_at = bpos
			if busy_n >= 30:
				# busy again and again in the same place (C20 after 520: the walk never got a step in)
				_say("  STUCK busy at %s: busy %s waiting %s battle %s ended %s point %s events %s" % [str(bpos),
					str(f._busy), str(f._waiting), str(f._battle != null), str(f.ended), str(BotView.point.keys()),
					str(f.events.busy)])
				no_path = true
				break
			var battles_b: int = _counts["battles"]
			await _settle(f)
			# (the talk is counted as it starts, before the field shows busy: against the last step's)
			if is_instance_valid(f) and _field() == f and f.map != null and f.map.id == map0 \
					and f.events.talks != talks_step and str(g["why"]) != "talk":
				# a talk on the way somewhere else: whoever was walked into (the nearest person) is a
				# wall for this chapter's plans (C20 after 520: two people in the corridor, each
				# talked to at every try)
				_wall_nearest(f)
				_path = []
			if _counts["battles"] != battles_b and is_instance_valid(f) and _field() == f and f.map != null \
					and f.map.id == map0 and not f._busy and _heal_code(f, 0.5):
				# a random battle on the way left someone hurt: the walk ends ("fought"), and the field
				# turn's pills come before the next one (F60 at 530, battles one after another on a
				# long walk; the ITEM menu from inside the walk hung, s92)
				break
			if g["kind"] == "actor" and _counts["battles"] != battles_b and is_instance_valid(f) and _field() == f \
					and f.map != null and f.map.id == map0 and rearms < 20:
				# a random battle on the way (F60's floor): the walk to the person or chest goes on,
				# unless the leader stood beside it (a battle in its script)
				var ga = f.field.act[i]
				var gl = f.field.act[0]
				if absi(ga.x - gl.x) + absi(ga.y - gl.y) > 3:
					rearms += 1
					_path = []
					still = 0
					continue
			if battle_on_goal and rearms < 3 and is_instance_valid(f) and _field() == f and f.map != null \
					and f.map.id == map0 and f.field.last_trigger == i:
				rearms += 1
				armed = false
				_path = []
				still = 0
				continue
			if at_goal or not is_instance_valid(f) or _field() != f or f.map == null or f.map.id != map0:
				fired = g["kind"] == "trigger"
				break
			_path = []
			still = 0
			continue
		if f.events.talks != talks_step and str(g["why"]) != "talk":
			# a talk with no script (C20's actor 27 at 530: nothing to say, the field never busy)
			_wall_nearest(f)
			_path = []
		talks_step = f.events.talks
		var lead = f.field.act[0]
		if absi(lead.x - seen.x) + absi(lead.y - seen.y) > 4:
			jumped = true
			if g["kind"] == "trigger" and _dest(f.map.triggers[i]) == "" and f.field.last_trigger == i:
				# a scripted spot's warp within the map: it fired (walking on to it from where the
				# warp put the party crossed F20's t6, the warp back, s97). Another trigger's jump (an
				# inner door on the way, F20's t5 on the way to t14: s102) is not the spot's
				fired = true
				seen = Vector2i(lead.x, lead.y)
				break
		seen = Vector2i(lead.x, lead.y)
		if g["kind"] == "trigger":
			if f.field.last_trigger != i:
				armed = true
			elif armed:
				fired = true
				break
		# the planned path is followed; re-planned off it, or stuck on it (a person in the way)
		var pos0 := Vector2i(lead.x, lead.y)
		var d := -1
		var k := -1
		for n in _path.size():
			if _path[n][0] == pos0:
				k = n
		if k < 0 or (still > 0 and still % 40 == 0):
			d = _plan(f, g)
		else:
			d = _path[k][1]
		if d == -4:
			fired = true   # on the cell walked to
			break
		if d == -2:
			d = _step_off(f, f.map.triggers[i])
		if d == -3:
			# on the door's opener: the door opens (a cutscene changes its tiles)
			var okey := "%s/%d" % [f.map.id, _opener(f, i)]
			_opened[okey] = int(_opened.get(okey, 0)) + 1
			_hold(-1)
			await _settle(f)
			await _frames(20)
			if not is_instance_valid(f) or _field() != f:
				break
			_path = []
			continue
		# a talk right after a door would run the door's entry first (the talk prologue is the last
		# fired trigger's, f_79e68): off the door first
		if g["kind"] == "actor" and f.field.last_trigger >= 0 and f.field.last_trigger < f.map.triggers.size() \
				and _on_trigger(f.map.triggers[f.field.last_trigger], lead.x, lead.y):
			var off := _step_off(f, f.map.triggers[f.field.last_trigger])
			if off >= 0:
				d = off
		if d < 0 and unstick < 4 and _reach_size < 12:
			# boxed in for now (people around the arrival spot): a free step, then plan again
			unstick += 1
			for dd in 4:
				var a: int = 4 << (8 * (lead.layer & 1))
				var nx: int = lead.x + DIRS[dd].x
				var ny: int = lead.y + DIRS[dd].y
				if not (f.field.attr_at(nx, ny) & a or f.field.attr_at(nx + 1, ny) & a) \
						and not _any_trigger(f.map, nx, ny, {}):
					d = dd
					break
			if d >= 0:
				# one cell: held until the leader has moved
				var p0 := Vector2i(lead.x, lead.y)
				_hold(d)
				for _t in 30:
					await _frames(1)
					if Vector2i(lead.x, lead.y) != p0 or not _free(f):
						break
				_hold(-1)
				_path = []
				continue
		if d >= 0 and still > 0 and still % 60 == 0 and backoff < 6:
			# pushing into the same cell for a second (a follower pushed up E50's stairs onto the
			# cell ahead, on the other layer, s107): a step back or aside lets the party re-form
			backoff += 1
			var a2: int = 4 << (8 * (lead.layer & 1))
			var bd := -1
			for dd: int in [(d + 2) % 4, (d + 1) % 4, (d + 3) % 4]:
				var nx: int = lead.x + DIRS[dd].x
				var ny: int = lead.y + DIRS[dd].y
				if not (f.field.attr_at(nx, ny) & a2 or f.field.attr_at(nx + 1, ny) & a2) \
						and not _any_trigger(f.map, nx, ny, {}):
					bd = dd
					break
			if bd >= 0:
				var p1 := Vector2i(lead.x, lead.y)
				for _n in 2:
					_hold(bd)
					for _t in 30:
						await _frames(1)
						if Vector2i(lead.x, lead.y) != p1 or not _free(f):
							break
					p1 = Vector2i(lead.x, lead.y)
				_hold(-1)
				await _frames(20)
				_path = []
				still = 0
				continue
		if d < 0 and g["kind"] == "trigger" and not g.get("switch", false) and switches < 8:
			# no way: a switch set in a wall first, as a player presses it (I51's t7 opens the
			# shutter at (157,89) for the time on the map: shut again on each arrival, the party
			# walked from I5B to I52 through it and never back, s144)
			# (the nearest the door first: I51's t3-t6 were pressed before t7, the shutter's, s147)
			var sw := -1
			var sd := 1 << 30
			var tg: Dictionary = f.map.triggers[i]
			for j in f.map.triggers.size():
				var o: Dictionary = f.map.triggers[j]
				if j == i or pressed.has(j) or _dest(o) != "" or not (int(o["flags"]) & 0x80) \
						or not (f.field.attr_at(int(o["x"]), int(o["y"])) & 4):
					continue
				var dd: int = absi(int(o["x"]) - int(tg["x"])) + absi(int(o["y"]) - int(tg["y"]))
				if dd < sd and _plan_pass(f, {"kind": "trigger", "i": j, "why": "switch probe"}, false) >= 0:
					sw = j
					sd = dd
			if sw >= 0:
				switches += 1
				pressed[sw] = true
				_say("  no way to %s %d on %s: its switch t%d first" % [g["kind"], i, map0, sw])
				await _reach(f, {"kind": "trigger", "i": sw, "why": "switch", "switch": true})
				_reaching = g
				if not is_instance_valid(f) or _field() != f or f.map == null or f.map.id != map0:
					break
				_path = []
				still = 0
				armed = f.field.last_trigger != i
				continue
		if d < 0:
			no_path = true
			break
		# fast play runs several field ticks a frame: near a trigger, one tick a frame, so a held
		# arrow stops where the path says (B51's arrival is a cell under the door back)
		_hold(d)
		if _trace and frames % 50 == 0:
			_say("  walk %s %d: at %s layer %d dir %d" % [g["kind"], i, str(Vector2i(lead.x, lead.y)), lead.layer, d])
			var near := []
			for j in range(1, f.events.n_actors):
				var a = f.field.act[j]
				if absi(a.x - lead.x) < 8 and absi(a.y - lead.y) < 8:
					near.append("%d:%d,%d w%d h%d t%d f%x v%x l%d" % [j, a.x, a.y, a.w, a.h, a.type, a.flags, a.visible, a.layer])
			_say("    near " + " ".join(near))
			_say("    path %s talks %d lead h %d w %d" % [str(_path.slice(0, 6)), f.events.talks, lead.h, lead.w])
			var at := []
			for yy in range(lead.y - 1, lead.y + 3):
				var r2 := []
				for xx in range(lead.x - 2, lead.x + 4):
					r2.append("%04x" % f.field.attr_at(xx, yy))
				at.append(" ".join(r2))
			_say("    attrs from (%d,%d): %s; lead layer %d flags %x w2 %d h2 %d" % [lead.x - 2, lead.y - 1, " | ".join(at),
				lead.layer, lead.flags, f.field.w2, f.field.h2])
		await _frames(1)
		frames += 1
		var pos := Vector2i(lead.x, lead.y)
		trail.append("%d,%d%s" % [pos.x, pos.y, "^>v<"[d]])
		if trail.size() > 12:
			trail.pop_front()
		if pos == last:
			still += 1
		else:
			still = 0
			last = pos
			visits[pos] = int(visits.get(pos, 0)) + 1
			if visits[pos] > 8:
				# back and forth (someone moving in the way): a pause, then a new plan
				_hold(-1)
				await _frames(60)
				visits = {}
				_path = []
		if still > 400:
			break
	_hold(-1)
	_slow(false)
	if not is_instance_valid(f) or _field() != f:
		return
	var key: String = g.get("key", "")
	var what := ""
	if f.map.id != map0:
		what = "map %s -> %s" % [map0, f.map.id]
		if g["kind"] == "trigger" and arr0 >= 0 and arr0 != i:
			_join_parts(map0, arr0, i)
		if g["kind"] != "trigger" or _links.get("%s/%d" % [map0, i], f.map.id) != f.map.id or true:
			what += " (last steps %s)" % " ".join(trail)
		if g["kind"] == "trigger":
			_counts["doors"] += 1
	elif f.events.talks != talks0:
		what = "talked"
		_counts["talks"] += 1
	elif _counts["battles"] != battles0:
		what = "fought"
	elif fired:
		what = "fired"
	elif no_path:
		what = "NO PATH from %s" % str(Vector2i(f.field.act[0].x, f.field.act[0].y))
		if _trace and g["kind"] == "actor":
			var ta = f.field.act[i]
			what += " to (%d,%d) layer %d w %d h %d" % [ta.x, ta.y, ta.layer, ta.w, ta.h]
		if g["kind"] == "trigger" and not FileAccess.file_exists(_out.path_join("attrs_%s.txt" % f.map.id)):
			if _out != "":
				# the whole map's attribute words, for an offline look
				var fa := FileAccess.open(_out.path_join("attrs_%s.txt" % f.map.id), FileAccess.WRITE)
				for yy in 2 * f.map.height + 1:
					var r3 := PackedStringArray()
					for xx in 2 * f.map.width:
						r3.append("%04x" % f.field.attr_at(xx, yy))
					fa.store_line(" ".join(r3))
				fa.close()
		if str(g["why"]).begins_with("walkthrough"):
			var ld = f.field.act[0]
			var at := []
			for yy in range(ld.y - 2, ld.y + 3):
				var r2 := []
				for xx in range(ld.x - 3, ld.x + 5):
					r2.append("%04x" % f.field.attr_at(xx, yy))
				at.append(" ".join(r2))
			_say("  attrs from (%d,%d): %s; layer %d flags %x, last trigger %d" % [ld.x - 3, ld.y - 2, " | ".join(at),
				ld.layer, ld.flags, f.field.last_trigger])
	else:
		what = "a script ran" if frames < GIVE_UP and still <= 400 else "GAVE UP"
	if no_path and key != "":
		_skipped[key] = true
	if g["why"] == "talk" and not no_path:
		_talked["%s/%d" % [key, _var4()]] = true
	elif g["why"] == "fight" and not no_path:
		_fought["%s/%d" % [key, _var4()]] = true
	if what == "GAVE UP":
		var ld = f.field.act[0]
		_say("  gave up at %s layer %d facing %d, frames %d still %d, goal %s" % [str(Vector2i(ld.x, ld.y)),
			ld.layer, ld.facing, frames, still, str(f.map.triggers[i]) if g["kind"] == "trigger" else
			str(Vector2i(f.field.act[i].x, f.field.act[i].y))])
		_counts["gave_up"] += 1
		if key != "":
			_skipped[key] = true
	if g["why"] == "chest":
		var ck := "%s/%d" % [str(g.get("key", "")), _var4()]
		_chest_tries[ck] = int(_chest_tries.get(ck, 0)) + 1
	if g["why"] == "chest" and what != "GAVE UP" and not no_path:
		_counts["chests"] += 1
	if f.map.id != map0 and g["kind"] == "trigger" and int(f.get_meta("defeats", 0)) == defeats0:
		# (not across a battle lost: the save restored is not where the door leads; C5B's t1, event
		# battle 3's door, was taken for a way to C10 and the next shopping trip walked into it)
		_links["%s/%d" % [map0, i]] = f.map.id
		# (at the milestone it was crossed at: I30's t4 at 820 arrived on A0R at 830, and shopping
		# trips at 830 took it for the way to A0R, s138)
		_links_now["%s/%d" % [map0, i]] = [f.map.id, var40]
		_last_door = [map0, i]
	elif is_instance_valid(f) and _field() == f and f.map != null and f.map.id == map0:
		var ld = f.field.act[0]
		if absi(ld.x - seen.x) + absi(ld.y - seen.y) > 4:
			jumped = true
		if jumped:
			# an inner door or a script's warp: the party is somewhere else on the map, where the
			# trigger it stands on is (the door's arrival)
			var came_on := _arrived_on
			_arrived_on = -1
			for k in f.map.triggers.size():
				if _dest(f.map.triggers[k]) != "" and _on_trigger(f.map.triggers[k], ld.x, ld.y):
					_arrived_on = k
			if _arrived_on < 0:
				_probed = ""
				_probe(f)   # set down off the doors (C20: on the other elevator's spot): the part by its doors
			# (fired, or the last trigger: the spot's arrival can be the last fired, I20's t5 put the
			# party on t7 and was never learnt, the trips back from the shops failed, s145)
			if g["kind"] == "trigger" and _dest(f.map.triggers[i]) == "" and _arrived_on >= 0 and came_on >= 0 \
					and _arrived_on != came_on and not SHOPS.has(map0) and (f.field.last_trigger == i or fired):
				# a scripted spot's warp (C20's elevators): a way between the map's parts for the
				# planner, from the part the party used it from
				_warps["%s/%d/%d" % [map0, came_on, i]] = _arrived_on
				if _trace:
					_say("  warp learnt: %s t%d from t%d -> t%d" % [map0, i, came_on, _arrived_on])
				# set down by another spot (C20: t8 -> t7, the party placed beside it): the nearest
				# within a few steps is taken as the way back
				var near_k := -1
				var near_d := 5
				for k in f.map.triggers.size():
					var tk: Dictionary = f.map.triggers[k]
					if k == i or _dest(tk) != "" or not (int(tk["flags"]) & 0x80):
						continue
					var dx := maxi(0, maxi(int(tk["x"]) - ld.x, ld.x - (int(tk["x"]) + int(tk["w"]) - 1)))
					var dy := maxi(0, maxi(int(tk["y"]) - ld.y, ld.y - (int(tk["y"]) + int(tk["h"]) - 1)))
					if dx + dy < near_d:
						near_d = dx + dy
						near_k = k
				if near_k >= 0 and not _warps.has("%s/%d/%d" % [map0, _arrived_on, near_k]):
					_warps["%s/%d/%d" % [map0, _arrived_on, near_k]] = came_on
			_probed = ""
		elif g["kind"] == "trigger" and fired and (int(f.map.triggers[i]["flags"]) & 0x80):
			# a script door that did not move the party (B20's elevators without the Inner ID)
			_dead["%s/%d/%d" % [map0, i, _var4()]] = true
		elif g["kind"] == "trigger" and fired:
			# a door that fired three times without taking the party anywhere (AK2's t1: a ride
			# back the money left does not pay for) is not a way any more
			var sk := "%s/%d/%d" % [map0, i, _var4()]
			_still[sk] = int(_still.get(sk, 0)) + 1
			if int(_still[sk]) >= 3:
				_dead[sk] = true
	if str(g["why"]).begins_with("walkthrough") and _field() == f and f.map != null:
		_backs = 0
		_back_looks = 0
		_walk_map = f.map.id
		_walk_var4 = _var4()
	_last_what = what
	_say("%s %s %d on %s: %s" % [g["why"], g["kind"], i, map0, what])
	if str(g["why"]).begins_with("walkthrough") and not no_path and what != "GAVE UP":
		_aim = []
		_aim_tries = 0
	if str(g["why"]).begins_with("walkthrough") and no_path and g["kind"] == "trigger" and _aim_tries < 24 \
			and is_instance_valid(f) and _field() == f and f.map.id == map0:
		# in another part of the map (C51's t7: by C1B and back, then its inner doors): round by
		# the map graph
		_probe(f)
		var h := _hops(map0, [], _arrived_on, i, map0)
		# the same round twice and back where it started: the map graph guesses (a link's arrival
		# not known is taken for anywhere); the spots then, the lifts among them (H51's t5 -> H5X
		# -> t4 back to the same corner, eight times, s128)
		var rk := "%s/%d/%d/%d" % [map0, i, _var4(), int(h[1]) if not h.is_empty() else -1]
		if not h.is_empty():
			_round_used[rk] = int(_round_used.get(rk, 0)) + 1
			if int(_round_used[rk]) > 2:
				h = []
		if not h.is_empty():
			_aim = [map0, i]
			_aim_tries += 1
			_step = _cur_step   # the step again from there
			_say("walkthrough's t%d not in this part of %s: round by t%d (%d doors)" % [i, map0, int(h[1]), int(h[2])])
			await _reach(f, {"kind": "trigger", "i": int(h[1]), "why": "round (to %s t%d)" % [map0, i]})
			return
		var sp := _free_spot(f, true)
		if sp < 0:
			# none left in this part: a warp learnt here to another part, for its spots (F20 at 530:
			# t7 down to the lower part, where t14 warps to the north-west, t16's part)
			var used: Dictionary = _walk_spots.get_or_add(_var4(), {})
			var reg := _region_of(map0, _arrived_on)
			for wk: String in _warps:
				var w := wk.split("/")
				# (three times each: a walk can carry the party back over the warp's pair, s100)
				if w[0] == map0 and int(used.get("warp " + wk, 0)) < 3 \
						and (int(w[1]) == _arrived_on or reg.has(int(w[1]))):
					used["warp " + wk] = int(used.get("warp " + wk, 0)) + 1
					sp = int(w[2])
					break
		if sp >= 0:
			# no known way: this part's scripted spots, as a player tries an elevator (F20 at 530:
			# from t3's corner to t16 by the warp pair t6 / t7)
			_aim_tries += 1
			_step = _cur_step
			_say("walkthrough's t%d: no known way in %s, its spot t%d first" % [i, map0, sp])
			await _reach(f, {"kind": "trigger", "i": sp, "why": "round (spot)"})
			if _last_what.begins_with("fought"):
				# a random battle on the way is not a try (H51: battles every few steps used up the
				# lift's three tries and the 24 of the step, s130)
				_aim_tries -= 1
				var tried: Dictionary = _errand.get_or_add("warp_tried", {}) if not _errand.is_empty() \
					else _walk_spots.get_or_add(_var4(), {})
				var tk := "%s/%d" % [map0, sp]
				if int(tried.get(tk, 0)) > 0:
					tried[tk] = int(tried[tk]) - 1
			return
	if str(g["why"]).begins_with("walkthrough") and (what == "GAVE UP" or no_path):
		_say("FAIL the walkthrough's %s could not be done" % g["why"])
		_done = true


## Until the field is free again (a script, a talk, a battle, a map change).
func _settle(f: Node) -> void:
	var n := 0
	while n < 600000:
		await _frames(1)
		n += 1
		var p: Dictionary = BotView.point
		if not p.is_empty():
			await _answer(p)
			n = 0
			continue
		var g := _field()
		if g == null:
			if _screen_name() == "title":
				return
			continue
		if g._battle != null and not _in_battle:
			_in_battle = true
			if _trace:
				_say("  battle at %s, last trigger %d pending %d" % [str(Vector2i(g.field.act[0].x, g.field.act[0].y)),
					g.field.last_trigger, g.field.pending])
			_counts["battles"] += 1
			_battle_start = g.get_meta("defeats", 0)
			_hp_start = {}
			_turn_hp = {}
			_foe_best = 1 << 30
			_foe_still = 0
			for c: int in g.state.party_ids():
				if c >= 0 and c < 8:
					_hp_start[c] = g.state.le16(GameState.OFF_CHARS + 40 * c + 14)
		if g._battle == null and _in_battle:
			_in_battle = false
			_say("battle over on %s: HP %s lv %s money %d" % [g.map.id if g.map else "-", str(_hp(g)), str(_levels(g)),
				g.state.money()])
			if g.map:
				var bk := "%s/%d" % [g.map.id, _var4()]
				_battles_on[bk] = int(_battles_on.get(bk, 0)) + 1
			_fleeing = false
			if g.map and int(g.get_meta("defeats", 0)) <= _battle_start:
				# the most HP a member lost in one battle here: the field heal keeps more than that
				for c: int in _hp_start:
					var lost_hp: int = int(_hp_start[c]) - g.state.le16(GameState.OFF_CHARS + 40 * c + 14)
					if lost_hp > int(_fight_loss.get(g.map.id, 0)):
						_fight_loss[g.map.id] = lost_hp
			if int(g.get_meta("defeats", 0)) > _battle_start:
				# lost: the game restored its checkpoint (the story may stay where it is)
				_restored = true
			if _trace:
				_say("  after the battle at %s, last trigger %d pending %d" % [str(Vector2i(g.field.act[0].x,
					g.field.act[0].y)), g.field.last_trigger, g.field.pending])
		if _free(g):
			# free for a few frames in a row (the tail of a warp's fade, a field tick to run)
			var ok := true
			for k in 8:
				await _frames(1)
				if _field() != g or not _free(g):
					ok = false
					break
			if ok:
				return


var _in_battle := false
var _battle_start := 0
var _restored := false
var _fleeing := false
var _want_save := false   # progress (training) to keep: save at the next save point   # a battle lost, the checkpoint restored: handled on the field


## The next arrow toward the goal (0 up 1 right 2 down 3 left), -1 without a path, -2 when the
## leader stands on the goal (a trigger that has not fired).
var _reach_size := 0   # the most cells the last plan's passes reached (boxed in when tiny)


func _plan(f: Node, g: Dictionary) -> int:
	_reach_size = 0
	var d := _plan_pass(f, g, true)
	if d == -1:
		d = _plan_pass(f, g, false)
	if d == -1 and not _walls.get("%s/%d" % [f.map.id, _var4()], {}).is_empty():
		# the walls shut every way: through them (a talk on the way, as before)
		_no_walls = true
		d = _plan_pass(f, g, true)
		if d == -1:
			d = _plan_pass(f, g, false)
		_no_walls = false
	if d == -1 and g["kind"] == "trigger" and (_dest(f.map.triggers[int(g["i"])]) != "" \
			or str(g["why"]).begins_with("walkthrough") or str(g["why"]).begins_with("round")):
		# a closed automatic door (B51 -> B2B): its opener, a scripted spot beside it, first
		# (a scripted door too: E50's t1, the gate t2 in front of it opens, t3 behind closes it;
		# once closed the walkthrough's door had no path, s121)
		var op := _opener(f, int(g["i"]))
		if op >= 0:
			var lead = f.field.act[0]
			if _on_trigger(f.map.triggers[op], lead.x, lead.y):
				return -3 if _opened.get("%s/%d" % [f.map.id, op], 0) < 3 else -1
			var og := {"kind": "trigger", "i": op, "why": g["why"]}
			d = _plan_pass(f, og, false)
			if d == -1:
				# (through the walls too: C00 at 530, two people walled beside t3, the opener)
				_no_walls = true
				d = _plan_pass(f, og, true)
				if d == -1:
					d = _plan_pass(f, og, false)
				_no_walls = false
	if d == -1 and g["kind"] == "trigger":
		# another part of the map: through one of its inner doors (a door to the same map, B20 t4 / t5)
		# not crossed yet this visit (the one stood on, and its pair, count as crossed)
		# then its script doors ("---": the script picks the place, B20's elevators t6 / t7)
		var lead = f.field.act[0]
		var inner := []
		var scripted := []
		var spots := []
		for j in f.map.triggers.size():
			var t: Dictionary = f.map.triggers[j]
			if _dest(t) == "" and (int(t["flags"]) & 0x80) and not _dead.has("%s/%d/%d" % [f.map.id, j, _var4()]):
				spots.append(j)
				if _on_trigger(t, lead.x, lead.y):
					_inner_used[j] = true
			if _dest(t) == f.map.id and not (int(t["flags"]) & 0x80):
				inner.append(j)
				if _on_trigger(t, lead.x, lead.y):
					_inner_used[j] = true
					_inner_used[(int(t["flags"]) & 0xff) - 1] = true
			elif _dest(t) == "---":
				scripted.append(j)
				if _on_trigger(t, lead.x, lead.y):
					_inner_used[j] = true
		if g["why"] != "probe":
			inner.append_array(scripted)   # (they may refuse: an ID the party has not got)
			# the known parts of the map first: the inner door on the way to the part that has
			# the goal (C51: t7 is in a closed room, t5 -> t6 leads there, t1 -> t2 does not)
			var via := _inner_route(f, int(g["i"])) if g["kind"] == "trigger" else -1
			if via >= 0:
				inner.erase(via)
				inner.push_front(via)
			# last, for the walkthrough's own walks: the scripted spots, as a player tries an
			# elevator (C20's t7 / t8 warp between its two halls); one that does nothing is dead
			if str(g["why"]).begins_with("walkthrough") or str(g["why"]).begins_with("round"):
				inner.append_array(spots)
		for j: int in inner:
			if j != int(g["i"]) and not _inner_used.has(j):
				d = _plan_pass(f, {"kind": "trigger", "i": j, "why": g["why"]}, false)
				if d >= 0:
					break
	return d


var _inner_used := {}   # this map's inner doors crossed this visit
var _aim := []   # [map, trigger]: the walkthrough's door, in another part of its map
var _aim_tries := 0


## The first inner door on the way from this part of the map to the part that has trigger k (a
## breadth-first search over the parts known, by the inner doors' arrivals), else to the nearest
## part not known yet, else -1.
func _inner_route(f: Node, k: int) -> int:
	var m: String = f.map.id
	var prev := {_arrived_on: -1}   # arrival -> [arrival before, door]
	var q := [_arrived_on]
	var unknown := -1
	while not q.is_empty():
		var a: int = q.pop_front()
		var r := _region_of(m, a)
		if a != _arrived_on and (r.has(k) or (r.is_empty() and unknown < 0)):
			var b := a
			while (prev[b] as Array)[0] != _arrived_on:
				b = (prev[b] as Array)[0]
			if r.has(k):
				return (prev[b] as Array)[1]
			unknown = (prev[b] as Array)[1]
		if r.is_empty() and a != _arrived_on:
			continue
		for e: Array in _edges(m, a):
			if e[1] == m and int(e[2]) >= 0 and not prev.has(int(e[2])) and not _inner_used.has(int(e[0])):
				prev[int(e[2])] = [a, int(e[0])]
				q.append(int(e[2]))
	return unknown
var _opened := {}   # "map/opener" -> times waited on it


## The scripted spot (a trigger without a destination) nearest to door k, within 8 cells (B2B: 6).
func _opener(f: Node, k: int) -> int:
	var t: Dictionary = f.map.triggers[k]
	var best := -1
	var bd := 9
	for j in f.map.triggers.size():
		var o: Dictionary = f.map.triggers[j]
		if j == k or _dest(o) != "":
			continue
		var dx: int = maxi(0, maxi(int(o["x"]) - (int(t["x"]) + int(t["w"])), int(t["x"]) - (int(o["x"]) + int(o["w"]))))
		var dy: int = maxi(0, maxi(int(o["y"]) - (int(t["y"]) + int(t["h"])), int(t["y"]) - (int(o["y"]) + int(o["h"]))))
		if dx + dy < bd:
			bd = dx + dy
			best = j
	return best


func _plan_pass(f: Node, g: Dictionary, orient: bool) -> int:
	var fl = f.field
	var map = f.map
	var lead = fl.act[0]
	var start := Vector3i(lead.x, lead.y, lead.layer & 1)
	var tgt = null
	var tr: Dictionary = {}
	if g["kind"] == "actor":
		tgt = fl.act[int(g["i"])]
	elif g["kind"] == "cell":
		if Vector2i(lead.x, lead.y) == Vector2i(int(g["x"]), int(g["y"])):
			return -4
	else:
		tr = map.triggers[int(g["i"])]
		if _on_trigger(tr, lead.x, lead.y):
			return -2
	# other people stand in the way: their tiles block (walking into one would talk to it)
	var blocked := {}
	for j in range(3, f.events.n_actors):
		var a = fl.act[j]
		# who collides (f_7763a): active, shown, on the leader's layer
		if a == tgt or not (a.flags & 0x80) or a.visible != 0x80 or (a.layer & 1) != (lead.layer & 1):
			continue
		# the leader positions whose footprint (x, x + 1; its rows up from y) meets the actor's
		# (x .. x + w - 1; rows y - h + 1 .. y)
		var lh := 1   # the leader's height in its moves (f_79b3a sets it to 1 every step)
		for bx in range(a.x - 1, a.x + maxi(1, a.w)):
			for by in range(a.y - maxi(1, a.h) + 1, a.y + lh):
				blocked[Vector2i(bx, by)] = true
	# exploring never walks over a door or a scripted spot (it would move the story or the map):
	# only the walkthrough's own walks may
	var story: bool = str(g["why"]).begins_with("walkthrough") or str(g["why"]).begins_with("back")
	if _trace and _dumped != map.id + str(g["i"]):
		_dumped = map.id + str(g["i"])
		var lines := []
		for y in range(maxi(0, lead.y - 10), mini(2 * map.height, lead.y + 50)):
			var row := "%3d " % y
			for x in range(maxi(0, lead.x - 40), mini(2 * map.width, lead.x + 40)):
				var ch := "."
				if fl.attr_at(x, y) & 4:
					ch = "#"
				if blocked.has(Vector2i(x, y)):
					ch = "p" if ch == "." else "P"
				if Vector2i(x, y) == Vector2i(lead.x, lead.y):
					ch = "@"
				if tr.size() and _on_trigger(tr, x, y):
					ch = "T"
				row += ch
			lines.append(row)
		_say("  map:\n%s" % "\n".join(lines))
	# the passes: round the people and off other triggers; then (the walkthrough's walks) over
	# other triggers; then through the people (a talk on the way)
	# (not on the way to a person: it may be one of them; nor when they shut every way)
	var wall := {}
	var acts_w: Array = f.events.entries.get("actors", [])
	if g["kind"] != "actor" and not str(g["why"]).ends_with("probe"):
		for j: int in _walls.get("%s/%d" % [map.id, _var4()], {}):
			# (when the walls shut every way, only the people with nothing to say stay walls: one
			# with a talk may open it, C20's actor 17 at 530 walks off the door, "Follow me")
			var mute: bool = j - 3 >= acts_w.size() or int(acts_w[j - 3]["talk"]) == 0
			if j < f.events.n_actors and (not _no_walls or mute):
				var wa = fl.act[j]
				if (wa.flags & 0x80) and wa.visible == 0x80 and (wa.layer & 1) == (lead.layer & 1):
					for bx in range(wa.x - 1, wa.x + maxi(1, wa.w)):
						for by in range(wa.y - maxi(1, wa.h) + 1, wa.y + 1):
							wall[Vector2i(bx, by)] = true
	var people := blocked
	# first pass: a cell clear of the doors not walked to (the game's corner slide, f_7a0xx, can
	# carry a held step onto one, and a door crossed along its strip lands inside a wall on the
	# other side, C5B t0 <-> C50 t1, with no way out but back)
	var margin := {}
	for t: Dictionary in map.triggers:
		if t == tr or _dest(t) == "" or int(t["flags"]) & 0x80:
			continue
		for bx in range(int(t["x"]) - 2, int(t["x"]) + int(t["w"]) + 2):
			for by in range(int(t["y"]) - 1, int(t["y"]) + int(t["h"]) + 2):
				margin[Vector2i(bx, by)] = true
	margin.erase(Vector2i(start.x, start.y))
	for pass_i in 5:
		var clear: bool = pass_i == 0
		var pass_n: int = maxi(0, pass_i - 1)
		# exploring: round the people, then through them, off every trigger; then over the
		# triggers that are not doors (an automatic door's open / close spots, B51)
		var avoid_triggers: bool = pass_n == 0 or (pass_n == 2 and story) or (pass_n == 1 and not story)
		var doors_only: bool = not story and pass_n >= 2
		blocked = people if pass_n == 0 or (pass_n == 1 and story) or (pass_n == 2 and not story) else wall
		var prev := {start: null}
		var q: Array[Vector3i] = [start]
		var head := 0
		while head < q.size():
			var c: Vector3i = q[head]
			head += 1
			for d in 4:
				var nx: int = c.x + DIRS[d].x
				var ny: int = c.y + DIRS[d].y
				var hit := false
				if g["kind"] == "cell":
					hit = nx == int(g["x"]) and ny == int(g["y"])
				elif tgt != null:
					var tw: int = maxi(1, tgt.w)
					var th: int = maxi(1, tgt.h)
					hit = c.z == (tgt.layer & 1) and nx + 1 >= tgt.x and nx <= tgt.x + tw - 1 \
						and ny >= tgt.y - th + 1 and ny <= tgt.y
				else:
					hit = _on_trigger(tr, nx, ny)
					# a door is walked into across its long side, as a player goes through it: the
					# arrival on the other side is placed by the leader's facing (f_7a100), and
					# from a strip's end it can be inside a wall (BK2 -> B20)
					if hit and orient and _dest(tr) != "":
						var across: bool = (d % 2 == 0) if int(tr["w"]) >= int(tr["h"]) else (d % 2 == 1)
						if not across:
							continue
				if hit:
					var k: Vector3i = c
					var first := d
					var steps := [[Vector2i(c.x, c.y), d]]
					while prev[k] != null:
						first = prev[k][1]
						var pk: Vector3i = prev[k][0]
						steps.push_front([Vector2i(pk.x, pk.y), prev[k][1]])
						k = pk
					_path = steps
					return first
				if nx < 0 or ny < 0 or nx + 1 >= 2 * map.width or ny >= 2 * map.height:
					continue
				if fl.attr_at(nx, ny) & (4 << (8 * c.z)) or fl.attr_at(nx + 1, ny) & (4 << (8 * c.z)):
					continue
				if blocked.has(Vector2i(nx, ny)) or (clear and margin.has(Vector2i(nx, ny))):
					continue
				var cd := _conveyor_dir(fl, nx, ny)
				if cd >= 0 and d == (cd + 2) % 4:
					continue   # against a conveyor (an escalator): it carries the leader back
				var node := Vector3i(nx, ny, StoryRoute._layer_at(fl, nx, ny, c.z))
				var door: Dictionary = StoryRoute._door_at(map, nx, ny)
				if not door.is_empty():
					if _dest(door) != map.id:
						continue   # another map's door: not this way
					var dt: Dictionary = map.triggers[(int(door["flags"]) & 0xff) - 1]
					var p: Vector2i = [Vector2i(dt["x"], int(dt["y"]) - 1), Vector2i(int(dt["x"]) + int(dt["w"]) + 1, dt["y"]),
						Vector2i(dt["x"], int(dt["y"]) + int(dt["h"]) + 1), Vector2i(int(dt["x"]) - 2, dt["y"])][d]
					# the arrival beside the other door, by the facing (f_7a100): not into a wall
					if p.x < 0 or p.y < 0 or fl.attr_at(p.x, p.y) & 4 or fl.attr_at(p.x + 1, p.y) & 4:
						continue
					node = Vector3i(p.x, p.y, 0)
				elif avoid_triggers and _any_trigger(map, nx, ny, tr):
					continue   # another trigger: its script is not the walkthrough's now
				elif doors_only and _any_door(map, nx, ny) and not _dead_door_at(map, nx, ny):
					continue
				if prev.has(node):
					continue
				prev[node] = [c, d]
				q.append(node)
		_reach_size = maxi(_reach_size, prev.size())
		if _trace and ((pass_n == 0 and _dumped_flood != _dumped) or (pass_n == 3 and not orient and _dumped_flood != _dumped + "/3")):
			_dumped_flood = _dumped + ("/3" if pass_n == 3 else "")
			var seen := {}
			for k3: Vector3i in prev:
				seen[Vector2i(k3.x, k3.y)] = k3.z
			var lines := []
			for y in range(maxi(0, lead.y - 10), mini(2 * map.height, lead.y + 50)):
				var row := "%3d " % y
				for x in range(maxi(0, lead.x - 40), mini(2 * map.width, lead.x + 40)):
					var ch := "#" if fl.attr_at(x, y) & 4 else "."
					if seen.has(Vector2i(x, y)):
						ch = "o" if seen[Vector2i(x, y)] == 0 else "1"
					if blocked.has(Vector2i(x, y)):
						ch = "p"
					if tr.size() and _on_trigger(tr, x, y):
						ch = "T"
					row += ch
				lines.append(row)
			_say("  reached (pass %d):\n%s" % [pass_n, "\n".join(lines)])
	return -1


## The direction (0 up 1 right 2 down 3 left) a conveyor tile under the footprint at (x, y) moves
## the party (f_76440: attr & $C000 = $8000, direction (attr & $3800) >> 11 of 8), or -1.
static func _conveyor_dir(fl, x: int, y: int) -> int:
	var at := 0
	for k in 2:
		at = fl.attr_at(x + k, y)
		if at & 0xf800:
			break
	if (at & 0xc000) != 0x8000:
		return -1
	var d8: int = (at & 0x3800) >> 11
	return d8 / 2 if d8 % 2 == 0 else -1


func lead_x(f: Node) -> int:
	return f.field.act[0].x


## A trigger of this map that leads to map `to`: a direct door's destination, or a door the bot
## went through before; -1 if none is known.
## The way between maps over the doors: from map `from` (arrived on trigger `arr`), the nearest of
## `targets` as [map, first trigger, hops], or [] when none is reachable. Edges: the maps' direct
## doors and the doors the bot went through (script warps), with the way back of each arrival; a door
## found out of reach from an arrival (B20 from B54: the elevators' side) is not taken from there.
## With want >= 0: to the part of map want_map that has trigger want (another part than the one
## the party is in), the parts known first, then one not known yet (loose).
func _hops(from: String, targets: Array, arr := -1, want := -1, want_map := "", loose := false) -> Array:
	var s0 := "%s/%d" % [from, arr]
	var prev := {s0: [-1, ""]}
	var q := [[from, arr]]
	var d := {s0: 0}
	while not q.is_empty():
		var cur: Array = q.pop_front()
		var m: String = cur[0]
		var sk := "%s/%d" % [m, cur[1]]
		var goal := targets.has(m) and m != from
		if want >= 0:
			var r := _region_of(m, int(cur[1]))
			goal = m == want_map and sk != s0 and (r.has(want) or (loose and r.is_empty()))
		if goal:
			var at := sk
			while str(prev[at][1]) != s0:
				at = prev[at][1]
			return [m, int(prev[at][0]), int(d[sk])]
		for e in _edges(m, int(cur[1])):
			var nk := "%s/%d" % [e[1], e[2]]
			if not prev.has(nk):
				prev[nk] = [e[0], sk]
				d[nk] = int(d[sk]) + 1
				q.append([e[1], e[2]])
	if want >= 0 and not loose:
		return _hops(from, targets, arr, want, want_map, true)
	return []


## The parts of each map seen so far: map -> [{trigger: true}, ...], the doors the party could walk
## to from one place (a flood of the field, no door crossed); B20 from B54 is the elevators' side.
var _regions := {}


## The walkable cell farthest from the leader on its part of the map, off every trigger (a
## training walk's turning point), or (-1, -1).
func _far_cell(f: Node) -> Vector2i:
	var fl = f.field
	var map = f.map
	var lead = fl.act[0]
	var start := Vector3i(lead.x, lead.y, lead.layer & 1)
	var prev := {start: true}
	var q: Array[Vector3i] = [start]
	var head := 0
	while head < q.size() and q.size() < 40000:
		var c: Vector3i = q[head]
		head += 1
		for d in 4:
			var nx: int = c.x + DIRS[d].x
			var ny: int = c.y + DIRS[d].y
			if nx < 0 or ny < 0 or nx + 1 >= 2 * map.width or ny >= 2 * map.height:
				continue
			if fl.attr_at(nx, ny) & (4 << (8 * c.z)) or fl.attr_at(nx + 1, ny) & (4 << (8 * c.z)):
				continue
			if _any_trigger(map, nx, ny, {}) or _any_trigger(map, nx + 1, ny, {}):
				continue
			var node := Vector3i(nx, ny, StoryRoute._layer_at(fl, nx, ny, c.z))
			if prev.has(node):
				continue
			prev[node] = true
			q.append(node)
	if q.size() < 30:
		return Vector2i(-1, -1)
	var last: Vector3i = q[q.size() - 1]
	return Vector2i(last.x, last.y)


var _explored := {}   # "map/trigger/var4": doors tried when no shop was known
var _round_used := {}   # "map/goal/var4/first door" -> rounds walked that way to a walkthrough door


## The nearest door (by the known graph) whose destination at this point of the story was never
## seen: [its map, its trigger, the trigger to walk to on this map], or [].
func _explore_door(f: Node) -> Array:
	var seen := {}
	var q := [[f.map.id, _arrived_on, -1]]
	var v4 := _var4()
	# never the walkthrough's own doors ahead (E50's t1 is event battle 6, the one trained for)
	var ahead := {}
	# (the step now and the one trained for only: a range of steps took in E50's t0, the way back)
	for k in [_step, int(_grind.get("step", -1))]:
		if k >= 0 and k < _route.size() and _route[k].begins_with("t") and _route[k].substr(1).is_valid_int():
			ahead["%s/%s" % [_walk_map, _route[k].substr(1)]] = true
	# this map's scripted triggers not tried yet first, as a player tries the spots (EK6's t0 is the
	# way to E20 at 660, a script's warp: not a door in the map data)
	for k in f.map.triggers.size():
		var sk0 := "%s/%d" % [f.map.id, k]
		if _dest(f.map.triggers[k]) == "" and not _links.has(sk0) and not ahead.has(sk0) and not SHOPS.has(f.map.id) \
				and not _explored.has("%s/%d" % [sk0, v4]) and not _dead.has("%s/%d" % [sk0, v4]) \
				and _plan_pass(f, {"kind": "trigger", "i": k, "why": "looking for the shops"}, false) >= 0:
			return [f.map.id, k, k]
	while not q.is_empty() and seen.size() < 400:
		var cur: Array = q.pop_front()
		var m: String = cur[0]
		var sk := "%s/%d" % [m, cur[1]]
		if seen.has(sk):
			continue
		seen[sk] = true
		if m != f.map.id and int(cur[2]) >= 0:
			# another map's scripted spots not tried at this point of the story: there first, to try
			# them on arrival (the way back from I10 at 830 is I20's spot t5; after a loss the search
			# saw doors only and tried I10's counter, s141)
			var mm = FieldMap.load_map(m)
			if mm != null:
				for k in mm.triggers.size():
					var sk2 := "%s/%d" % [m, k]
					if _dest(mm.triggers[k]) == "" and (int(mm.triggers[k]["flags"]) & 0x80) \
							and not _links.has(sk2) and not ahead.has(sk2) \
							and not _explored.has("%s/%d" % [sk2, v4]) and not _dead.has("%s/%d" % [sk2, v4]) \
							and not SHOPS.has(m):
						return [m, k, int(cur[2])]
		for e in _edges(m, int(cur[1])):
			var dk := "%s/%d" % [m, e[0]]
			var first: int = int(cur[2]) if int(cur[2]) >= 0 else int(e[0])
			var now: Array = _links_now.get(dk, [])
			if ahead.has(dk):
				continue   # (not through it either: E5B is behind it)
			if str(e[1]) != m and (now.is_empty() or int(now[1]) != v4) \
					and not _explored.has("%s/%d" % [dk, v4]):
				return [m, int(e[0]), first]
			var arr_n := int(e[2])
			if arr_n < 0:
				# a learnt link's arrival: the door there that led here (E31's t0 -> E3X: E3X's t1;
				# the part of the map a save was loaded in had no t0, nothing was left to try, s117)
				for k2: String in _links:
					if k2.begins_with(str(e[1]) + "/") and str(_links[k2]) == m:
						arr_n = k2.substr(str(e[1]).length() + 1).to_int()
						break
			q.append([str(e[1]), arr_n, first])   # (inner doors too: E31's parts)
	if _trace:
		_say("  door search saw %s" % str(seen.keys()))
	return []


## Door a walked to from the arrival b: one part of map m (I51's part from t2 was probed as
## t2 and t9 only, with its doors opening on arrival; walked from t1 to t2, and back from t2 the
## shops were out of reach: two members down and no pills, s143).
func _join_parts(m: String, a: int, b: int) -> void:
	var parts: Array = _regions.get(m, [])
	var r := {a: true, b: true}
	for old: Dictionary in parts.duplicate():
		if old.has(a) or old.has(b):
			r.merge(old)
			parts.erase(old)
	parts.append(r)
	_regions[m] = parts


func _region_of(m: String, arr: int) -> Dictionary:
	for r: Dictionary in _regions.get(m, []):
		if r.has(arr):
			return r
	return {}


## The doors out of map m from where the party arrived (trigger arr): all of them while that part of
## the map is not known yet.
func _edges(m: String, arr := -1) -> Array:
	var l := []
	var direct := {}
	var r := _region_of(m, arr)
	for e in _door_graph().get(m, []):
		direct[e[0]] = true
		var now: Array = _links_now.get("%s/%d" % [m, e[0]], [])
		if not now.is_empty() and int(now[1]) == _var4() and str(now[0]) != str(e[1]):
			if (r.is_empty() or r.has(e[0])) and not _dead.has("%s/%d/%d" % [m, e[0], _var4()]) \
					and not _still.has("%s/%d/%d" % [m, e[0], _var4()]):
				l.append([e[0], now[0], -1])
			continue
		if int(e[2]) == -2:
			if _dead.has("%s/%d/%d" % [m, e[0], _var4()]) or not (r.is_empty() or r.has(e[0])):
				continue
			l.append([e[0], m, -1])
		elif (r.is_empty() or r.has(e[0])) and not _dead.has("%s/%d/%d" % [m, e[0], _var4()]):
			l.append([e[0], e[1], e[2]])
	for k: String in _links:
		var t := k.substr(m.length() + 1).to_int()
		if k.begins_with(m + "/") and not direct.has(t) and (r.is_empty() or r.has(t)) \
				and not _dead.has("%s/%d" % [k, _var4()]) and not _still.has("%s/%d" % [k, _var4()]):
			l.append([t, _links[k], -1])
	if RIDES.has(m) and (r.is_empty() or r.has(1) or arr == 1) and not _dead.has("%s/1/%d" % [m, _var4()]):
		for st: String in RIDES:
			if st != m:
				l.append([1, st, 1])
	for k: String in _warps:
		var w := k.split("/")
		if w[0] == m and (r.is_empty() or r.has(int(w[1])) or int(w[1]) == arr):
			l.append([int(w[2]), m, int(_warps[k])])
	return l
var _walk_spots := {}
var _links_now := {}   # "map/trigger" -> [map, var4]: where a door led at this point of the story
var _crossed := ["", -1]   # the map and trigger a walk last fired, for a door crossed on the way   # var4 -> "map/trigger" scripted spots tried for the walkthrough
var _supply_hold := -1   # the step at which the party was last topped up, until that step is tried
var _supply_tries := {}   # "map/arrived/銀丹 held": walks to a supplier from there
var _foe_best := 1 << 30   # the lowest the foes' HP went in this battle
var _foe_still := 0   # party turns since it went lower
var _battles_on := {}   # "map/var4" -> battles fought there at that point of the story
var _fight_lost := {}   # "map/actor" -> the party's lowest level when it lost to that enemy
var _block_at := []   # [step, map, var4] of the block the run started from (the save till the bot's own)
var _back_looks := 0   # doors tried to find the way back to the walkthrough's map (reset on it)
var _still := {}   # "map/trigger/var4" -> times a door fired without moving the party
var _warps := {}   # "map/arrival/spot" -> the trigger a scripted spot's warp put the party on


## A shopping trip with no known way on: this part of the map's scripted spots, each once a trip,
## as a player tries an elevator (a warp is learnt as a way for the planner); -1 when none is left.
func _free_spot(f: Node, take := false) -> int:
	# (the walkthrough's own when no errand: an errand made here would send the party shopping)
	var tried: Dictionary = _errand.get_or_add("warp_tried", {}) if not _errand.is_empty() \
		else _walk_spots.get_or_add(_var4(), {})
	for j in f.map.triggers.size():
		var t: Dictionary = f.map.triggers[j]
		var key := "%s/%d" % [f.map.id, j]
		# (a script door with a map in the data too, unless where it leads is known: H1B's t0 says
		# H51, its script warps to t8 beside t9, the walkthrough's door, s124)
		# (each up to three times: a menu's answers go round, H51's lift t10 answered "Cancel" once
		# and was done with, s129)
		if not (int(t["flags"]) & 0x80) or (_dest(t) != "" and _links.has(key)) or int(tried.get(key, 0)) >= 3 \
				or _dead.has("%s/%d/%d" % [f.map.id, j, _var4()]):
			if _trace and (int(t["flags"]) & 0x80):
				_say("  spot t%d skipped: link %s tried %s dead %s" % [j, str(_links.get(key, "")), tried.get(key, 0),
					_dead.has("%s/%d/%d" % [f.map.id, j, _var4()])])
			continue
		# a warp already learnt is a way the planner has, not one to try (F20's t6, the way back up
		# t7's warp came from, before t14: s100)
		if _warps.keys().any(func(wk: String) -> bool: return wk.begins_with(f.map.id + "/") and wk.ends_with("/%d" % j)):
			continue
		var pd := _plan_pass(f, {"kind": "trigger", "i": j, "why": "probe"}, false)
		if pd < 0:
			# (past the people made walls too: they move; H1B's t0 behind the corridor's walker, s126)
			_no_walls = true
			pd = _plan_pass(f, {"kind": "trigger", "i": j, "why": "probe"}, false)
			_no_walls = false
		if pd < 0:
			# (not marked tried: from elsewhere it may be reached, H1B's t0 from t12's corner, s126)
			if _trace:
				_say("  spot t%d skipped: no path" % j)
			continue
		if take:
			tried[key] = int(tried.get(key, 0)) + 1
		return j
	return -1


## The doors out of this map the party cannot walk to from where it came in: marked once a visit.
func _probe(f: Node) -> void:
	var key := "%s/%d" % [f.map.id, _arrived_on]
	if _probed == key:
		return
	_probed = key
	var lead = f.field.act[0]
	var r := {}
	if _arrived_on >= 0:
		r[_arrived_on] = true
	for k in f.map.triggers.size():
		var t: Dictionary = f.map.triggers[k]
		# (a scripted trigger walked through as a door counts: E31's t0 back to E3X was in no part of
		# the map, and from E50 no shop was known, s115)
		# (a ride station's terminal t1 counts: AK2's ride was left out of the part from t0, and
		# shopping for pills at 800 bought a suit at A02 again and again, s136)
		if (_dest(t) == "" and not _links.has("%s/%d" % [f.map.id, k]) and not (RIDES.has(f.map.id) and k == 1)) \
				or (_noway.get(key, {}) as Dictionary).has(k):
			continue
		# (probes plan without the walls: people walked into split C00 in two, its door to F60
		# "unreachable")
		# (as the walks back to the walkthrough: over scripted spots, C00's t2 in the only passage
		# north, a story spot at 560 only)
		if _on_trigger(t, lead.x, lead.y) or _plan_pass(f, {"kind": "trigger", "i": k, "why": "back probe"}, false) >= 0:
			r[k] = true
		else:
			# a closed automatic door: reachable by its opener (C00's t3 opens the way to t1 at 530)
			var op := _opener(f, k)
			if op >= 0 and (_on_trigger(f.map.triggers[op], lead.x, lead.y) \
					or _plan_pass(f, {"kind": "trigger", "i": op, "why": "back probe"}, false) >= 0):
				r[k] = true
	# a switch set in a wall within reach: the doors it may open count (I51's t7 opens the shutter
	# to t2's part for the time on the map; probed shut from t0, I52 was out of reach, s146)
	var switch_in_reach := false
	for j in f.map.triggers.size():
		var o: Dictionary = f.map.triggers[j]
		if _dest(o) == "" and (int(o["flags"]) & 0x80) and (f.field.attr_at(int(o["x"]), int(o["y"])) & 4) \
				and _plan_pass(f, {"kind": "trigger", "i": j, "why": "back probe"}, false) >= 0:
			switch_in_reach = true
			break
	if switch_in_reach:
		for k in f.map.triggers.size():
			if _dest(f.map.triggers[k]) != "" and not r.has(k) and not (_noway.get(key, {}) as Dictionary).has(k):
				r[k] = true
	# one part of the map: the parts known before that share a door with it are the same
	var parts: Array = _regions.get(f.map.id, [])
	for old: Dictionary in parts.duplicate():
		for k in r:
			if old.has(k):
				r.merge(old)
				parts.erase(old)
				break
	parts.append(r)
	_regions[f.map.id] = parts
	_path = []
	if _arrived_on < 0 and not r.is_empty():
		_arrived_on = int(r.keys()[0])   # (a block loaded, a warp beside a trigger) the part by one of its doors
		_probed = "%s/%d" % [f.map.id, _arrived_on]
	if _trace:
		_say("  part of %s from t%d: doors %s" % [f.map.id, _arrived_on, str(r.keys())])


var _probed := ""
var _near_checked := ""
var _ammo_checked := ""
var _unfit_checked := ""
var _pills_trip_money := -1   # the money when a trip for pills set out (A02 sells none: not again for nothing)


## Some door known leads into map m (A0M: only a script brings the party there).
func _returnable(m: String) -> bool:
	for id: String in _door_graph():
		if id == m:
			continue
		for e: Array in _door_graph()[id]:
			if e[1] == m:
				return true
	for k: String in _links:
		if _links[k] == m and not k.begins_with(m + "/"):
			return true
	return false


## Weapon w's ammunition: [item code, rounds a single shot takes], or [] for a weapon without.
func _gun(w: int) -> Array:
	var tb: Dictionary = SYS.tables()
	var d: int = tb["weapons"][w]["data_offset"] if w and w < tb["weapons"].size() else 0
	if not d or not SYS._raw(d + 5) & 15:
		return []
	return [(SYS._raw(d + 5) & 15) + 0x11, maxi(1, SYS._raw(d + 7) if SYS._raw(d + 7) else SYS._raw(d + 6))]


## Some member of the party can still attack or cast: a weapon without ammunition, rounds for a
## shot, or a spell it can pay for (the flee rule's test: away only when nobody can fight).
func _party_can_fight(f: Node, b: Dictionary) -> bool:
	var party: Array = SYS.party(f.state)
	for i in party.size():
		var c: int = party[i]
		if c < 0 or c > 7 or BM.br_get16(b, i, BM.R.HP) <= 0:
			continue
		var g := _gun(f.state.block[SYS.char_off(c) + SYS.C_WEAPON])
		if f.state.block[SYS.char_off(c) + SYS.C_WEAPON] and (g.is_empty() \
				or f.state.item_count(int(g[0])) + f.state.item_count(int(g[0]) | 0x100) >= int(g[1])):
			return true
		var ch: Dictionary = f._battle._auto_command(b, i, 2)
		if int(ch["cmd"]) == 4:
			return true
	return false


## The person nearest the leader (within 3 tiles) is a wall for this map's plans until the story
## moves on.
func _wall_nearest(f: Node) -> void:
	var ld = f.field.act[0]
	var best := -1
	var best_d := 7
	for j in range(3, f.events.n_actors):
		var a = f.field.act[j]
		if not (a.flags & 0x80) or a.visible != 0x80 or a.type == 3:
			continue
		var d: int = absi(a.x - ld.x) + absi(a.y - ld.y)
		if d < best_d:
			best_d = d
			best = j
	if best < 0:
		return
	var a = f.field.act[best]
	var wk := "%s/%d" % [f.map.id, _var4()]
	var wall: Dictionary = _walls.get_or_add(wk, {})
	if wall.has(best):
		return
	wall[best] = true   # the person, wherever they stand (C00's actor 11 walks about a doorway)
	_say("  actor %d at (%d, %d) is a wall on %s now" % [best, a.x, a.y, wk])


## Shop m sells HP pills, or its lists have not been seen yet.
func _sells_pills(m: String) -> bool:
	if not _shop_seen.has(m):
		return PHARMACIES.has(m)
	for cat: Dictionary in _shop_seen[m].get("categories", []):
		if cat.get("sell", false):
			continue
		for row: Dictionary in cat.get("rows", []):
			for code: int in row["codes"]:
				if code >= 1 and code <= 4:
					return true
	return false


## Fewer than 10 HP pills held (C5B's battles take two members down between two doors).
## Short of the pills a supplier gives for nothing, with one within two doors.
func _short_near_supplier(f: Node, trip := true) -> bool:
	if _no_shot(f) or (trip and _supply_hold == _step and not _pills_out(f)) \
			or int(_supply_tries.get("%s/%d/%d" % [f.map.id, _arrived_on, f.state.item_count(2)], 0)) >= 3:
		return false
	var d := _supplier_doors(f)
	# (a trip back below a fixed half of what is given: at the need itself, 20 one door out,
	# any pill used sent the party back and forth, J5X-J22, s166)
	return d >= 0 and d <= 2 and f.state.item_count(2) < (SUPPLY_SHORT if trip else _supply_need(d))


## On the map of a route stretch for one visit, inside it.
func _in_once(f: Node) -> bool:
	return not _once.is_empty() and f.map != null and str(_once["map"]) == f.map.id


## Doors to the nearest supplier (0 on its map, -1 none known).
func _supplier_doors(f: Node) -> int:
	if SUPPLIERS.has(f.map.id):
		return 0
	var sup := _hops(f.map.id, SUPPLIERS.keys(), _arrived_on)
	return -1 if sup.is_empty() else int(sup[2])


## 銀丹 to hold before a fight or a chest this many doors from the supplier: the fight's and
## some for each map of the walk back (below 20, the most given, or none is ever fought) (J30's chests and actors at 960 cleared down to 9,
## the two maps back to J5X lost on, twice, s165)
func _supply_need(doors: int) -> int:
	return SUPPLY_SHORT + 5 * doors


func _pills_low(f: Node) -> bool:
	# (20: the way back to the shops can take ten battles, I52 to I10 at 830, five doors: the
	# party set out with 13 and arrived with none, one member down, s149)
	return f.state.item_count(1) + f.state.item_count(2) + f.state.item_count(3) + f.state.item_count(4) < 20


## A member below half its HP (or down) and no HP pill left to raise it.
func _pills_out(f: Node) -> bool:
	for code in [1, 2, 3, 4]:
		if f.state.item_count(code) > 0:
			return false
	for c: int in f.state.party_ids():
		if _member_hp(f, c) < 0.5:
			return true
	return false


## Every gunner without rounds for a shot, and nobody in the party holding a weapon without rounds.
func _no_shot(f: Node) -> bool:
	var gunners := 0
	for c: int in f.state.party_ids():
		if c < 0 or c > 7 or c == 4 or c == 6:
			continue
		var w: int = f.state.block[SYS.char_off(c) + SYS.C_WEAPON]
		var g := _gun(w)
		if w and g.is_empty():
			return false
		if not g.is_empty():
			if f.state.item_count(int(g[0])) + f.state.item_count(int(g[0]) | 0x100) >= int(g[1]):
				return false
			gunners += 1
	return gunners > 0


## The gunners' rounds below 10 shots each (they share them).
func _ammo_low(f: Node) -> bool:
	var want := {}
	for c: int in f.state.party_ids():
		if c < 0 or c > 7 or c == 4 or c == 6:
			continue
		var g := _gun(f.state.block[SYS.char_off(c) + SYS.C_WEAPON])
		if not g.is_empty():
			want[g[0]] = int(want.get(g[0], 0)) + 10 * int(g[1])
	for a: int in want:
		if f.state.item_count(a) + f.state.item_count(a | 0x100) < maxi(20, int(want[a])):
			return true
	return false


## Door k cannot be walked to from where the party came in: this part of the map is learnt again
## without it (it may have been merged with another part through k).
func _no_way(f: Node, k: int) -> void:
	var key := "%s/%d" % [f.map.id, _arrived_on]
	(_noway.get_or_add(key, {}) as Dictionary)[k] = true
	var parts: Array = _regions.get(f.map.id, [])
	parts.erase(_region_of(f.map.id, _arrived_on))
	_probed = ""
	_probe(f)
var _noway := {}   # "map/arrival" -> doors found out of reach from there


func _probed_key(f: Node) -> String:
	return "%s/%d/%d" % [f.map.id, _arrived_on, _counts["doors"]]
var _dead := {}   # "map/trigger/var4": script doors that refused
var _last_door := []   # [map, trigger] of the last door walked through


func _first_hop(f: Node, to: String) -> int:
	_probe(f)
	_ride_goal = to
	if not _aim.is_empty() and to == _aim[0]:
		# the walkthrough's door is in another part of that map: the way to that part
		var ha := _hops(f.map.id, [], _arrived_on, int(_aim[1]), str(_aim[0]))
		if not ha.is_empty():
			return int(ha[1])
	var k := _door_to(f, to)
	var here := _region_of(f.map.id, _arrived_on)
	if k >= 0 and (here.is_empty() or here.has(k)):
		return k
	var h := _hops(f.map.id, [to], _arrived_on)
	return -1 if h.is_empty() else int(h[1])


func _door_to(f: Node, to: String) -> int:
	# the way the party came in first: another door to the same map can lead elsewhere in it
	if _arrived_on >= 0 and _arrived_on < f.map.triggers.size():
		var t0: Dictionary = f.map.triggers[_arrived_on]
		if _dest(t0) == to and not (int(t0["flags"]) & 0x80):
			return _arrived_on
	for k in f.map.triggers.size():
		var t: Dictionary = f.map.triggers[k]
		var lk := "%s/%d" % [f.map.id, k]
		# (not a link that fired without moving the party at this point of the story: I30's t4
		# took the party to A0R by callMain at 820 only; shopping trips at 830 fired it 40 times, s135)
		if _dead.has("%s/%d" % [lk, _var4()]) or _still.has("%s/%d" % [lk, _var4()]):
			continue
		if _links.get(lk, "") == to:
			return k
		if _dest(t) == to and not (int(t["flags"]) & 0x80):
			return k
	return -1


## A direction that takes the leader off the trigger, or -1.
func _step_off(f: Node, t: Dictionary) -> int:
	var lead = f.field.act[0]
	for d in 4:
		var nx: int = lead.x + DIRS[d].x
		var ny: int = lead.y + DIRS[d].y
		var a: int = 4 << (8 * (lead.layer & 1))
		if not (f.field.attr_at(nx, ny) & a or f.field.attr_at(nx + 1, ny) & a) and not _on_trigger(t, nx, ny):
			return d
	return -1


## The leader's footprint (x, x + 1 on row y) touches the trigger's rectangle (f_79b3a's test as
## story_route._door_at reads it).
static func _on_trigger(t: Dictionary, x: int, y: int) -> bool:
	var tx: int = t["x"]
	var ty: int = t["y"]
	return not (tx >= x + 2 or tx + int(t["w"]) < x) and not (ty > y or ty + int(t["h"]) <= y - 1)


## A trigger's destination map, or "" (no destination: the data has null there).
static func _dest(t: Dictionary) -> String:
	var v = t.get("dest")
	return "" if v == null else str(v)


static func _any_door(map, x: int, y: int) -> bool:
	for t: Dictionary in map.triggers:
		if _dest(t) != "" and _on_trigger(t, x, y):
			return true
	return false


## A door here is a script door, or one that fired without moving the party (H1B's t12: H51 in the map
## data, a strip across the corridor to t0; the probes would not cross it, s126).
func _dead_door_at(map, x: int, y: int) -> bool:
	for k in map.triggers.size():
		var t: Dictionary = map.triggers[k]
		# (a script door's script decides: t12 fired and moved nobody, yet was not marked dead)
		if _dest(t) != "" and _on_trigger(t, x, y) and not (int(t["flags"]) & 0x80) \
				and not _dead.has("%s/%d/%d" % [map.id, k, _var4()]):
			return false
	return true


static func _any_trigger(map, x: int, y: int, except: Dictionary) -> bool:
	for t: Dictionary in map.triggers:
		if t != except and _on_trigger(t, x, y):
			return true
	return false
