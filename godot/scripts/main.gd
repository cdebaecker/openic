extends Node
## Top-level flow: splash (credit and disclaimer required by the rights holder, see
## PERMISSION.md) -> game data check -> title. Each screen is a node that emits `finished`
## with the name of the next screen.

const SCREENS := {
	"splash": preload("res://scripts/screens/splash.gd"),
	"missing_data": preload("res://scripts/screens/missing_data.gd"),
	"title": preload("res://scripts/screens/title.gd"),
	"options": preload("res://scripts/screens/options.gd"),
	"cutscene": preload("res://scripts/screens/cutscene.gd"),
	"map_viewer": preload("res://scripts/screens/map_viewer.gd"),
	"field": preload("res://scripts/screens/field.gd"),
	"field_test": preload("res://scripts/dev/field_trace_test.gd"),
	"field_render_test": preload("res://scripts/dev/field_render_test.gd"),
	"message_test": preload("res://scripts/dev/message_test.gd"),
	"vm_test": preload("res://scripts/dev/vm_test.gd"),
	"cutscene_test": preload("res://scripts/dev/cutscene_test.gd"),
	"disk_files": preload("res://scripts/dev/disk_files.gd"),
	"ui_fit": preload("res://scripts/dev/ui_fit.gd"),
	"battle_fit": preload("res://scripts/dev/battle_fit.gd"),
	"systems_test": preload("res://scripts/dev/systems_test.gd"),
	"battle_test": preload("res://scripts/dev/battle_test.gd"),
	"ui_test": preload("res://scripts/dev/ui_test.gd"),
	"battle_arena_test": preload("res://scripts/dev/battle_arena_test.gd"),
	"settings_test": preload("res://scripts/dev/settings_test.gd"),
	"cutscene_player_test": preload("res://scripts/dev/cutscene_player_test.gd"),
	"hd_test": preload("res://scripts/dev/hd_test.gd"),
	"arrivals_test": preload("res://scripts/dev/arrivals_test.gd"),
	"fixes_test": preload("res://scripts/dev/fixes_test.gd"),
	"field_actors_test": preload("res://scripts/dev/field_actors_test.gd"),
	"hit_test": preload("res://scripts/dev/hit_test.gd"),
}

const TESTS := {
	"--field-test=": "field_test", "--vm-test=": "vm_test", "--battle-arena-test=": "battle_arena_test",
	"--ui-test=": "ui_test", "--systems-test=": "systems_test", "--battle-test=": "battle_test",
	"--message-test=": "message_test", "--field-render-test=": "field_render_test",
	"--cutscene-test=": "cutscene_test", "--disk-files=": "disk_files",
	"--ui-fit=": "ui_fit", "--battle-fit=": "battle_fit", "--settings-test": "settings_test",
	"--cutscene-player-test=": "cutscene_player_test", "--hd-test=": "hd_test", "--arrivals-test=": "arrivals_test", "--fixes-test=": "fixes_test", "--field-actors-test=": "field_actors_test", "--hit-test=": "hit_test",
}

const UpscaleShader := preload("res://shaders/upscale.gdshader")
const HdArt := preload("res://scripts/hd/hd_art.gd")

var _screen: Node = null
## The screens draw into a 768x512 viewport, shown at the window's size through the upscaling
## shader (Settings.upscaler). The root keeps the input and forwards it.
var _vp := SubViewport.new()
var _view := TextureRect.new()


