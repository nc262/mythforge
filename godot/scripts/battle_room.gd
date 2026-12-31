class_name BattleRoom extends RefCounted
## What the player's own battle room holds: the creatures they have beaten, what they
## have done, and how they like it to look. It belongs to the player, not to a hero, so
## it goes on from tale to tale. `table_room.gd` builds it, `battle_room_view.gd` dresses it.
##
## Everything in it is won in a fight, and everything there is to win is in the lists here.

const FILE := "user://trophies.json"
## What a kind of creature stands on, by how many of it have fallen.
const PLINTHS := [[50, "gold", "e0b040"], [25, "silver", "b9c2cc"], [10, "bronze", "a9713c"], [1, "wood", "5a3c26"]]

## deed -> [its name, how it is won]
const DEEDS := {
	"first": ["First Blood", "Win a fight"],
	"unhurt": ["Not a Scratch", "Win, and end the fight unhurt"],
	"thread": ["By a Thread", "Win with a tenth of your health or less"],
	"giant": ["Giant-Killer", "Bring down something large"],
	"many": ["Against the Odds", "Win against five or more"],
	"mercy": ["A Better Way", "Win a fight where a foe yields or flees"],
	"ten": ["Veteran", "Win 10 fights"],
	"fifty": ["Champion", "Win 50 fights"],
	"hundred": ["Legend", "Win 100 fights"],
}

## What can be changed, and the choices: [name, fights you must have won, what the room makes
## of it]. The first of each is what you start with, and "the world's own" is steel and neon in
## a world of steel and neon.
const LOOKS := {
	"walls": ["Walls", [["The world's own", 0, ["stonewall", "5a5048"]], ["Timber", 0, ["boards", "6b4a30"]], ["Red brick", 3, ["brick", "7c4a3a"]],
		["Green plaster", 6, ["plaster", "3f5345"]], ["Blue plaster", 12, ["plaster", "34465e"]], ["Crypt stone", 25, ["crypt", "565a60"]]]],
	"wood": ["Wood", [["The world's own", 0, "54381f"], ["Oak", 0, "8a6238"], ["Cherry", 4, "6e2f22"], ["Ebony", 10, "241d1c"], ["Driftwood", 18, "8b8578"]]],
	"cloth": ["Colours", [["Crimson", 0, "7c1f24"], ["Royal blue", 0, "21407c"], ["Forest", 2, "27502f"], ["Purple", 8, "4b2a6b"], ["Cloth of gold", 30, "b3862e"]]],
	"sky": ["Windows", [["Night", 0, "16294a"], ["Dusk", 0, "6b3423"], ["Dawn", 5, "7d6a72"], ["Green lights", 15, "12503f"], ["Blood moon", 40, "5c1016"]]],
	"light": ["Flames", [["The world's own", 0, "ffa450"], ["White flame", 7, "ffe6c4"], ["Witch-light", 14, "58a8ff"], ["Dragonfire", 35, "62e06a"]]],
}
## Where one beaten creature can stand on its own, larger than the rest.
const PLACES := {"mantel": "Over the fire", "left": "On the table, left", "right": "On the table, right"}

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = {"wins": 0, "kills": {}, "deeds": {}, "look": {}, "places": {}}
		if not _testing() and FileAccess.file_exists(FILE):
			var was = JSON.parse_string(FileAccess.get_file_as_string(FILE))
			if was is Dictionary:
				for k in _data:
					if typeof(was.get(k)) == typeof(_data[k]) or (k == "wins" and was.get(k) is float):
						_data[k] = was[k]
			else:      # spoiled: never written over, so nothing won is lost for good
				DirAccess.copy_absolute(FILE, FILE + ".broken")
	return _data


## A test wins fights nobody fought: they stay out of the player's file.
static func _testing() -> bool:
	return Api.test_mode or GameState._harness


static func save() -> void:
	if _testing():
		return
	var f := FileAccess.open(FILE + ".new", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data(), "\t"))
	f.close()
	DirAccess.rename_absolute(FILE + ".new", FILE)


