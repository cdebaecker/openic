extends Control
## Development (sweep 20, docs/sweeps.md): the cutscene player (scripts/screens/cutscene.gd) on
## every step group of the opening and the ending, against the reference replayer's state
## (node tools/sweep/cutscene_player.mjs <dir>).
## Run: godot --headless --path godot -- --cutscene-player-test=<dir>
##   state      after each group: the four graphic pages (MD5), the CRTC registers the display
##              reads, the video controller's, the palette, the contrast
##   resources  every picture, music and sound a timeline names is in the game data
##   narration  the ending's translated narration, English and French: as many parts as the
##              Japanese has, each within the rows the player gives it, 46 cells wide; the speakers within their
##              12 cells
##   hd pages   with --upscaler=hd (and the pictures built): every texel of the HD pages is of
##              the index under it, every 1 000 groups
##   subtitles  the opening's: ordered, inside the timeline, both languages, within the screen

signal finished(next: String, args: Dictionary)

const Cutscene := preload("res://scripts/screens/cutscene.gd")
const TextPlane := preload("res://scripts/cutscene/text_plane.gd")
## The CRTC registers the player's display reads: horizontal timing (width), text scroll, page
## scrolls, memory mode
const CRTC := [2, 3, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20]

var _fails := 0
var _checks := 0
var _shown := {}
var _hd_texels := 0


func _ready() -> void:
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cutscene-player-test="):
			dir = a.trim_prefix("--cutscene-player-test=")
	for name: String in ["opening", "ending"]:
		var ref: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(name + ".json")))
		if not ref is Dictionary:
			_check(false, name, "no reference file in " + dir)
			continue
		await _state(name, ref["groups"])
		_content(name)
	if _hd_texels > 0:
		print("HD pages on: %d HD texels checked against the index pages" % _hd_texels)
	print("cutscene player test: %d checks, %d failed" % [_checks, _fails])
	Audio.quit(1 if _fails else 0)


func _check(ok: bool, kind: String, what: String) -> void:
	_checks += 1
	if ok:
		return
	_fails += 1
	_shown[kind] = int(_shown.get(kind, 0)) + 1
	if _shown[kind] <= 12:
		print("FAIL %s: %s" % [kind, what])


func _md5(img: Image) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(img.get_data())
	return h.finish().hex_encode()


func _state(name: String, groups: Array) -> void:
	var c: Control = Cutscene.new()
	c.setup({"name": name})
	add_child(c)
	c.set_process(false)
	await get_tree().process_frame
	_check(c._steps.size() == groups.size(), name, "%d step groups, the reference has %d" % [c._steps.size(), groups.size()])
	var want := {"crtc": [], "vc": [], "gpal": [], "contrast": 15}
	var want_pages := ["", "", "", ""]
	var have_pages := ["", "", "", ""]
	for p in 4:
		have_pages[p] = _md5(c._vram.pages[p])
	for i in mini(c._steps.size(), groups.size()):
		var g: Dictionary = groups[i]
		var step: Dictionary = c._steps[i]
		var at := "%s f%d" % [name, int(step["f"])]
		_check(int(step["f"]) == int(g["f"]), name, "group %d at f%d, reference f%d" % [i, int(step["f"]), int(g["f"])])
		for op in step["do"]:
			c._apply(op)
		for k: String in ["crtc", "vc", "gpal", "contrast"]:
			if g.has(k):
				want[k] = g[k]
		for p: String in g.get("pages", {}):
			want_pages[int(p)] = g["pages"][p]
		for p in 4:
			if c._vram._dirty[p]:
				have_pages[p] = _md5(c._vram.pages[p])
				c._vram._dirty[p] = false
			_check(have_pages[p] == want_pages[p], name + " pages", "%s: page %d differs" % [at, p])
			if have_pages[p] != want_pages[p]:
				want_pages[p] = have_pages[p]   # (reported once, where it starts)
				have_pages[p] = ""
				c._vram._dirty[p] = true
		for r: int in CRTC:
			_check(c._crtc[r] == int(want["crtc"][r]), name + " crtc", "%s: R%d = %d, reference %d" % [at, r, c._crtc[r], int(want["crtc"][r])])
		for r in 3:
			_check(c._vc[r] == int(want["vc"][r]), name + " vc", "%s: VC R%d = %d, reference %d" % [at, r, c._vc[r], int(want["vc"][r])])
		_check(c._vram.mode4 == (((int(want["crtc"][20]) >> 8) & 4) != 0), name + " mode", at + ": memory mode")
		for e in 16:
			var col: Color = c._gpal[e]
			var w: Array = want["gpal"][e]
			_check(col.r8 == int(w[0]) and col.g8 == int(w[1]) and col.b8 == int(w[2]), name + " palette",
				"%s: entry %d = %d,%d,%d, reference %s" % [at, e, col.r8, col.g8, col.b8, w])
		_check(c._contrast == int(want["contrast"]), name + " contrast", "%s: %d, reference %d" % [at, c._contrast, int(want["contrast"])])
		if c._vram.hd and (i % 1000 == 999 or i == groups.size() - 1):
			_hd_pages(c, at)
		if i % 500 == 0:
			await get_tree().process_frame
	_resources(name, c)
	Audio.stop_music()
	c.queue_free()
	await get_tree().process_frame


