extends RefCounted
## Development: what the game waits for from the player right now, for the bot (scripts/dev/bot.gd)
## to read. Each input point of the game (a click wait, a menu, a list, the battle command selector
## and target cursor) publishes a record while it waits: {kind, serial, ...} with its live cursor
## ("sel"). Only read by the bot; the game never looks at it. ctx: what a caller tells the next
## input point about itself (the battle's spell list ids, ...), merged into it and then cleared.

static var point: Dictionary = {}
static var ctx: Dictionary = {}
static var serial := 0


static func wait(p: Dictionary) -> Dictionary:
	serial += 1
	p["serial"] = serial
	p.merge(ctx)
	ctx = {}
	point = p
	return p


static func done(p: Dictionary) -> void:
	if point.get("serial", -1) == p.get("serial", -2):
		point = {}
