extends Node
## Development (sweep 30, docs/sweeps.md): the mouse hit tests of the menus, the lists with their
## scroll arrows and the battle targets, at every screen pixel around each window, against the
## reference geometry (node tools/sweep/hit_boxes.mjs <json>).
## Run: godot --headless --path godot -- --hit-test=<json>

signal finished(next: String, args: Dictionary)

const UiToolkit := preload("res://scripts/systems/ui_toolkit.gd")
const BattleScreen := preload("res://scripts/battle/battle_screen.gd")


func _ready() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hit-test="):
			path = a.trim_prefix("--hit-test=")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ui := UiToolkit.new(null)
	var fails := 0
	var pixels := 0
	var by := {}
	for c: Dictionary in data["cases"]:
		var box: Array = c["box"]
		var win := {}
		if c.has("win"):
			win = {"x": int(c["win"][0]), "y": int(c["win"][1]), "w": int(c["win"][2]), "h": int(c["win"][3])}
		var rl: Array = c["rle"]
		var k := 0
		var left := int(rl[1])
		var bad := 0
		var first := ""
		for y in range(int(box[1]), int(box[3])):
			for x in range(int(box[0]), int(box[2])):
				while left == 0:
					k += 2
					left = int(rl[k + 1])
				left -= 1
				var want := int(rl[k])
				var p := Vector2(x, y)
				var got := 0
				match c["kind"]:
					"menu":
						got = ui._menu_hit(win, {"header": int(c["m"]["header"]), "count": int(c["m"]["count"]), "width": int(c["m"]["width"])}, p)
					"list":
						got = ui._list_hit(win, {"header": int(c["g"]["header"]), "cols": int(c["g"]["cols"]), "width": int(c["g"]["width"])}, int(c["rows"]), p)
					"arrow":
						got = ui._arrow_hit(win, int(c["rows"]), p)
					"target":
						got = 0 if BattleScreen.target_box(int(c["at"][0]), int(c["at"][1])).has_point(Vector2i(x, y)) else -1
				pixels += 1
				if got != want:
					bad += 1
					if first == "":
						first = "pixel %d,%d: port %d, reference %d" % [x, y, got, want]
		by[c["kind"]] = int(by.get(c["kind"], 0)) + 1
		if bad:
			fails += 1
			if fails <= 12:
				print("FAIL %s %s %s: %d pixels differ; %s" % [c["kind"], c.get("name", str(c.get("at"))), JSON.stringify(c.get("m", c.get("g", c.get("rows", "")))), bad, first])
	print("hit test: %d cases %s, %d pixels, %d cases differ" % [data["cases"].size(), str(by), pixels, fails])
	Audio.quit(1 if fails else 0)
