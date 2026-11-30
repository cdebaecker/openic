extends Node
## Development (sweep 29, docs/sweeps.md): the flows between screens, driven with input actions.
## Run: godot --headless --path godot -- --flow-test [--flow-block=<state block on a map with enemies>]
## After every edge: the screen that must be there, the clock (Engine.time_scale = the game
## speed outside battles), Settings.in_battle, music playing or stopped as it should be.
##   splash -> title; title -> options -> title; title -> ending -> (cancel) -> title, music
##   stopped; title -> opening: save mode question, Back, then Original -> opening -> (cancel)
##   -> new game on the field; title -> new game with quick saves; title -> continue (load menu
##   or the "no save" line); with --flow-block: a lost battle -> GAME OVER -> the checkpoint
##   reloaded, or the title without one.
## Works on its own settings file; the player's saves are read, never written.

const Title := preload("res://scripts/screens/title.gd")

var _main: Node
var _fails := 0
var _checks := 0


func _ready() -> void:
	_main = get_parent()
	Settings.path = "user://settings_flow_test.cfg"
	await _run()
	DirAccess.remove_absolute(Settings.path)
	print("flow test: %d checks, %d failed" % [_checks, _fails])
	Audio.quit(1 if _fails else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## FLOW_DEVICE=key | pad | axis (sweep 30): the action's own key, pad button or stick direction
## is sent instead of the action, so the whole flow is driven through the bindings.
func _press(action: String) -> void:
	var device := OS.get_environment("FLOW_DEVICE")
	for pressed: bool in [true, false]:
		var ev: InputEvent
		if device == "key":
			var k := InputEventKey.new()
			k.physical_keycode = int(Settings.keys[action])
			k.keycode = k.physical_keycode
			k.pressed = pressed
			ev = k
		elif device == "pad" or (device == "axis" and not Settings.EXTRA_AXES.has(action)):
			var j := InputEventJoypadButton.new()
			j.button_index = int(Settings.buttons[action])
			j.pressed = pressed
			ev = j
		elif device == "axis":
			var m := InputEventJoypadMotion.new()
			m.axis = Settings.EXTRA_AXES[action][0]
			m.axis_value = Settings.EXTRA_AXES[action][1] if pressed else 0.0
			ev = m
		else:
			var e := InputEventAction.new()
			e.action = action
			e.pressed = pressed
			ev = e
		Input.parse_input_event(ev)
		await _frames(2)


func _screen() -> String:
	var s: Node = _main._screen
	return s.get_script().resource_path.get_file().get_basename() if s != null and is_instance_valid(s) else ""


## The common state every screen must leave: the clock at the game speed, no battle flag.
func _rest(what: String) -> void:
	_check(is_equal_approx(Engine.time_scale, Settings.game_speed), "%s: clock x%s, game speed x%s" % [what, Engine.time_scale, Settings.game_speed])
	_check(not Settings.in_battle, what + ": still flagged in battle")


func _title_pick(action: String) -> void:
	var t: Node = _main._screen
	for i in t._items.size():
		if t._items[i][2] == action:
			if OS.get_environment("FLOW_DEVICE") != "":
				var n := 0
				while t._selected != i and n < 2 * t._items.size():   # the list walked with the device
					await _press("ui_down")
					n += 1
				_check(t._selected == i, "title: item %s not reached with ui_down" % action)
			else:
				t._select(i)
			await _frames(1)
			await _press("confirm")
			return
	_check(false, "title: no item " + action)


func _to_title() -> void:
	_main.show_screen("title")
	await _frames(3)


func _run() -> void:
	# splash -> title
	_main.show_screen("splash")
	await _frames(3)
	_check(_screen() == "splash", "start: screen %s, expected the splash" % _screen())
	await _press("cancel")
	_check(_screen() == "splash", "splash: cancel left the notice (it must stay until confirmed)")
	await _press("confirm")
	_check(_screen() == "title", "splash -> confirm: screen " + _screen())
	_rest("title")
	_check(not Audio._music.playing, "title: music playing")
	# cancel on the title's main list does nothing
	await _press("cancel")
	_check(_screen() == "title", "title: cancel left the title")
	# options and back
	await _title_pick("options")
	_check(_screen() == "options", "title -> options: screen " + _screen())
	await _press("cancel")
	_check(_screen() == "title", "options -> cancel: screen " + _screen())
	# ending and back
	await _title_pick("ending")
	_check(_screen() == "cutscene" and _main._screen.cutscene == "ending", "title -> ending: screen " + _screen())
	await _frames(240)
	_check(Audio._music.playing, "ending: no music after 240 frames")
	await _press("cancel")
	_check(_screen() == "title", "ending -> cancel: screen " + _screen())
	await get_tree().create_timer(1.2, true, false, true).timeout
	_check(not Audio._music.playing, "ending -> title: the music still plays")
	_rest("title after the ending")
	# opening: the save mode question, back, then the original's saving
	await _title_pick("opening")
	_check(_screen() == "title" and _main._screen._items == Title.MODE_ITEMS, "title -> opening: no save mode question")
	await _press("cancel")
	_check(_main._screen._items != Title.MODE_ITEMS, "save mode question: cancel does not go back")
	await _title_pick("opening")
	await _title_pick("mode_original")
	_check(_screen() == "cutscene" and _main._screen.cutscene == "opening", "opening: screen " + _screen())
	_check(not Settings.quick_saves, "opening with the original's saving: quick saves on")
	await _frames(120)
	await _press("cancel")
	await _frames(5)
	_check(_screen() == "field", "opening -> cancel: screen %s, expected the new game" % _screen())
	await _new_game("new game after the opening")
	# new game with quick saves
	await _to_title()
	await _title_pick("new_game")
	await _title_pick("mode_quick")
	await _frames(5)
	_check(_screen() == "field", "title -> new game: screen " + _screen())
	_check(Settings.quick_saves, "new game with quick saves: off")
	await _new_game("new game")
	# continue
	await _to_title()
	var UiCommands := load("res://scripts/systems/ui_commands.gd")
	var has_save: bool = UiCommands.latest_save() != ""
	await _title_pick("continue")
	await _frames(5)
	if has_save:
		_check(_screen() == "field", "continue with a save: screen " + _screen())
	else:
		_check(_screen() == "title" and _main._screen._status.text != "", "continue without a save: no line shown")
	# a lost battle
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--flow-block="):
			await _defeat(arg.trim_prefix("--flow-block="))
	await _to_title()
	_rest("title at the end")


## The new game's first scene played through until the player has control.
func _new_game(what: String) -> void:
	var f: Node = _main._screen
	# (its menus need every topic asked: the field's development auto mode answers them)
	f.auto = true
	Engine.time_scale = 8.0
	var n := 0
	while n < 6000 and _screen() == "field" and (f.map == null or f._busy):
		await _frames(2)
		n += 1
	f.auto = false
	Settings._apply_speed()
	await _frames(30)
	_check(_screen() == "field" and f.map != null and not f._busy, "%s: no control after the first scene" % what)
	if f.map != null:
		_check(f.map.id == "A00", "%s: on map %s, expected A00" % [what, f.map.id])
		_check(f.events.windows.is_empty(), what + ": a window left open")
	_rest(what)


## A battle against the first enemy of the block's map with the party at 1 HP: defeat, GAME
## OVER, then the checkpoint (the field again) or the title.
func _defeat(block: String) -> void:
	_main.show_screen("field", {"block": block})
	await _frames(30)
	var f: Node = _main._screen
	var n := 0
	while n < 300 and (f.map == null or f._busy):
		await _frames(2)
		n += 1
	if f.map == null:
		_check(false, "defeat: the block does not load")
		return
	var GameState := load("res://scripts/events/game_state.gd")
	for c: int in f.state.party_ids():
		var o: int = GameState.OFF_CHARS + GameState.CHAR_SIZE * c
		f.state.block[o + 14] = 1
		f.state.block[o + 15] = 0
		f.state.block[o + 6] = 0     # no attack, no speed: the enemies act first and survive
		f.state.block[o + 19] = 0
		f.state.block[o + 23] = 0    # no weapon
	var actor := -1
	for i in range(3, f.events.n_actors):
		var s: Dictionary = f.events.sprites[i]
		if s.get("set") != null and (f.field.act[i].flags & 0x80) and f.field.act[i].type == 4:
			actor = i
			break
	if actor < 0:
		_check(false, "defeat: no enemy on map " + f.map.id)
		return
	# FLOW_NO_CHECKPOINT=1: the defeat with no checkpoint to restore (back to the title)
	if OS.get_environment("FLOW_NO_CHECKPOINT") != "":
		f.state.rt["checkpoint"] = 0
	var had_checkpoint: bool = f.state.rt.get("checkpoint", 0) != 0
	f.auto = true
	f._busy = true   # as the field's own contact does: its loop must not start another battle
	Engine.time_scale = 8.0
	# (not awaited: without a checkpoint the field is closed under the battle, which then never
	# returns)
	var res := [""]
	var go := func() -> void: res[0] = await f.battle(0, actor)
	go.call()
	var waited := 0
	while waited < 20000 and res[0] == "" and _screen() == "field":
		await _frames(2)
		waited += 1
	if is_instance_valid(f) and _screen() == "field":
		f._busy = false
		f.auto = false
	await _frames(90)
	Settings._apply_speed()
	_check(had_checkpoint == (_screen() == "field"), "defeat: checkpoint %s, screen %s" % [had_checkpoint, _screen()])
	if not had_checkpoint:
		await get_tree().create_timer(1.5, true, false, true).timeout
		_check(not Audio._music.playing, "defeat without a checkpoint: music still playing on the title")
		_check(not Settings.in_battle, "defeat without a checkpoint: still flagged in battle on the title")
	print("defeat: checkpoint %s -> screen %s (battle result '%s')" % [had_checkpoint, _screen(), res[0]])
	_check(_screen() in ["field", "title"], "defeat: screen " + _screen())
	_rest("after the defeat")
