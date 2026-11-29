extends Control
## Development (sweep 22, docs/sweeps.md): every option of the options screen, every value.
## Run: godot --headless --path godot -- --settings-test
## The screen itself is driven (row selected, left / right), in the three languages:
##   applied   the value reaches what uses it (clock, volumes, music device, bindings, fixes,
##             upscaling shader, language)
##   kept      the file written is read back to the same values from other values
##   cycle     right goes through every value and comes back, left undoes right
##   text      every label and value fits its column (the labels clip)
##   bindings  every action takes a new key and a new button, keeps its fixed extras, and
##             "Reset controls" gives the defaults back
##   title     the title menu's rows and help lines fit, in the three languages; its language
##             row goes through them all and the choice is kept
##   file      values a file should not have (hand-edited, older version) are refused
## Works on its own file (user://settings_test.cfg): the player's options are not touched.

signal finished(next: String, args: Dictionary)

const Options := preload("res://scripts/screens/options.gd")
const SystemsModel := preload("res://scripts/systems/systems_model.gd")
const Title := preload("res://scripts/screens/title.gd")
const HdArt := preload("res://scripts/hd/hd_art.gd")
## Options that stop at their ends instead of going round
const ENDS := ["music", "sfx"]
const FILE := "user://settings_test.cfg"

var _fails := 0
var _checks := 0