func _ready() -> void:
	if "--hd-build" in OS.get_cmdline_user_args():
		# the helper process building the HD art (scripts/hd/hd_art.gd start_build)
		add_child(preload("res://scripts/hd/hd_build.gd").new())
		return
	_vp.size = Vector2i(768, 512)
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_vp.gui_embed_subwindows = true
	_vp.handle_input_locally = false
	add_child(_vp)
	_view.texture = _vp.get_texture()
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE   # the viewport is 2x with HD art
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.size = Vector2(768, 512)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.material = ShaderMaterial.new()
	_view.material.shader = UpscaleShader
	_view.material.set_shader_parameter("screen", _vp.get_texture())
	add_child(_view)
	Settings.display_changed.connect(_apply_upscaler)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--upscaler="):
			# Development: an upscaler for this run only (screenshots)
			Settings.upscaler = arg.trim_prefix("--upscaler=")
		elif arg.begins_with("--language="):
			GameText.language = arg.trim_prefix("--language=")   # development: for this run only
	_apply_upscaler()
	var Autopilot := preload("res://scripts/dev/autopilot.gd")
	if Autopilot.requested() != "":
		add_child(Autopilot.new())
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--field-shot="):
			show_screen("map_viewer")
			return
		if arg.begins_with("--field-start="):
			# Development: start the field on a map with the party at x,y, e.g. A00@142,7
			var spec := arg.trim_prefix("--field-start=")
			var xy := spec.get_slice("@", 1).split(",")
			var p := Vector2i(xy[0].to_int(), xy[1].to_int())
			var party := [{"x": p.x, "y": p.y, "facing": 0}, {"x": p.x, "y": p.y + 1, "facing": 0, "h": 2},
				{"x": p.x, "y": p.y + 2, "facing": 0, "h": 2}]
			show_screen("field", {"map": spec.get_slice("@", 0), "party": party, "view": p - Vector2i(11, 10)})
			return
		if arg.begins_with("--screen="):
			# Development: start on a screen (title, options, ...)
			show_screen(arg.trim_prefix("--screen="))
			return
		if arg.begins_with("--quick-test="):
			# Development: quick save and load at every step of a walk (scripts/dev/quick_test.gd)
			add_child(preload("res://scripts/dev/quick_test.gd").new())
			return
		if arg.begins_with("--soak-test="):
			# Development: a long run watching the Performance monitors (scripts/dev/soak_test.gd)
			add_child(preload("res://scripts/dev/soak_test.gd").new())
			return
		if arg == "--bot":
			# Development: a bot playing the whole game through the input actions (scripts/dev/bot.gd)
			add_child(preload("res://scripts/dev/bot.gd").new())
			return
		if arg == "--flow-test":
			# Development: the flows between screens (scripts/dev/flow_test.gd)
			add_child(preload("res://scripts/dev/flow_test.gd").new())
			return
		if arg == "--data-sweep":
			# Development: load every map and report what does not (scripts/dev/data_sweep.gd)
			add_child(preload("res://scripts/dev/data_sweep.gd").new())
			return
		if arg == "--load-menu":
			# Development: the title's "Continue" (the load menu first)
			show_screen("field", {"load_menu": true})
			return
		if arg == "--new-game":
			# Development: the title's "Start from the beginning"
			show_screen("field", {"new_game": true})
			return
		if arg.begins_with("--load-block="):
			# Development: start from a saved game block (e.g. extracted from an emulator state)
			show_screen("field", {"block": arg.trim_prefix("--load-block=")})
			return
		var test := _test_screen(arg)
		if test != "":
			show_screen(test)
			return
	show_screen("splash")


## The unattended test screens by command-line argument.
func _test_screen(arg: String) -> String:
	for prefix: String in TESTS:
		if arg.begins_with(prefix):
			return TESTS[prefix]
	return ""


func show_screen(screen_name: String, args := {}) -> void:
	if _screen:
		_screen.queue_free()
	if screen_name != "splash" and not GameData.available():
		screen_name = "missing_data"
	var screen: Node = SCREENS[screen_name].new()
	if screen.has_method("setup"):
		screen.setup(args)
	screen.finished.connect(show_screen)
	_screen = screen
	_vp.add_child(screen)


## HD art (scripts/hd/hd_art.gd) draws at 2x: the viewport is then 1536x1024 showing the same
## 768x512 screen, and the shader only smooths it to the window's size.
func _apply_upscaler() -> void:
	var hd := Settings.upscaler == "hd"
	var size := Vector2i(768, 512) * (HdArt.SCALE if hd and HdArt.built() else 1)
	if _vp.size != size:
		_vp.size = size
		_vp.size_2d_override = Vector2i(768, 512) if size.x > 768 else Vector2i.ZERO
		_vp.size_2d_override_stretch = size.x > 768
	# without the pictures (not built yet) the HD choice shows the screen smoothed
	_view.material.set_shader_parameter("mode", 1 if hd and size.x == 768 else
		maxi(Settings.UPSCALERS.find(Settings.upscaler), 0))


func _input(event: InputEvent) -> void:
	if not _vp.is_inside_tree():
		return   # (the HD art helper process has no screens)
	# the window and the screens share the 768x512 coordinates
	_vp.push_input(event, true)
