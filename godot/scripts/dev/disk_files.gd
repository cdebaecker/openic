extends Node
## Development: the files the port's disk reader (scripts/systems/disk_image.gd) finds in X68000
## disk images, in the format of tools/sweep/disk_files.mjs (the emulator's reader) to compare.
## Run: godot --headless --path godot -- --disk-files=<image>,<image>...

signal finished(next: String, args: Dictionary)

const DiskImage := preload("res://scripts/systems/disk_image.gd")


func _ready() -> void:
	var list := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--disk-files="):
			list = arg.trim_prefix("--disk-files=").split(",")
	for k in list.size():
		var files := DiskImage.files(FileAccess.get_file_as_bytes(list[k]))
		var out := PackedStringArray()
		for name: String in files:
			var b: PackedByteArray = files[name]
			var hex := ""
			for i in name.length():
				hex += "%02x" % (name.unicode_at(i) & 0xff)
			var ctx := HashingContext.new()
			ctx.start(HashingContext.HASH_MD5)
			if not b.is_empty():
				ctx.update(b)
			out.append("%d %s %d %s" % [k, hex, b.size(), ctx.finish().hex_encode()])
		out.sort()
		print("\n".join(out))
	get_tree().quit()