## A fight is over. Returns what is new in the room, in words.
## `foes` = the enemies as the fight left them; `hp` and `of` = the hero's.
static func after(foes: Array, won: bool, hp: int, of: int, body: Callable, figure: Callable) -> Array[String]:
	var d := data()
	var news: Array[String] = []
	var fell: Array = foes.filter(func(m): return int(m.get("hp", 1)) <= 0 and not m.has("gone"))
	for m in fell:
		var f: Dictionary = figure.call(m)      # {key, name, path, tint}
		var k: Dictionary = d["kills"].get(f["key"], {"n": 0})
		var was := plinth(int(k["n"]))
		k.merge({"name": f["name"], "path": f["path"], "tint": f["tint"]}, true)
		k["n"] = int(k["n"]) + 1
		d["kills"][f["key"]] = k
		var now := plinth(int(k["n"]))
		if int(k["n"]) == 1:
			news.append("%s now stands on your shelf." % _a(str(f["name"])))
		elif now[1] != was[1]:
			news.append("%d %s: yours stands on %s now." % [int(k["n"]), str(f["name"]) + " beaten", now[1]])
	if won:
		d["wins"] = int(d["wins"]) + 1
		var n := int(d["wins"])
		for row in [["first", true], ["unhurt", hp >= of], ["thread", hp > 0 and hp * 10 <= of], ["giant", fell.any(func(m): return int(body.call(m)["span"]) > 1)],
				["many", foes.size() >= 5], ["mercy", foes.any(func(m): return m.has("gone"))], ["ten", n >= 10], ["fifty", n >= 50], ["hundred", n >= 100]]:
			if bool(row[1]) and not d["deeds"].has(row[0]):
				d["deeds"][row[0]] = n
				news.append("Trophy: %s. %s." % [DEEDS[row[0]][0], DEEDS[row[0]][1]])
		for part in LOOKS:
			for c in LOOKS[part][1]:
				if int(c[1]) == n:
					news.append("New for your battle room: %s (%s)." % [c[0], str(LOOKS[part][0]).to_lower()])
	if won or not fell.is_empty():
		save()
	return news


static func _a(nm: String) -> String:
	return ("An " if nm.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "A ") + nm


static func plinth(n: int) -> Array:
	for p in PLINTHS:
		if n >= int(p[0]):
			return p
	return PLINTHS.back()


## The choice made for this part of the room: [name, wins, value].
static func look(part: String) -> Array:
	var all: Array = LOOKS[part][1]
	var i := int(data()["look"].get(part, 0))
	return all[i] if i >= 0 and i < all.size() and open(all[i]) else all[0]


## Left as the world has it?
static func own(part: String) -> bool:
	return look(part) == LOOKS[part][1][0]


static func open(choice: Array) -> bool:
	return int(data()["wins"]) >= int(choice[1])


static func choose(part: String, i: int) -> bool:
	if not open(LOOKS[part][1][i]):
		return false
	data()["look"][part] = i
	save()
	return true


## The creatures beaten, the most beaten first.
static func beaten() -> Array:
	var out: Array = data()["kills"].keys()
	out.sort_custom(func(a, b): return int(data()["kills"][a]["n"]) > int(data()["kills"][b]["n"]))
	return out


## Who stands in a place of honour, "" for nobody.
static func honoured(place: String) -> String:
	var k := str(data()["places"].get(place, ""))
	return k if data()["kills"].has(k) else ""


static func honour(place: String, key: String) -> void:
	data()["places"][place] = key
	save()


## A figure's file, if it is one the game or its sculptor made and is still there.
static func figure(key: String) -> String:
	var path := str(data()["kills"].get(key, {}).get("path", ""))
	if not (path.begins_with("res://assets3d/sculpts/") or path.begins_with("user://worlds/")) or path.contains(".."):
		return ""
	return path if ResourceLoader.exists(path) else ""


static func sig() -> int:
	return data().hash()
