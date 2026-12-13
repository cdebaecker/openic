extends Node
## Music and sound effects, named as in audio/index.json of the exported data
## (items: {name, kind, file, loop, loop_start_sec, loop_end_sec}, files relative to audio/).
## Each looping file is intro + one loop body. Sound effects play on a small pool of voices.
## The MT-32 versions of the area music (mt32/index.json, same fields) replace the FM tracks of
## the same name when the device is "mt32"; the jingles and the opening / ending music exist
## only in FM, as in the original.
## FM music plays live from its chip log (chip_log in the index: the OPM and ADPCM writes, played
## by the chipsynth GDExtension with ymfm, native/) when the extension is loaded; otherwise, or
## with live_synth off, from the rendered files.

const SFX_VOICES := 4
## The original's music fade before another track: the driver's fade_out($55), waited for until
## the song has stopped (104 to 230 frames of 55 Hz along the story route, by the song's volume):
## script music changes, map changes, battle starts and ends. The port fades over this time and,
## at a map change or a battle, does not hold the screen for it (owner's choice, 2026-12-12).
const DRIVER_FADE := 3.0

var current := ""
var music_volume_db := 0.0:
	set(v):
		music_volume_db = v
		_music.volume_db = v

var sfx_volume_db := 0.0

var _music := AudioStreamPlayer.new()
var _fade: Tween = null      # the music volume fade running, if any
var _fading_out := false     # _fade is a fade-out that stops the music
## what was asked for during a fade-out, done in order when it ends: ["play", track, fade_in] or
## ["fade", seconds] (the original waits for each fade before its next driver call)
var _queue: Array = []
var _sfx: Array[AudioStreamPlayer] = []
var _next_sfx := 0
var _index := {}
var _mt32 := {}
var _msx := {}
var device := "fm"
var live_synth := true
var _quitting := false
## Development (sweep 32): print every music request (MUSIC_LOG=1 with --story-route).
var log_music := false


func _ready() -> void:
	get_tree().auto_accept_quit = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music)
	for i in SFX_VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx.append(p)


## Quitting. A chip-log playback that is still in the mixer when the engine unloads the chipsynth
## extension crashes the exit now and then (about 1 exit in 25). So the players stop and drop
## their streams, the mixer gets the time of a few buffers to let go of the playbacks, and only
## then the tree quits. Closing the window comes here too (auto_accept_quit is off).
func quit(code := 0) -> void:
	if _quitting:
		return
	_quitting = true
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_music.stop()
	_music.stream = null
	for p in _sfx:
		p.stop()
		p.stream = null
	for i in 3:
		await get_tree().process_frame
		OS.delay_msec(30)
	get_tree().quit(code)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit()


## The options screen's volumes (Settings).
func set_volumes(music_db: float, sfx_db: float) -> void:
	music_volume_db = music_db
	sfx_volume_db = sfx_db
	for p in _sfx:
		p.volume_db = sfx_db


func _load_index() -> void:
	if not _index.is_empty() or not GameData.exists("audio/index.json"):
		return
	_read_index("audio", _index)
	if GameData.exists("mt32/index.json"):
		_read_index("mt32", _mt32)
	if GameData.exists("msx/index.json"):
		_read_index("msx", _msx)


func _read_index(dir: String, into: Dictionary) -> void:
	var idx: Variant = GameData.json(dir.path_join("index.json"))
	var entries: Array = idx.get("items", []) if idx is Dictionary else []
	for e: Dictionary in entries:
		if e.get("file") != null:
			e["file"] = dir.path_join(e["file"])
		if e.has("chip_log"):
			e["chip_log"] = dir.path_join(e["chip_log"])
		into[e["name"]] = e


## True when the game data has the MT-32 music.
func has_mt32() -> bool:
	_load_index()
	return not _mt32.is_empty()


## True when the game data has the MSX version's FM music (whether or not it can be played).
func has_msx_data() -> bool:
	_load_index()
	return not _msx.is_empty()


## True when the MSX music can play: it exists only as chip logs, so it needs the extension.
func has_msx() -> bool:
	return has_msx_data() and can_synthesize()


## The music devices this game data and build can play, in the order Options cycles them.
func devices() -> Array:
	var out := ["fm"]
	if has_msx():
		out.append("msx")
	if has_mt32():
		out.append("mt32")
	return out


## "fm", "msx" or "mt32"; the playing area music switches at once.
func set_device(d: String) -> void:
	if d == device:
		return
	var old := device
	device = d
	var track := current
	if track != "" and _music.playing and _music_info_for(track, old) != _music_info(track):
		current = ""
		play_music(track)


## True when the game data has the FM music as rendered files (not only as chip logs).
func has_recorded_music() -> bool:
	_load_index()
	for e: Dictionary in _index.values():
		if e.get("kind") == "music" and e.get("file") != null:
			return true
	return false


