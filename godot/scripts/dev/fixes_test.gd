extends Node
## Development (sweep 26, docs/sweeps.md): the field side of the "effects" fix (SystemsModel.
## fix_effects; the battle side is in the golden battles, tools/sweep/fixes_diff.mjs).
## Run: godot --headless --path godot -- --fixes-test=<state block, e.g. ../work/states/free.block>
## Every effect id 1-$6F used on the first party member with MP 1 of 999, the fix off and on: only
## 霊神石 (25: MP + 16, with the fix + 20) and 延寿丸 (30: MP + 16, with the fix + 999) may give
## another state block, and by exactly that.

signal finished(next: String, args: Dictionary)

const SYS := preload("res://scripts/systems/systems_model.gd")
const GameState := preload("res://scripts/events/game_state.gd")


func _ready() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fixes-test="):
			path = a.trim_prefix("--fixes-test=")
	var base := FileAccess.get_file_as_bytes(path).slice(0, 954)
	var fails := 0
	var changed: Array = []
	var keep := SYS.fix_effects
	for id in range(1, 0x70):
		var out: Array = []
		for fix: bool in [false, true]:
			var st := GameState.new(base.duplicate())
			var c: int = SYS.party(st)[0]
			var o := SYS.char_off(c)
			st.block[o + SYS.C_MAXMP] = 999 & 255
			st.block[o + SYS.C_MAXMP + 1] = 999 >> 8
			st.block[o + SYS.C_MP] = 1
			st.block[o + SYS.C_MP + 1] = 0
			SYS.fix_effects = fix
			SYS.effect(st, id, 2, {"targets": [0]})
			out.append([st.block.duplicate(), st.block[o + SYS.C_MP] | (st.block[o + SYS.C_MP + 1] << 8)])
		if out[0][0] != out[1][0]:
			changed.append(id)
			var want: Dictionary = {25: [17, 21], 30: [17, 999]}
			if not want.has(id) or out[0][1] != want[id][0] or out[1][1] != want[id][1]:
				fails += 1
				print("FAIL effect %d: MP %d without the fix, %d with it" % [id, out[0][1], out[1][1]])
			else:
				# nothing but the MP word
				var diff := 0
				for i in base.size():
					if out[0][0][i] != out[1][0][i]:
						diff += 1
				if diff > 2:
					fails += 1
					print("FAIL effect %d: %d bytes differ with the fix" % [id, diff])
	SYS.fix_effects = keep
	if changed != [25, 30]:
		fails += 1
		print("FAIL the fix changes effects %s, expected [25, 30]" % str(changed))
	print("fixes test: 111 effects, the fix changes %s, %d failed" % [str(changed), fails])
	Audio.quit(1 if fails else 0)
