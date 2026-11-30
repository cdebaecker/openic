extends Node
## Development (sweep 33, docs/sweeps.md): a long run, looking for anything that grows.
## Run: godot --headless --path godot -- --soak-test=<loops> --soak-blocks=<folder of state blocks>
##      [--soak-battle=<a block on a map with enemies>]
## One loop: title -> options -> title; the opening for a while, cancelled into a new game;
## every block of the folder loaded on the field and walked for a while; a won battle; the
## ending for a while, cancelled. After every loop a line with the Performance monitors (static
## memory, objects, nodes, orphan nodes, resources; texture and video memory when run with a
## window) and the longest frame of the loop (wall
## time); tools/sweep/soak.py fits a line to each column from the second loop on.
## Works on its own settings file; the player's saves are not written.

var _main: Node
var _worst := 0.0
var _last := 0


func _ready() -> void:
	_main = get_parent()
	Settings.path = "user://settings_soak_test.cfg"
	var loops := 3
	var dir := ""
	var battle := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--soak-test="):
			loops = a.trim_prefix("--soak-test=").to_int()
		elif a.begins_with("--soak-blocks="):
			dir = a.trim_prefix("--soak-blocks=")
		elif a.begins_with("--soak-battle="):
			battle = a.trim_prefix("--soak-battle=")
	var blocks: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".block"):
			blocks.append(dir.path_join(f))
	blocks.sort()
	print("SOAK loop,frames,static_kb,objects,nodes,orphans,resources,worst_ms,texture_kb,video_kb")
	for i in loops:
		_worst = 0.0
		await _loop(blocks, battle)
		print("SOAK %d,%d,%d,%d,%d,%d,%d,%.1f,%d,%d" % [i, Engine.get_process_frames(),
			int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1024),
			int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			_worst, int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1024),
			int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1024)])
	DirAccess.remove_absolute(Settings.path)
	Audio.quit(0)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last:
		_worst = maxf(_worst, (now - _last) / 1000.0)
	_last = now


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _press(action: String, hold := 2) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(hold)


func _screen() -> String:
	var s: Node = _main._screen
	return s.get_script().resource_path.get_file().get_basename() if s != null and is_instance_valid(s) else ""


func _control(f: Node, limit := 6000) -> void:
	f.auto = true
	Engine.time_scale = 8.0
	var n := 0
	while n < limit and _screen() == "field" and (f.map == null or f._busy):
		await _frames(2)
		n += 1
	if is_instance_valid(f):
		if _screen() == "field" and (f.map == null or f._busy):
			print("SOAK (no control after %d frames on %s)" % [2 * n, f.map.id if f.map != null else "?"])
		f.auto = false
	Settings._apply_speed()


func _loop(blocks: Array, battle: String) -> void:
	# SOAK_ONLY=title,opening,blocks,battle,ending: only those parts (to find what grows)
	var only := OS.get_environment("SOAK_ONLY")
	var parts: Array = only.split(",") if only != "" else ["title", "opening", "blocks", "battle", "ending"]
	if "title" in parts:
		_main.show_screen("title")
		await _frames(20)
		_main.show_screen("options")
		await _frames(20)
		await _press("ui_down")
		await _press("cancel")
	if "opening" in parts:
		_main.show_screen("cutscene", {"name": "opening", "next": "field", "next_args": {"new_game": true}})
		await _frames(600)
		await _press("cancel")
		await _frames(10)
		if _screen() == "field":
			await _control(_main._screen)
	if "blocks" in parts:
		for b: String in blocks:
			_main.show_screen("field", {"block": b})
			await _frames(10)
			var f: Node = _main._screen
			await _control(f)
			for d: String in ["ui_left", "ui_up", "ui_right", "ui_down"]:
				await _press(d, 12)
			await _control(f)
	if battle != "" and "battle" in parts:
		_main.show_screen("field", {"block": battle})
		await _frames(10)
		var f: Node = _main._screen
		await _control(f)
		var actor := -1
		for i in range(3, f.events.n_actors):
			if f.events.sprites[i].get("set") != null and (f.field.act[i].flags & 0x80) and f.field.act[i].type == 4:
				actor = i
				break
		if actor >= 0:
			f.auto = true
			f._busy = true
			Engine.time_scale = 8.0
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
			Settings._apply_speed()
			await _frames(60)
	if "ending" in parts:
		_main.show_screen("cutscene", {"name": "ending", "next": "title"})
		await _frames(900)
		await _press("cancel")
		await _frames(90)
	_main.show_screen("title")
	await _frames(30)