## True when the chipsynth extension is loaded (FM music can play live).
func can_synthesize() -> bool:
	return ClassDB.class_exists("AudioStreamChipLog")


## Live or recorded FM music; the playing FM track switches at once.
func set_live_synth(on: bool) -> void:
	if on == live_synth:
		return
	live_synth = on
	var track := current
	if track != "" and _music.playing and _music_info(track).has("chip_log"):
		current = ""
		play_music(track)


func _music_info(track: String) -> Dictionary:
	return _music_info_for(track, device)


func _music_info_for(track: String, d: String) -> Dictionary:
	_load_index()
	if d == "mt32" and _mt32.has(track):
		return _mt32[track]
	if d == "msx" and has_msx() and _msx.has(track):
		return _msx[track]   # songs the MSX disks lack (12, 19) stay the X68000's
	return _index.get(track, {})


func track_info(track: String) -> Dictionary:
	_load_index()
	return _index.get(track, {})


func play_music(track: String, fade_in := 0.0) -> void:
	# during a fade-out the new track waits for its end, as the original waits for the driver
	# before it starts the next song (logged when it starts)
	if _fading():
		if log_music:
			print("MUSIC queued play %s" % track)
		_queue.append(["play", track, fade_in])
		return
	if log_music:
		var inf := _music_info(track)
		print("MUSIC play %s%s [%s: %s]" % [track, " (already playing)" if track == current and _music.playing else "", device,
			str(inf["file"] if inf.get("file") != null else inf.get("chip_log", "none"))])
	if track == current and _music.playing:
		return
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = null
	_fading_out = false
	var info := _music_info(track)
	if info.is_empty():
		push_warning("Audio: unknown track %s" % track)
		return
	var loop_start: float = info.get("loop_start_sec", 0.0) if info.get("loop", false) else -1.0
	var live := _chip_stream(info)
	if live == null and info.get("file") == null:
		push_warning("Audio: %s has only a chip log and the chipsynth extension is not loaded" % track)
		return
	_music.stream = live if live != null else GameData.audio(info["file"], loop_start)
	current = track
	_music.volume_db = -40.0 if fade_in > 0.0 else music_volume_db
	_music.play()
	if fade_in > 0.0:
		_fade = create_tween()
		_fade.tween_property(_music, "volume_db", music_volume_db, fade_in)


## The track's chip log as an AudioStreamChipLog, or null (no extension, no log, live_synth off).
func _chip_stream(info: Dictionary) -> AudioStream:
	# live_synth off: the rendered file, when the game data has one (a live-music import has none);
	# the MSX logs have no rendered file and always play live
	if (not live_synth and info.get("file") != null) or not info.has("chip_log") or not can_synthesize():
		return null
	var rel: String = info["chip_log"]
	var bytes := FileAccess.get_file_as_bytes(GameData.path(rel))
	if bytes.is_empty():
		return null
	var s: AudioStream = ClassDB.instantiate("AudioStreamChipLog")
	s.set("data", bytes)
	s.set("loop", info.get("loop", false))
	return s if s.call("is_valid") else null


## False once the music has stopped (a fade-out still running counts as playing).
func music_playing() -> bool:
	return _music.playing


func stop_music(fade_out := 0.0) -> void:
	if fade_out > 0.0 and _fading() and not _queue.is_empty():
		# a track is waiting for the running fade: it starts, then this fade follows
		if log_music:
			print("MUSIC queued fade")
		_queue.append(["fade", fade_out])
		return
	if log_music:
		print("MUSIC %s%s" % ["fade" if fade_out > 0.0 else "stop", "" if _music.playing else " (silent)"])
	current = ""
	# nothing playing: the driver reports it stopped at once, nothing to wait for
	if fade_out <= 0.0 or not _music.playing:
		if fade_out <= 0.0:
			_queue.clear()   # a hard stop (m_stop) drops what waited
		if _fade != null and _fade.is_valid():
			_fade.kill()
		_fade = null
		_fading_out = false
		_music.stop()
		return
	if _fading():
		return   # already fading out: the first fade's end stands
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fading_out = true
	_fade = create_tween()
	_fade.tween_property(_music, "volume_db", -40.0, fade_out)
	_fade.tween_callback(_faded)


func _fading() -> bool:
	return _fading_out and _fade != null and _fade.is_valid()


## The fade-out ended: the music stops, then what was asked for meanwhile, up to the next fade.
func _faded() -> void:
	_fading_out = false
	_music.stop()
	while not _queue.is_empty() and not _fading():
		var a: Array = _queue.pop_front()
		if a[0] == "play":
			play_music(a[1], a[2])
		else:
			stop_music(a[1])


func play_sfx(track: String) -> void:
	var info := track_info(track)
	if info.is_empty():
		return
	var p := _sfx[_next_sfx]
	_next_sfx = (_next_sfx + 1) % SFX_VOICES
	p.stream = GameData.audio(info["file"])
	p.play()