## With HD art (--upscaler=hd): the HD pages are copied alongside the index pages. Every HD texel
## must be of the index under it (alpha 32 + index, + 16 masked; 0 = none: the shader then draws
## the index), or the HD picture would show another colour than the screen.
func _hd_pages(c: Control, at: String) -> void:
	for p in 4:
		var idx: PackedByteArray = c._vram.pages[p].get_data()
		var hd: PackedByteArray = c._vram.hd_pages[p].get_data()
		var bad := 0
		var texels := 0
		for y in 1024:
			var row := (y >> 1) * 512
			var o := y * 4096 + 3
			for x in 1024:
				var a := hd[o + x * 4]
				if a != 0:
					texels += 1
					if a < 32 or a > 63 or ((a - 32) & 15) != idx[row + (x >> 1)]:
						bad += 1
		_hd_texels += texels
		_check(bad == 0, at.get_slice(" ", 0) + " hd pages", "%s: page %d: %d of %d HD texels are not of the index under them" % [at, p, bad, texels])


func _resources(name: String, c: Control) -> void:
	for step: Dictionary in c._steps:
		for op: Dictionary in step["do"]:
			match op["op"]:
				"loadPic", "loadGrp":
					var rel := "pic/%s.idx.png" % str(op["file"]).replace("\\", "/").get_basename()
					_check(GameData.exists(rel), name + " resources", "picture %s not in the game data" % rel)
				"zmusic":
					for k: String in ["music", "adpcm"]:
						if op.has(k) and int(op["fn"]) in [0x11, 0x13]:
							var item: String = c._music_by_source.get(str(op[k]).replace("\\", "/").to_upper(), "")
							_check(item != "" and not Audio.track_info(item).is_empty(), name + " resources",
								"f%d: %s %s has no audio item" % [int(step["f"]), k, op[k]])


func _cells(s: String) -> int:
	var n := 0
	for ch in s:
		n += TextPlane.cell_width(ch)
	return n


func _content(name: String) -> void:
	var data: Dictionary = GameData.json("cutscenes/%s.json" % name)
	var steps: Array = data["steps"]
	var keep := GameText.language
	for lang: String in ["en", "fr"]:
		GameText.language = lang
		for step: Dictionary in steps:
			for op: Dictionary in step["do"]:
				if op["op"] == "narration":
					_narration(name, lang, op)
				elif op["op"] == "text" and op["name"] == "B_PUTMES" and int(op["x"]) == 0 \
						and int(op["y"]) in [Cutscene.NARRATION_ROW - 1, Cutscene.NARRATION_ROW] \
						and not str(op["text"]).strip_edges().replace("　", "").is_empty():
					var speaker := GameText.name_of(str(op["text"]))
					_check(_cells(speaker) <= 12, name + " speaker", "%s: \"%s\" is %d cells, 12 at most" % [lang, speaker, _cells(speaker)])
	GameText.language = keep
	var path := "text/%s_subtitles.json" % name
	if not GameData.exists(path):
		return
	var first := int(steps[0]["f"])
	var last := int(steps[-1]["f"]) + int(float(data.get("recorded", {}).get("frameRate", 55.458)))
	var end := -1.0
	var label := Label.new()
	label.add_theme_font_override("font", GameText.font)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_constant_override("line_spacing", -2)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size = Vector2(752, 0)
	add_child(label)
	for l: Dictionary in GameData.json(path).get("lines", []):
		var at := "%s subtitle f%d" % [name, int(l["from"])]
		_check(float(l["from"]) < float(l["to"]), name + " subtitles", at + ": ends before it starts")
		_check(float(l["from"]) >= end, name + " subtitles", at + ": starts before the one before ends")
		_check(float(l["from"]) >= first and float(l["to"]) <= last, name + " subtitles", at + ": outside the timeline")
		end = float(l["to"])
		for lang: String in ["en", "fr"]:
			var text := str(l.get(lang, ""))
			_check(text != "", name + " subtitles", "%s: no %s text" % [at, lang])
			label.text = text
			label.size = Vector2(752, 0)
			var h := label.get_combined_minimum_size().y
			_check(h <= 3 * 16, name + " subtitles", "%s (%s): %d pixels high, three lines at most: %s" % [at, lang, h, text])
	label.queue_free()


func _narration(name: String, lang: String, op: Dictionary) -> void:
	var id := str(op.get("id", ""))
	var at := "%s narration %s (%s)" % [name, id, lang]
	_check(id != "" and GameText.has_translation(id), name + " narration", at + ": no translation")
	if id == "" or not GameText.has_translation(id):
		return
	var tr: Array = Cutscene._segments(GameText.message(id))
	var ja: Array = Cutscene._segments(str(op.get("text", "")))
	# (a part with nothing printed in it: the text after the last clear)
	var count := func(parts: Array) -> int:
		var n := 0
		for s: String in parts:
			if s.strip_edges() != "":
				n += 1
		return n
	_check(count.call(tr) == count.call(ja), name + " narration", "%s: %d parts, the Japanese has %d" % [at, count.call(tr), count.call(ja)])
	for k in tr.size():
		if k < ja.size() and str(ja[k]).strip_edges() == "" and str(tr[k]).strip_edges() != "":
			_check(false, name + " narration", "%s: part %d has text where the Japanese has none (never shown)" % [at, k])
		var lines: PackedStringArray = Cutscene._wrap(tr[k])
		_check(lines.size() <= Cutscene.NARRATION_MAX_ROWS, name + " narration", "%s: part %d takes %d rows: %s" % [at, k, lines.size(), tr[k]])
		for line in lines:
			_check(_cells(line) <= Cutscene.NARRATION_WIDTH, name + " narration", "%s: a row of %d cells: %s" % [at, _cells(line), line])
