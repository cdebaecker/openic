extends Node
## Development (sweep 27, docs/sweeps.md): quick save and quick load at every tick of a walk, and
## while the game is not at rest.
## Run: godot --headless --path godot -- --quick-test=<folder of state blocks>
## For every block: the field loaded, then 16 steps (four each way); after each step a quick
## save and a quick load: the party (position, facing, layer), the map and the whole block must
## come back as they were saved. Then, while a script runs (the block's first talk actor, a
## message open), a quick save and a quick load must do nothing: no file written, no reload.
## The player's quick save is put back as it was when the test ends.

const UiCommands := preload("res://scripts/systems/ui_commands.gd")
const GameState := preload("res://scripts/events/game_state.gd")

var _main: Node
var _fails := 0
var _checks := 0


func _ready() -> void:
	_main = get_parent()
	Settings.path = "user://settings_quick_test.cfg"
	Settings.quick_saves = true
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quick-test="):
			dir = a.trim_prefix("--quick-test=")
	var had := FileAccess.file_exists(UiCommands.QUICK_FILE)
	var keep := FileAccess.get_file_as_bytes(UiCommands.QUICK_FILE) if had else PackedByteArray()
	var blocks: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".block"):
			blocks.append(f)
	blocks.sort()
	var refused := 0
	for b: String in blocks:
		refused += await _one(dir.path_join(b), b)
		print("quick test: %s done (%d checks, %d failed)" % [b, _checks, _fails])
	if had:
		var f := FileAccess.open(UiCommands.QUICK_FILE, FileAccess.WRITE)
		f.store_buffer(keep)
		f.close()
	else:
		DirAccess.remove_absolute(UiCommands.QUICK_FILE)
	DirAccess.remove_absolute(Settings.path)
	print("quick test: %d blocks, %d checks, %d failed; refused while a script ran on %d blocks" % [blocks.size(), _checks, _fails, refused])
	Audio.quit(1 if _fails else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		if _fails <= 20:
			print("FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _control(f: Node) -> void:
	f.auto = true
	Engine.time_scale = 8.0
	var n := 0
	while n < 6000 and is_instance_valid(f) and (f.map == null or f._busy):
		await _frames(2)
		n += 1
	f.auto = false
	Settings._apply_speed()


func _press(action: String, hold: int) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(hold)


func _party(f: Node) -> Array:
	var r := []
	for i in f.field.n:
		var a = f.field.act[i]
		r.append([a.x, a.y, a.facing & 3, a.layer])
	return r


func _one(path: String, name: String) -> int:
	_main.show_screen("field", {"block": path})
	await _frames(10)
	var f: Node = _main._screen
	await _control(f)
	if f.map == null:
		_check(false, name + ": the block does not load")
		return 0
	# a first load, so that the map's load entry has run (it writes script variables)
	f.quick_save()
	await f.quick_load()
	await _control(f)
	var step := 0
	for d: String in ["ui_left", "ui_up", "ui_right", "ui_down"]:
		for k in 4:
			await _press(d, 8)
			await _control(f)
			if not is_instance_valid(f) or _main._screen != f:
				return 0
			step += 1
			var map_id: String = f.map.id
			var party := _party(f)
			f.quick_save()
			var saved := FileAccess.get_file_as_bytes(UiCommands.QUICK_FILE)
			var block: PackedByteArray = f.state.block.duplicate()
			await f.quick_load()
			await _control(f)
			_check(f.map.id == map_id, "%s step %d: map %s, saved on %s" % [name, step, f.map.id, map_id])
			_check(_party(f) == party, "%s step %d (%s): party %s, saved %s" % [name, step, map_id, str(_party(f)), str(party)])
			var diff := []
			for i in block.size():
				# (bytes 4-5: script variable 0, the scratch result the map's load entry may write)
				if f.state.block[i] != block[i] and diff.size() < 6 and i != 4 and i != 5:
					diff.append("%d: %d -> %d" % [i, block[i], f.state.block[i]])
			_check(diff.is_empty(), "%s step %d (%s): block bytes %s" % [name, step, map_id, ", ".join(diff)])
			_check(saved.size() == GameState.BLOCK_SIZE, "%s step %d: the file has %d bytes" % [name, step, saved.size()])
	# not at rest: a talk's script running
	var actor := -1
	for i in range(3, f.events.n_actors):
		var t: Array = f.events.entries.get("actors", [])
		# talk actors only (types 0 / 2): a chest's word is its item code, not an entry
		if i - 3 < t.size() and int(t[i - 3]["talk"]) != 0 and (f.field.act[i].flags & 0x80) \
				and f.field.act[i].type in [0, 2]:
			actor = i
			break
	if actor < 0:
		return 0
	var before := FileAccess.get_file_as_bytes(UiCommands.QUICK_FILE)
	var mark := PackedByteArray([1, 2, 3])
	var w := FileAccess.open(UiCommands.QUICK_FILE, FileAccess.WRITE)
	w.store_buffer(mark)
	w.close()
	var map0 = f.map
	f._busy = true
	var done := [false]
	var go := func() -> void:
		await f.events.on_talk(actor)
		done[0] = true
	go.call()
	await _frames(20)
	var running: bool = not done[0]
	f.quick_save()
	_check(FileAccess.get_file_as_bytes(UiCommands.QUICK_FILE) == mark, name + ": a quick save was written while a script ran")
	await f.quick_load()
	_check(f.map == map0, name + ": a quick load reloaded the map while a script ran")
	# the talk clicked through to its end
	f.auto = true
	var n := 0
	while n < 1500 and not done[0]:
		f.clicked.emit()
		await _frames(2)
		n += 1
	f.auto = false
	f._busy = false
	w = FileAccess.open(UiCommands.QUICK_FILE, FileAccess.WRITE)
	w.store_buffer(before)
	w.close()
	return 1 if running else 0