func _ready() -> void:
	Settings.path = FILE
	Settings.sync_fixes()   # (test runs keep the original's effects until asked)
	HdArt.dry = true
	DirAccess.remove_absolute(FILE)
	await get_tree().process_frame
	var defaults := _snapshot()
	for lang: String in GameText.LANGUAGES:
		GameText.language = lang
		var o: Control = Options.new()
		add_child(o)
		await get_tree().process_frame
		_texts(o, lang)
		for i in o._rows.size():
			var row: Dictionary = o._rows[i]
			if row["kind"] in ["opt", "fix"]:
				_option(o, i, lang)
		if lang == GameText.LANGUAGES[0]:
			_bindings(o)
		o.queue_free()
		await get_tree().process_frame
		GameText.language = lang
	_value_texts()
	await _title()
	_file(defaults)
	DirAccess.remove_absolute(FILE)
	print("settings test: %d checks, %d failed" % [_checks, _fails])
	Audio.quit(1 if _fails else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL ", what)


func _snapshot() -> Dictionary:
	return {"fullscreen": Settings.fullscreen, "scale": Settings.window_scale,
		"pixel": Settings.pixel_perfect, "upscaler": Settings.upscaler, "music": Settings.music_volume,
		"sfx": Settings.sfx_volume, "device": Settings.music_device, "synth": Settings.live_synth,
		"smooth": Settings.smooth_movement, "quick": Settings.quick_saves, "speed": Settings.game_speed,
		"battle_speed": Settings.battle_speed, "fixes": Settings.fixes.duplicate(),
		"keys": Settings.keys.duplicate(), "buttons": Settings.buttons.duplicate(),
		"language": GameText.language}


## Other values everywhere, so that a reload has to bring each one back.
func _scramble() -> void:
	Settings.fullscreen = not Settings.fullscreen
	Settings.window_scale = 1 + Settings.window_scale % 4
	Settings.pixel_perfect = not Settings.pixel_perfect
	Settings.upscaler = "crt" if Settings.upscaler != "crt" else "xbr"
	Settings.music_volume = (Settings.music_volume + 30) % 110
	Settings.sfx_volume = (Settings.sfx_volume + 30) % 110
	Settings.music_device = "mt32" if Settings.music_device != "mt32" else "fm"
	Settings.live_synth = not Settings.live_synth
	Settings.smooth_movement = not Settings.smooth_movement
	Settings.quick_saves = not Settings.quick_saves
	Settings.game_speed = 3.0 if Settings.game_speed != 3.0 else 2.0
	Settings.battle_speed = 3.0 if Settings.battle_speed != 3.0 else 2.0
	for k: String in Settings.fixes:
		Settings.fixes[k] = not Settings.fixes[k]
	for k: String in Settings.keys:
		Settings.keys[k] = int(Settings.keys[k]) + 1
		Settings.buttons[k] = int(Settings.buttons[k]) + 1
	GameText.language = GameText.next_language()


## The file read back from other values gives the values it was written with.
func _kept(what: String) -> void:
	var want := _snapshot()
	_scramble()
	Settings.load_settings()
	Settings.sync_fixes()
	Settings.apply()
	var got := _snapshot()
	for k: String in want:
		_check(got[k] == want[k], "%s: %s read back as %s, written as %s" % [what, k, got[k], want[k]])


func _applied(what: String) -> void:
	Settings.in_battle = false
	_check(is_equal_approx(Engine.time_scale, Settings.game_speed),
		"%s: clock %s, game speed %s" % [what, Engine.time_scale, Settings.game_speed])
	Settings.in_battle = true
	_check(is_equal_approx(Engine.time_scale, Settings.game_speed * Settings.battle_speed),
		"%s: battle clock %s, speeds %s x %s" % [what, Engine.time_scale, Settings.game_speed, Settings.battle_speed])
	Settings.in_battle = false
	var mdb := -80.0 if Settings.music_volume <= 0 else linear_to_db(Settings.music_volume / 100.0)
	var sdb := -80.0 if Settings.sfx_volume <= 0 else linear_to_db(Settings.sfx_volume / 100.0)
	_check(is_equal_approx(Audio.music_volume_db, mdb) and is_equal_approx(Audio._music.volume_db, mdb),
		"%s: music at %s dB (player %s), option %d %%" % [what, Audio.music_volume_db, Audio._music.volume_db, Settings.music_volume])
	_check(is_equal_approx(Audio.sfx_volume_db, sdb), "%s: sound effects at %s dB, option %d %%" % [what, Audio.sfx_volume_db, Settings.sfx_volume])
	for p: AudioStreamPlayer in Audio._sfx:
		_check(is_equal_approx(p.volume_db, sdb), "%s: a sound player at %s dB" % [what, p.volume_db])
	_check(Audio.device == Settings.music_device, "%s: device %s, option %s" % [what, Audio.device, Settings.music_device])
	_check(Audio.live_synth == Settings.live_synth, "%s: live synthesis %s, option %s" % [what, Audio.live_synth, Settings.live_synth])
	_check(SystemsModel.fix_effects == bool(Settings.fixes["effects"]), "%s: field effects fix %s" % [what, SystemsModel.fix_effects])
	var on := Settings.fixes_enabled()
	for k: String in Settings.fixes:
		_check(on.has(k) == bool(Settings.fixes[k]), "%s: battle fix %s" % [what, k])
	var main := get_tree().root.get_node_or_null("Main")
	if main == null:
		main = get_tree().current_scene
	var mode: int = main._view.material.get_shader_parameter("mode")
	var hd_plain: bool = Settings.upscaler == "hd" and main._vp.size.x == 768
	_check(mode == (1 if hd_plain else Settings.UPSCALERS.find(Settings.upscaler)),
		"%s: shader mode %d, upscaler %s" % [what, mode, Settings.upscaler])


func _option(o: Control, i: int, lang: String) -> void:
	var row: Dictionary = o._rows[i]
	var what := "%s/%s" % [lang, row["id"]]
	o._selected = i
	if str(row["id"]) in ENDS:
		_ends(o, row, what)
		return
	var start := _snapshot()
	var seen: Array = [start]
	var texts := {}
	for n in 24:
		var before := _snapshot()
		o._change(1)
		var now := _snapshot()
		texts[o._value(row)] = true
		_applied(what)
		_kept(what)
		_check(_snapshot() == now, what + ": the reload changed the values")
		# left undoes right
		o._change(-1)
		_check(_snapshot() == before, "%s: left after right gives %s, was %s" % [what, _diff(before, _snapshot()), ""])
		o._change(1)
		_check(_snapshot() == now, what + ": right again differs")
		if now == start:
			break
		if now in seen:
			_check(false, what + ": cycle does not come back to its first value")
			break
		seen.append(now)
	_check(_snapshot() == start, "%s: %d presses and not back: %s" % [what, 24, _diff(start, _snapshot())])
	# an option with one value only is one the data or the build decides (device, synth)
	if seen.size() == 1 and not (str(row["id"]) in ["device", "synth"]):
		_check(false, what + ": right changes nothing")
	for t: String in texts:
		_fits(t, 210, what + " value")


## A volume: down to 0, up to 100 by tens, stays at each end; back to where it was.
func _ends(o: Control, row: Dictionary, what: String) -> void:
	var key := str(row["id"])
	var start: int = _snapshot()[key]
	for n in 12:
		o._change(-1)
	_check(_snapshot()[key] == 0, what + ": does not reach 0")
	_applied(what)
	_kept(what)
	for v in range(10, 110, 10):
		o._change(1)
		_check(_snapshot()[key] == v, "%s: %s after right, expected %d" % [what, _snapshot()[key], v])
		_applied(what)
		_kept(what)
		_fits(o._value(row), 210, what + " value")
	o._change(1)
	_check(_snapshot()[key] == 100, what + ": goes past 100")
	while int(_snapshot()[key]) > start:
		o._change(-1)
	_check(_snapshot()[key] == start, what + ": not back")


func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: Array = []
	for k: String in a:
		if a[k] != b[k]:
			out.append("%s %s -> %s" % [k, a[k], b[k]])
	return ", ".join(out)


func _fits(t: String, w: float, what: String) -> void:
	var size := GameText.font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	_check(size.x <= w, "%s: \"%s\" is %d wide, column %d" % [what, t, size.x, w])
	_check(t != "", what + ": empty text")


func _texts(o: Control, lang: String) -> void:
	for row: Dictionary in o._rows:
		var header: bool = row["kind"] == "header"
		_fits(GameText.pick_list(row["label"]), (o.PANEL_W - 250) + (10 if header else 0), "%s label %s" % [lang, row["id"]])
		if row["kind"] == "bind":
			_fits(o._value(row), 210, "%s binding %s" % [lang, row["id"]])
			o._capture = row["id"]
			_fits(o._value(row), 210, "%s capture %s" % [lang, row["id"]])
			o._capture = ""
	for capture: String in ["", "ui_up"]:
		o._capture = capture
		o._refresh()
		_fits(o._hint.text, 768, lang + " hint")
	o._capture = ""
	o._refresh()


## Every text the value column can show, whatever the data and the build (the states this
## machine is not in: no synthesizer, MSX music, HD art being made...): the strings of the
## screen's value functions, numbers at their widest.
func _value_texts() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/screens/options.gd")
	src = src.substr(src.find("func _on_off"), src.find("func _process") - src.find("func _on_off"))
	var re := RegEx.create_from_string("\"([^\"]*)\"")
	var n := 0
	for m in re.search_all(src):
		var t := m.get_string(1).replace("%d %%", "100 %").replace("%d%%", "100%").replace("%d", "1536")
		if t == "" or t.contains("%s / %s"):
			continue   # (the bindings: measured with their keys)
		_fits(t.replace("%s", "1.5"), 210, "value text")
		n += 1
	_check(n > 40, "value texts: %d found in the source" % n)


func _title() -> void:
	var start := GameText.language
	for lang: String in GameText.LANGUAGES:
		GameText.language = lang
		var t: Control = Title.new()
		add_child(t)
		await get_tree().process_frame
		var w: float = t._rows[0].size.x
		for item: Array in Title.ITEMS + Title.MODE_ITEMS:
			_fits(t._label(item), w, "%s title row %s" % [lang, item[2]])
		for k: String in Title.MODE_HELP:
			var help: Array = Title.MODE_HELP[k]
			_fits(GameText.pick(help[1], help[0], help[2]), 768, "%s title help %s" % [lang, k])
		_check(t._rows.size() >= Title.MODE_ITEMS.size(), "title: fewer rows than the save mode question has")
		if lang == GameText.LANGUAGES[0]:
			var seen := {}
			for n in GameText.LANGUAGES.size():
				seen[GameText.language] = true
				t._next_language()
				_kept("title language")
			_check(seen.size() == GameText.LANGUAGES.size() and GameText.language == lang, "title: the language row does not go through every language")
		t.queue_free()
		await get_tree().process_frame
	GameText.language = start


func _has(action: String, e: InputEvent) -> bool:
	return InputMap.action_has_event(action, e)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.physical_keycode = code as Key
	k.pressed = true
	return k


func _button(b: int) -> InputEventJoypadButton:
	var j := InputEventJoypadButton.new()
	j.button_index = b as JoyButton
	j.pressed = true
	return j


func _extras(action: String, what: String) -> void:
	for extra: int in Settings.EXTRA_KEYS.get(action, []):
		_check(_has(action, _key(extra)), "%s: fixed key %s gone" % [what, OS.get_keycode_string(extra)])
	if Settings.EXTRA_AXES.has(action):
		var ax := InputEventJoypadMotion.new()
		ax.axis = Settings.EXTRA_AXES[action][0]
		ax.axis_value = Settings.EXTRA_AXES[action][1]
		_check(_has(action, ax), what + ": stick gone")
	if Settings.EXTRA_MOUSE.has(action):
		var m := InputEventMouseButton.new()
		m.button_index = Settings.EXTRA_MOUSE[action]
		_check(_has(action, m), what + ": mouse button gone")
	var n := 0
	for e in InputMap.action_get_events(action):
		for f in InputMap.action_get_events(action):
			if e != f and e.is_match(f):
				n += 1
	_check(n == 0, what + ": the same event twice")


func _bindings(o: Control) -> void:
	var defaults_k: Dictionary = Settings.keys.duplicate()
	var defaults_b: Dictionary = Settings.buttons.duplicate()
	for a: Array in Settings.ACTIONS:
		_check(_has(a[0], _key(a[3])) and _has(a[0], _button(a[4])), "binding %s: default key or button not in the input map" % a[0])
		_extras(a[0], "binding %s (default)" % a[0])
	var n := 0
	for i in o._rows.size():
		var row: Dictionary = o._rows[i]
		if row["kind"] != "bind":
			continue
		var action: String = row["id"]
		var what := "binding " + action
		o._selected = i
		# a new key
		var old_key := int(Settings.keys[action])
		var code := KEY_A + n
		o._activate()
		_check(o._capture == action, what + ": confirm does not wait for a key")
		o._input(_key(code))
		_check(o._capture == "" and int(Settings.keys[action]) == code, what + ": key not taken")
		_check(_has(action, _key(code)), what + ": new key not in the input map")
		_check(not _has(action, _key(old_key)) or old_key in Settings.EXTRA_KEYS.get(action, []), what + ": old key still bound")
		_extras(action, what)
		_kept(what + " key")
		_check(_has(action, _key(code)), what + ": new key not in the input map after the reload")
		# a new button
		var old_button := int(Settings.buttons[action])
		var b := (old_button + 5) % 15
		o._activate()
		o._input(_button(b))
		_check(o._capture == "" and int(Settings.buttons[action]) == b, what + ": button not taken")
		_check(_has(action, _button(b)) and not _has(action, _button(old_button)), what + ": button not rebound")
		_kept(what + " button")
		# giving up keeps both
		o._activate()
		var rc := InputEventMouseButton.new()
		rc.button_index = MOUSE_BUTTON_RIGHT
		rc.pressed = true
		o._input(rc)
		_check(o._capture == "" and int(Settings.keys[action]) == code and int(Settings.buttons[action]) == b, what + ": right click changed the binding")
		# one of its fixed extra keys as its key: bound once
		for extra: int in Settings.EXTRA_KEYS.get(action, []):
			o._activate()
			o._input(_key(extra))
			_extras(action, what + " (extra key as the key)")
			_check(_has(action, _key(extra)), what + ": extra key as the key not bound")
		_fits(o._value(row), 210, what + " value")
		n += 1
	# reset
	for i in o._rows.size():
		if o._rows[i]["id"] == "reset":
			o._selected = i
			o._activate()
	_check(Settings.keys == defaults_k and Settings.buttons == defaults_b, "reset controls: not the defaults")
	for a: Array in Settings.ACTIONS:
		_check(_has(a[0], _key(a[3])) and _has(a[0], _button(a[4])), "reset controls: %s not in the input map" % a[0])
		_extras(a[0], "reset controls %s" % a[0])
	_kept("reset controls")
	# every action the game reads is a rebindable one or a built-in
	for a: Array in Settings.ACTIONS:
		_check(InputMap.has_action(a[0]), "action %s missing" % a[0])


## Values a file should not have are refused: the option keeps a value of its list.
func _file(defaults: Dictionary) -> void:
	var cf := ConfigFile.new()
	cf.set_value("display", "scale", 9)
	cf.set_value("display", "upscaler", "nope")
	cf.set_value("audio", "music", 250)
	cf.set_value("audio", "sfx", -5)
	cf.set_value("audio", "device", "pc98")
	cf.set_value("game", "language", "de")
	cf.set_value("game", "speed", 0.0)
	cf.set_value("game", "battle_speed", -2.0)
	cf.save(FILE)
	GameText.language = "en"
	Settings.load_settings()
	Settings.apply()
	_check(Settings.window_scale in Settings.SCALES, "file: scale %d" % Settings.window_scale)
	_check(Settings.upscaler in Settings.UPSCALERS, "file: upscaler " + Settings.upscaler)
	_check(Settings.music_volume >= 0 and Settings.music_volume <= 100, "file: music %d" % Settings.music_volume)
	_check(Settings.sfx_volume >= 0 and Settings.sfx_volume <= 100, "file: sfx %d" % Settings.sfx_volume)
	_check(Settings.music_device in ["fm", "msx", "mt32"], "file: device " + Settings.music_device)
	_check(GameText.language in GameText.LANGUAGES, "file: language " + GameText.language)
	_check(Settings.game_speed in Settings.SPEEDS, "file: speed %s" % Settings.game_speed)
	_check(Settings.battle_speed in Settings.SPEEDS, "file: battle speed %s" % Settings.battle_speed)
	_check(Engine.time_scale > 0.0, "file: the clock is stopped")
	# a file from before an option existed: the option keeps its default
	DirAccess.remove_absolute(FILE)
	ConfigFile.new().save(FILE)
	for k: String in Settings.fixes:
		Settings.fixes[k] = Settings.FIXES[k]
	Settings.reset_bindings()
	Settings.fullscreen = defaults["fullscreen"]
	Settings.window_scale = defaults["scale"]
	Settings.pixel_perfect = defaults["pixel"]
	Settings.upscaler = defaults["upscaler"]
	Settings.music_volume = defaults["music"]
	Settings.sfx_volume = defaults["sfx"]
	Settings.music_device = defaults["device"]
	Settings.live_synth = defaults["synth"]
	Settings.smooth_movement = defaults["smooth"]
	Settings.quick_saves = defaults["quick"]
	Settings.game_speed = defaults["speed"]
	Settings.battle_speed = defaults["battle_speed"]
	GameText.language = defaults["language"]
	Settings.load_settings()
	_check(_snapshot() == defaults, "empty file: " + _diff(defaults, _snapshot()))
