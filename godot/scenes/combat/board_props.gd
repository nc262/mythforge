extends RefCounted
## The things on a battlefield: every world's own barrels, cars, gravestones and
## trees, standing on the squares whose rules they show.
##
## The engine owns the ROLES (`Combat.ROLES`: what blocks, what slows, what hides
## you). A world only decides what each role LOOKS like, from the closed lists
## below, so a neon street and a tavern are the same rules in different clothes.
##
## To add an object: a name in WORDS, its models in MODEL (or a `_name` function
## that draws it), and a place in KIT. Models are in `assets3d/battlefield/`, all
## CC0; anything is scaled to fit its square, so a new file needs no measuring.
##
## One square is one unit. Everything stands on y = 0 around the square's centre.

## object -> what the player is told it is
const WORDS := {
	"barrels": "Barrels", "crates": "Stacked crates", "sacks": "Sacks and stores", "cart": "Market cart", "bookcase": "Bookcase",
	"workbench": "Workbench", "anvil": "Anvil", "table": "Table", "table_over": "Overturned table", "bench": "Piled benches",
	"post": "Timber post", "column": "Stone column", "neon_column": "Light column", "pipe_column": "Steam pipe",
	"obelisk": "Obelisk", "runestone": "Runestone", "grave": "Gravestone", "coffin": "Coffin", "crypt": "Tomb",
	"oak": "Tree", "pine": "Pine", "palm": "Palm", "dead_tree": "Dead tree", "crystal": "Crystal growth", "hedge": "Hedge",
	"rock": "Boulder", "crag": "Rock face", "slab": "Broken concrete", "log": "Fallen log", "splinters": "Smashed furniture",
	"bush": "Undergrowth", "reeds": "Reeds", "drift": "Snowdrift", "rubble": "Rubble", "scrap": "Scrap heap", "stones": "Loose stones",
	"car": "Parked car", "dumpster": "Dumpster", "vending": "Vending machine", "barrier": "Concrete barrier", "locker": "Lockers",
	"container": "Cargo container", "pod": "Cargo crate", "desk": "Desk", "console": "Console", "boiler": "Boiler", "gears": "Gear pile",
	"home_shelf": "Bookcase", "fridge": "Fridge", "sofa": "Sofa", "home_table": "Table", "boxes": "Stacked boxes",
	"rowboat": "Beached rowboat", "cannon": "Cannon", "woodpile": "Woodpile", "fire": "Fire pit", "brazier": "Brazier",
}

## role -> family -> the objects it may be. "_" is every family not named;
## "<family>_in" is that family under a roof.
const KIT := {
	"crates": {"_": ["crates", "barrels", "sacks"], "fantasy_in": ["barrels", "crates", "bookcase", "sacks"],
		"cyber": ["vending", "dumpster", "pod"], "cyber_in": ["vending", "locker", "pod"],
		"everyday": ["dumpster", "hedge", "vending", "hedge"], "everyday_in": ["home_shelf", "fridge", "boxes"],
		"space": ["pod", "locker", "console"], "steam": ["boiler", "crates", "barrels", "anvil"], "pirate": ["barrels", "crates", "cannon"],
		"horror": ["grave", "crypt", "grave"], "horror_in": ["coffin", "bookcase", "column"], "norse": ["woodpile", "barrels", "runestone"], "norse_in": ["barrels", "woodpile", "crates"]},
	"wreck": {"_": ["cart"], "cyber": ["car"], "everyday": ["car"], "space": ["container"], "pirate": ["rowboat"], "norse": ["rowboat"]},
	"thicket": {"_": ["oak", "oak", "pine"], "cyber": ["container"], "everyday": ["oak", "hedge"], "space": ["crystal"],
		"pirate": ["palm"], "horror": ["dead_tree"], "norse": ["pine"]},
	"boulder": {"_": ["rock"], "cyber": ["slab"], "space": ["rock", "crystal"]},
	"outcrop": {"_": ["crag"]},
	"pillar": {"_": ["post"], "cyber": ["neon_column"], "space": ["neon_column"], "steam": ["pipe_column"], "horror": ["column"]},
	"statue": {"_": ["obelisk"], "norse": ["runestone"]},
	"table": {"_": ["table", "table_over", "bench"], "steam": ["workbench", "table", "table_over"], "cyber": ["barrier"], "cyber_in": ["desk", "desk", "sofa"], "space": ["desk", "console"],
		"everyday": ["barrier"], "everyday_in": ["home_table", "sofa"]},
	"rubble": {"_": ["rubble"], "cyber": ["scrap"], "steam": ["gears", "rubble"], "space": ["scrap"]},
	"debris": {"_": ["log"], "_in": ["splinters"], "cyber": ["scrap"], "space": ["scrap"], "steam": ["scrap", "log"]},
	"undergrowth": {"_": ["bush"]},
	"reeds": {"_": ["reeds"]},
	"snowdrift": {"_": ["drift"]},
	"scree": {"_": ["stones"]},
	"firepit": {"_": ["fire"], "cyber": ["brazier"], "space": ["console"], "everyday_in": ["home_table"]},
	"brazier": {"_": ["brazier"]},
}

## object -> the ways it can look, each a list of pieces:
## [model, across, down, how much of a square it may fill, tallest, turn, roll]
const MODEL := {
	"barrels": [[["fantasy/Barrel", -0.24, -0.16, 0.58, 0.85], ["fantasy/Barrel", 0.26, -0.1, 0.54, 0.8], ["fantasy/Barrel_Apples", 0.02, 0.3, 0.52, 0.7]],
		[["fantasy/Barrel_Holder", 0.0, 0.0, 1.15, 1.1]]],
	"crates": [[["fantasy/Crate_Wooden", -0.14, -0.08, 0.8, 0.9, 8], ["fantasy/FarmCrate_Carrot", 0.24, 0.32, 0.46, 0.5, -20], ["fantasy/Crate_Metal", 0.3, -0.2, 0.4, 0.5, 30]],
		[["fantasy/Crate_Wooden", 0.08, -0.04, 0.88, 0.95, -6], ["fantasy/FarmCrate_Apple", -0.28, 0.32, 0.44, 0.5, 14]]],
	"sacks": [[["fantasy/Crate_Wooden", 0.12, -0.12, 0.66, 0.8, 12], ["fantasy/Bag", -0.26, 0.16, 0.5, 0.5], ["fantasy/Pouch_Large", 0.2, 0.34, 0.3, 0.32]]],
	"cart": [[["fantasy/Stall_Cart_Empty", 0.0, 0.0, 1.0, 1.35]]],
	"bookcase": [[["fantasy/Bookcase_2", 0.0, -0.1, 0.98, 1.4]], [["fantasy/Cabinet", 0.0, -0.1, 0.98, 1.3]]],
	"workbench": [[["fantasy/Workbench", 0.0, 0.0, 1.0, 1.0]], [["fantasy/Workbench_Drawers", 0.0, 0.0, 1.0, 1.0]]],
	"anvil": [[["fantasy/Anvil_Log", 0.0, 0.0, 0.8, 0.85], ["fantasy/Bucket_Metal", 0.34, 0.3, 0.3]]],
	"table": [[["fantasy/Table_Large", 0.0, -0.15, 1.3, 0.52, 0], ["fantasy/Table_Large", 0.0, 0.15, 1.3, 0.52, 180], ["fantasy/Stool", -0.26, 0.5, 0.26, 0.32], ["fantasy/Stool", 0.28, -0.46, 0.26, 0.32]],
		[["fantasy/Table_Large", 0.0, -0.15, 1.3, 0.52, 0], ["fantasy/Table_Large", 0.0, 0.15, 1.3, 0.52, 180], ["fantasy/Chair_1", 0.1, 0.48, 0.38, 0.6, 170]]],
	"table_over": [[["fantasy/Table_Large", 0.0, 0.05, 1.35, 0.7, 6, 90], ["fantasy/Stool", 0.3, 0.38, 0.24, 0.3, 0, 90]]],
	"bench": [[["fantasy/Bench", 0.0, -0.1, 1.3, 0.5, 0, 90], ["fantasy/Bench", 0.04, -0.1, 1.25, 0.5, 8, 0, 0.24], ["fantasy/Bucket_Wooden_1", 0.28, 0.3, 0.3, 0.32]]],
	"column": [[["grave/pillar-large", 0.0, 0.0, 0.72, 1.6]], [["grave/column-large", 0.0, 0.0, 0.72, 1.6]]],
	"obelisk": [[["grave/pillar-obelisk", 0.0, 0.0, 0.8, 1.6]], [["grave/cross-column", 0.0, 0.0, 0.8, 1.5]]],
	"grave": [[["grave/gravestone-round", 0.0, -0.05, 0.9, 0.85]], [["grave/gravestone-cross-large", 0.0, 0.0, 0.9, 1.05]], [["grave/gravestone-decorative", 0.0, 0.0, 0.9, 0.9]],
		[["grave/gravestone-broken", 0.0, 0.0, 0.9, 0.8]]],
	"coffin": [[["grave/altar-stone", 0.0, 0.0, 0.95, 0.5], ["grave/coffin-old", 0.0, 0.0, 0.7, 0.8, 90, 0, 0.45]]],
	"crypt": [[["grave/crypt-small", 0.0, 0.0, 1.0, 1.3]]],
	"oak": [[["nature/CommonTree_1", 0.0, 0.0, 1.5, 2.1]], [["nature/CommonTree_2", 0.0, 0.0, 1.5, 2.1]], [["nature/CommonTree_3", 0.0, 0.0, 1.5, 2.1]]],
	"pine": [[["nature/Pine_1", 0.0, 0.0, 1.4, 2.2]], [["nature/Pine_2", 0.0, 0.0, 1.4, 2.2]], [["nature/Pine_3", 0.0, 0.0, 1.4, 2.2]]],
	"palm": [[["pirate/palm-detailed-bend", 0.0, 0.0, 1.35, 1.7]], [["pirate/palm-detailed-straight", 0.0, 0.0, 1.35, 1.8]]],
	"dead_tree": [[["nature/DeadTree_1", 0.0, 0.0, 1.5, 2.1]], [["nature/DeadTree_2", 0.0, 0.0, 1.5, 2.1]], [["nature/DeadTree_3", 0.0, 0.0, 1.5, 2.1]]],
	"rock": [[["nature/Rock_Medium_1", 0.0, 0.0, 1.08, 0.95]], [["nature/Rock_Medium_2", 0.0, 0.0, 1.08, 0.95]], [["nature/Rock_Medium_3", 0.0, 0.0, 1.08, 0.95]]],
	"crag": [[["nature/Rock_Medium_1", 0.0, 0.0, 1.5, 1.25]], [["nature/Rock_Medium_2", 0.0, 0.0, 1.5, 1.4]], [["nature/Rock_Medium_3", 0.0, 0.0, 1.5, 1.1]]],
	"log": [[["survival/tree-log", 0.0, 0.0, 1.2, 0.4, 4]], [["survival/resource-wood", 0.0, 0.1, 1.2, 0.4, -8], ["grave/trunk-long", 0.2, -0.24, 0.42, 0.42]]],
	"bush": [[["nature/Bush_Common", 0.0, 0.0, 0.95, 0.62], ["nature/Fern_1", 0.26, 0.26, 0.55, 0.4]], [["nature/Fern_1", -0.12, 0.05, 0.9, 0.5], ["nature/Grass_Common_Tall", 0.26, 0.2, 0.5, 0.45]],
		[["nature/Bush_Common_Flowers", 0.0, 0.0, 0.95, 0.6]]],
	"hedge": [[["nature/Bush_Common", -0.27, -0.04, 0.84, 0.9], ["nature/Bush_Common", 0.02, 0.05, 0.88, 0.95], ["nature/Bush_Common", 0.29, -0.02, 0.82, 0.9]]],
	"car": [[["car/sedan", 0.0, 0.0, 1.0, 1.1]], [["car/taxi", 0.0, 0.0, 1.0, 1.1]], [["car/van", 0.0, 0.0, 1.0, 1.1]], [["car/hatchback-sports", 0.0, 0.0, 1.0, 1.1]], [["car/police", 0.0, 0.0, 1.0, 1.1]]],
	"dumpster": [[["urban/detail-dumpster-closed", 0.0, 0.0, 0.98, 0.9]], [["urban/detail-dumpster-open", 0.0, 0.0, 0.98, 0.9]]],
	"barrier": [[["urban/detail-barrier-strong-type-a", 0.0, 0.0, 1.0, 0.55]], [["urban/detail-barrier-strong-damaged", 0.0, 0.0, 1.0, 0.55]], [["urban/detail-barrier-type-a", 0.0, 0.0, 0.9, 0.7], ["car/cone", 0.3, 0.32, 0.24, 0.3]]],
	"locker": [[["scifi/Prop_Locker", -0.24, 0.0, 0.5, 1.3], ["scifi/Prop_Locker", 0.24, 0.0, 0.5, 1.3]], [["scifi/Prop_Shelves_WideTall", 0.0, 0.0, 1.0, 1.3]]],
	"pod": [[["scifi/Prop_Crate_Large", 0.0, 0.0, 0.95, 0.95, 6]], [["scifi/Prop_Crate_Tarp_Large", 0.0, 0.0, 0.98, 1.0]], [["scifi/Prop_Barrel2_Closed", -0.22, -0.1, 0.5, 0.8], ["scifi/Prop_Barrel1", 0.24, 0.05, 0.5, 0.8], ["scifi/Prop_Crate", -0.06, 0.32, 0.36, 0.4]]],
	"desk": [[["scifi/Prop_Desk_Medium", 0.0, 0.0, 1.0, 0.62], ["scifi/Prop_Chair", 0.05, 0.36, 0.42, 0.6, 180]], [["scifi/Prop_Desk_Small", 0.0, 0.0, 0.95, 0.62]]],
	"home_shelf": [[["home/bookcaseOpen", -0.24, -0.05, 0.5, 1.4], ["home/bookcaseOpen", 0.24, -0.05, 0.5, 1.4]]],
	"fridge": [[["home/kitchenFridge", -0.24, 0.0, 0.52, 1.3], ["home/kitchenStove", 0.25, 0.0, 0.5, 0.75]]],
	"sofa": [[["home/loungeSofa", 0.0, 0.0, 1.0, 0.55]], [["home/desk", 0.0, 0.0, 1.0, 0.55], ["home/chair", 0.0, 0.36, 0.34, 0.6, 180]]],
	"home_table": [[["home/tableCross", 0.0, 0.0, 1.0, 0.5], ["home/chair", -0.2, 0.38, 0.32, 0.6, 180], ["home/chair", 0.22, -0.38, 0.32, 0.6]]],
	"boxes": [[["home/cardboardBoxClosed", -0.18, -0.08, 0.6, 0.6, 8], ["car/box", 0.26, 0.2, 0.4, 0.4, -20], ["car/box", -0.14, -0.06, 0.4, 0.4, 30, 0, 0.6]]],
	"rowboat": [[["pirate/boat-row-large", 0.0, 0.0, 1.35, 0.85, 0, 32]], [["pirate/boat-row-small", 0.0, 0.0, 1.35, 0.85, 0, 32]]],
	"cannon": [[["pirate/cannon-mobile", 0.0, 0.0, 1.0, 0.9, 90]]],
}
## What hangs on the long wall of a hall.
const HANG := {
	"fantasy": ["fantasy/Banner_1", "fantasy/Lantern_Wall", "fantasy/Shelf_Small_Bottles", "fantasy/Banner_2"], "norse": ["fantasy/Shield_Wooden", "fantasy/Banner_2"],
	"pirate": ["fantasy/Lantern_Wall", "fantasy/Shelf_Simple"], "steam": ["fantasy/Lantern_Wall", "fantasy/Peg_Rack"], "horror": ["fantasy/Lantern_Wall", "fantasy/Banner_1"],
}
const GRADE := preload("res://scenes/combat/board_prop.gdshader")

const LOOK := {
	"fantasy":  {"wood": Color("7a5232"), "wall": Color("8d7a62"), "trim": Color("54381f"), "stone": Color("8b8880"), "metal": Color("6f6a63"), "leaf": Color("5d7d35"), "cloth": Color("a8402f"), "glow": Color("ffb45c"), "glow2": Color("ffd58a")},
	"norse":    {"wood": Color("6b4d36"), "wall": Color("6f5844"), "trim": Color("3d2b1e"), "stone": Color("7f8893"), "metal": Color("6b727a"), "leaf": Color("3d5a48"), "cloth": Color("3f6a94"), "glow": Color("ffab4d"), "glow2": Color("ffd08a")},
	"cyber":    {"wood": Color("3c414d"), "wall": Color("353b4a"), "trim": Color("1b1f2a"), "stone": Color("666b76"), "metal": Color("4a5262"), "leaf": Color("2f6d68"), "cloth": Color("b0305f"), "glow": Color("22e6ff"), "glow2": Color("ff3fa4")},
	"space":    {"wood": Color("8f97a6"), "wall": Color("aab2c0"), "trim": Color("4b5568"), "stone": Color("7c7a8c"), "metal": Color("8d96a8"), "leaf": Color("7a5fd0"), "cloth": Color("d2783a"), "glow": Color("6fd8ff"), "glow2": Color("b48aff")},
	"steam":    {"wood": Color("6e4a30"), "wall": Color("85604a"), "trim": Color("3b2a22"), "stone": Color("807468"), "metal": Color("b0803c"), "leaf": Color("66733c"), "cloth": Color("7d3340"), "glow": Color("ffa640"), "glow2": Color("ffd27a")},
	"pirate":   {"wood": Color("8a6440"), "wall": Color("9a8568"), "trim": Color("4c3524"), "stone": Color("948d80"), "metal": Color("4c4f55"), "leaf": Color("5f8f3c"), "cloth": Color("b8443a"), "glow": Color("ffc06a"), "glow2": Color("ffe0a0")},
	"horror":   {"wood": Color("4b3f38"), "wall": Color("5d5a5c"), "trim": Color("2a2526"), "stone": Color("74767a"), "metal": Color("4a4a50"), "leaf": Color("47503a"), "cloth": Color("5c2430"), "glow": Color("9be27a"), "glow2": Color("ffcf7a")},
	"everyday": {"wood": Color("946b45"), "wall": Color("b06a50"), "trim": Color("ece4d6"), "stone": Color("9a9a96"), "metal": Color("4f7f9a"), "leaf": Color("5f8f3f"), "cloth": Color("d8a03c"), "glow": Color("ffd890"), "glow2": Color("ffe8b8")},
}

## What the board is made of, in the order of `ground.webp` (scripts/paint_ground.py).
const MATS := ["grass", "dirt", "planks", "flagstone", "cobble", "leaves", "mud", "snow", "sand", "gravel", "scrub", "deck",
	"stonewall", "brick", "boards", "plaster", "steel", "concrete", "rock", "slate", "clay", "thatch", "asphalt", "crypt",
	# Photographed, for the battle room only (assets3d/room, room_solid.gdshader).
	"r_blocks", "r_castle", "r_oldstone", "r_brick", "r_table", "r_planks", "r_floor", "r_plaster", "r_velvet", "r_carpet",
	"r_plate", "r_concrete", "r_rust", "r_parquet", "r_wallpaper", "r_metal"]
## The rules' name for a wall's stuff (Combat.TOUGH) -> how it looks. What you see is what you must break.
const STUFF_MAT := {"wood": "boards", "brick": "brick", "stone": "stonewall", "concrete": "concrete", "steel": "steel"}


## A colour that is made of something: the alpha carries which.
static func of(col: Color, mat: String) -> Color:
	return Color(col.r, col.g, col.b, MATS.find(mat) / 64.0)


var look: Dictionary
var rng := RandomNumberGenerator.new()
var at := Transform3D.IDENTITY          # where the next shape goes
var lights: Array = []                  # [position, colour, reach]
var flames: Array = []                  # [the foot of it, width, height, colour, how wild]
var placed := {}                         # Mesh -> [Transform3D]
var _v := [PackedVector3Array(), PackedVector3Array()]   # [lit, glowing]
var _n := [PackedVector3Array(), PackedVector3Array()]
var _c := [PackedColorArray(), PackedColorArray()]


func _init(family: String) -> void:
	look = LOOK.get(family, LOOK["fantasy"]).duplicate()
	var steel: bool = family in ["cyber", "space"]
	for part in ["wood", "trim"]:
		look[part] = of(look[part], "steel" if steel else "boards")
	look["stone"] = of(look["stone"], "concrete" if steel else "rock")
	look["metal"] = of(look["metal"], "steel")
	look["leaf"] = of(look["leaf"], "scrub")
	look["wall"] = of(look["wall"], STUFF_MAT[Combat.WALL_STUFF.get(family, "stone")])


static var _models := {}      # path -> {parts: [[Mesh, Transform3D]], box: AABB}


## One downloaded model, flattened to its meshes. {} when it is missing. `file#part` is only
## what is called that in it: one book of a row of twenty.
static func model(path: String) -> Dictionary:
	if _models.has(path):
		return _models[path]
	var out := {}
	var part_of := path.get_slice("#", 1) if path.contains("#") else ""
	var full := ("res://assets3d/battlefield/" + path.get_slice("#", 0)).simplify_path()
	for ext in ["", ".gltf", ".glb", ".obj"]:
		if ResourceLoader.exists(full + ext):
			full += ext
			break
	if ResourceLoader.exists(full):
		var res: Resource = load(full)
		var parts: Array = []
		if res is Mesh:
			parts.append([res, Transform3D.IDENTITY])
		elif res is PackedScene:
			var root: Node = res.instantiate()
			_walk(root, Transform3D.IDENTITY, parts, part_of)
			root.free()
		if not parts.is_empty():
			var box: AABB = parts[0][1] * (parts[0][0] as Mesh).get_aabb()
			for p in parts:
				box = box.merge(p[1] * (p[0] as Mesh).get_aabb())
			if path.begins_with("../room/"):
				for p in parts:      # photographed: as it is, but for glass, which comes black
					_cleared(p[0])
			elif not path.get_slice("/", 0) in ["fantasy", "nature", "scifi"] or path.get_file() in ["Chair_1", "Cabinet", "Barrel_Holder"]:
				for p in parts:
					p[0] = _aged(p[0])
			elif path.begins_with("fantasy/") and not path.contains("Banner"):
				for p in parts:
					_browned(p[0])
			elif path.begins_with("nature/"):
				for p in parts:
					_leafy(p[0])
			out = {"parts": parts, "box": box}
	_models[path] = out
	return out


## The smaller packs are painted in toy colours. Worn down to sit in a painted world.
static func _aged(m: Mesh) -> Mesh:
	var out: Mesh = m.duplicate()
	for i in out.get_surface_count():
		var was := out.surface_get_material(i) as BaseMaterial3D
		if was == null:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = GRADE
		mat.set_shader_parameter("paint", was.albedo_texture)
		mat.set_shader_parameter("tint", was.albedo_color)
		out.surface_set_material(i, mat)
	return out


## Furniture painted orange, beside boards that look like boards.
static func _browned(m: Mesh) -> void:
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i) as BaseMaterial3D
		if mat != null and mat.albedo_texture != null:
			mat.albedo_color = Color(0.66, 0.76, 0.88)


static func _cleared(m: Mesh) -> void:
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i) as BaseMaterial3D
		if mat != null and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and mat.resource_name.contains("glass"):
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_texture = null
			mat.albedo_color = Color(0.8, 0.85, 0.85, 0.08)
			mat.metallic = 0.0
			mat.roughness = 0.08


## Leaves are cut from a picture. Seen this small most of the picture falls below the
## cut and the crown goes thin and black, so cut later and let light through.
static func _leafy(m: Mesh) -> void:
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i) as BaseMaterial3D
		if mat != null and mat.albedo_texture != null and mat.albedo_texture.resource_path.contains("Bark"):
			mat.albedo_color = Color(0.33, 0.38, 0.37)      # painted pink under a warm light
		if mat == null or mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED or mat.emission_enabled:
			continue
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.18
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.emission_enabled = true
		mat.emission_texture = mat.albedo_texture
		mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		mat.emission = Color(1, 1, 1)
		mat.emission_energy_multiplier = 0.3
		if mat.albedo_texture != null and (mat.albedo_texture.resource_path.contains("Pine") or mat.albedo_texture.resource_path.ends_with("/Leaves.png")):
			mat.albedo_color = Color(0.46, 0.58, 0.50)      # flat bright greens, among painted leaves
			mat.emission = Color(0.4, 0.5, 0.42)


static func _walk(n: Node, xf: Transform3D, parts: Array, only := "") -> void:
	if n is Node3D:
		xf = xf * n.transform
	if n is MeshInstance3D and n.mesh != null and str(n.name).begins_with(only):
		parts.append([n.mesh, xf])
	for c in n.get_children():
		_walk(c, xf, parts, only)


## Which object a square's role is here. Same field, same answer, always.
static func pick(family: String, role: String, x: int, y: int, indoors := false) -> String:
	var by: Dictionary = KIT.get(role, {})
	if by.is_empty():
		return ""
	var list: Array = by.get(family + "_in", by.get(family, by.get("_in", by["_"]))) if indoors else by.get(family, by["_"])
	return str(list[absi(hash("%s|%d|%d" % [role, x * 7, y * 13])) % list.size()])


var lift := func(_x: float, _y: float) -> float: return 0.0      # how high the ground is there


## The face of a ledge from `a` to `b`: this side's ground at `m0`..`m1`, the other's at
## `o0`..`o1`. `mine` points from the ledge to this side.
func ledge(a: Vector3, b: Vector3, m0: float, m1: float, o0: float, o1: float, mine: Vector3) -> void:
	if absf(m0 - o0) + absf(m1 - o1) < 0.02:
		return
	rng.seed = hash("l%s" % a)
	var up := mine * (1.0 if m0 + m1 > o0 + o1 else -1.0)      # towards the high side
	var rock: Color = look["stone"].darkened(0.3)
	var foot := [a + Vector3.UP * minf(m0, o0), b + Vector3.UP * minf(m1, o1)]
	var lip := [a + Vector3.UP * maxf(m0, o0), b + Vector3.UP * maxf(m1, o1)]
	tri(foot[0], foot[1], lip[1], rock, (a + b) * 0.5 + up)
	tri(foot[0], lip[1], lip[0], rock, (a + b) * 0.5 + up)
	for i in 2:      # boulders against it, their tops at the lip
		var t := 0.25 + i * 0.5 + rng.randf_range(-0.08, 0.08)
		var low: Vector3 = foot[0].lerp(foot[1], t)
		var tall: float = lip[0].lerp(lip[1], t).y - low.y
		if tall > 0.12:
			put("nature/Rock_Medium_%d" % (1 + rng.randi() % 3), low - up * 0.06 - Vector3(0, 0.05, 0), 0.8, tall + rng.randf_range(0.06, 0.16), rng.randf() * 360.0)


## Stand an object on a square. `wide` squares long, for a car or a boat.
func place(what: String, x: float, y: float, wide := 1) -> void:
	rng.seed = hash("%s%.1f%.1f" % [what, x, y])
	at = Transform3D(Basis(), Vector3(x + wide * 0.5, lift.call(x + 0.5, y + 0.5), y + 0.5))
	if MODEL.has(what):
		var looks: Array = MODEL[what]
		for piece in looks[rng.randi() % looks.size()]:
			var p: Array = piece + [0.0, 0.0, 1.0, 1.6, 0.0, 0.0, 0.0].slice(piece.size() - 1)
			# Nature has no front: turn it any way, so one model is not a row of twins.
			var turn: float = rng.randf() * 360.0 if str(p[0]).begins_with("nature/") else float(p[5]) + rng.randf_range(-4, 4)
			put(str(p[0]), Vector3(p[1], p[7], p[2]), float(p[3]), float(p[4]), turn, float(p[6]), wide)
	elif what == "container":
		_container(float(wide))
	else:
		call("_" + what)
	at = Transform3D.IDENTITY


## Stand a model at `p`, as big as fits `fill` of a square (`wide` of them long)
## and no taller than `tall`.
func put(path: String, p: Vector3, fill: float, tall: float, turn := 0.0, roll := 0.0, wide := 1) -> void:
	var g := model(path)
	if g.is_empty():
		return
	var box: AABB = g["box"]
	var b := Basis.from_euler(Vector3(deg_to_rad(roll), 0, 0))
	if wide > 1 and box.size.z > box.size.x:
		b = Basis(Vector3.UP, PI / 2) * b
	# Measured before the small turn, or a crate shrinks for standing crooked.
	box = Transform3D(b, Vector3.ZERO) * box
	var k := minf(minf(fill * wide / box.size.x, fill / box.size.z), tall / box.size.y)
	var seat := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var xf := at * Transform3D(Basis(Vector3.UP, deg_to_rad(turn)).scaled(Vector3.ONE * k), p) * Transform3D(b, -seat)
	for part in g["parts"]:
		if not placed.has(part[0]):
			placed[part[0]] = []
		placed[part[0]].append(xf * part[1])


## Everything here: models and drawn shapes together.
func bounds() -> AABB:
	var out := mesh().get_aabb()
	var first := out.size == Vector3.ZERO
	for m in placed:
		for xf in placed[m]:
			var b: AABB = xf * (m as Mesh).get_aabb()
			out = b if first else out.merge(b)
			first = false
	return out


func mesh() -> ArrayMesh:
	var m := ArrayMesh.new()
	for i in 2:
		if _v[i].is_empty():
			continue
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = _v[i]
		a[Mesh.ARRAY_NORMAL] = _n[i]
		a[Mesh.ARRAY_COLOR] = _c[i]
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		m.surface_set_name(m.get_surface_count() - 1, "glow" if i == 1 else "solid")
	return m


# ── Shapes ──────────────────────────────────────────────────────────────────

## A box with its edges taken off, as a joiner leaves them: they catch the light.
func planed(p: Vector3, size: Vector3, col: Color, edge := 0.4) -> void:
	var ring := func(x: float, z: float, y: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		for c in [[1, 1, 0], [1, 1, 1], [-1, 1, 1], [-1, 1, 0], [-1, -1, 0], [-1, -1, 1], [1, -1, 1], [1, -1, 0]]:
			out.append(p + Vector3(c[0] * (x - edge * float(c[2])), y, c[1] * (z - edge * float(1 - c[2]))))
		return out
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var rings := [ring.call(hx - edge, hz - edge, 0.0), ring.call(hx, hz, edge), ring.call(hx, hz, size.y - edge), ring.call(hx - edge, hz - edge, size.y)]
	var inside := p + Vector3(0, size.y * 0.5, 0)
	for r in 3:
		for i in 8:
			var j := (i + 1) % 8
			tri(rings[r][i], rings[r][j], rings[r + 1][j], col, inside)
			tri(rings[r][i], rings[r + 1][j], rings[r + 1][i], col, inside)
	for i in range(1, 7):
		tri(rings[3][0], rings[3][i], rings[3][i + 1], col, inside)


## A flat facet facing away from `inside`.
func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, inside: Vector3, glow := false) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot((a + b + c) / 3.0 - inside) > 0.0:   # Godot's front face winds clockwise
		var t := b
		b = c
		c = t
	else:
		n = -n
	n = (at.basis * n).normalized()
	var i := int(glow)
	_v[i].append_array([at * a, at * b, at * c])
	_n[i].append_array([n, n, n])
	_c[i].append_array([col, col, col])


func _shade(col: Color, by := 0.07) -> Color:
	var k := 1.0 + rng.randf_range(-by, by)
	return Color(col.r * k, col.g * k, col.b * k, col.a)


## `p` is the middle of the bottom face.
func box(p: Vector3, s: Vector3, col: Color, yaw := 0.0, glow := false) -> void:
	var keep := at
	at = at * Transform3D(Basis(Vector3.UP, yaw), p)
	var h := s * 0.5
	var mid := Vector3(0, h.y, 0)
	for f in [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.BACK], [Vector3.UP, Vector3.RIGHT, Vector3.BACK],
			[Vector3.BACK, Vector3.RIGHT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]:
		var o: Vector3 = mid + f[0] * h
		var u: Vector3 = f[1] * h
		var w: Vector3 = f[2] * h
		var cc := col if glow else _shade(col, 0.04)
		tri(o - u - w, o + u - w, o + u + w, cc, mid, glow)
		tri(o - u - w, o + u + w, o - u + w, cc, mid, glow)
	at = keep


func cyl(p: Vector3, r0: float, r1: float, h: float, col: Color, n := 9, glow := false) -> void:
	var mid := p + Vector3(0, h * 0.5, 0)
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var a0 := p + Vector3(cos(a) * r0, 0, sin(a) * r0)
		var b0 := p + Vector3(cos(b) * r0, 0, sin(b) * r0)
		var a1 := p + Vector3(cos(a) * r1, h, sin(a) * r1)
		var b1 := p + Vector3(cos(b) * r1, h, sin(b) * r1)
		var cc := col if glow else _shade(col, 0.05)
		tri(a0, b0, b1, cc, mid, glow)
		tri(a0, b1, a1, cc, mid, glow)
		tri(a1, b1, p + Vector3(0, h, 0), cc, mid, glow)


## The same drum on its side, or leaning.
func lying(p: Vector3, turn: Vector3, r0: float, r1: float, h: float, col: Color, n := 9) -> void:
	var keep := at
	at = at * Transform3D(Basis.from_euler(turn), p)
	cyl(Vector3.ZERO, r0, r1, h, col, n)
	at = keep


## A faceted lump: rocks, leaves, snow. `rough` is how far its corners wander.
func lump(p: Vector3, r: Vector3, col: Color, rough := 0.2, rings := 4, n := 8) -> void:
	var grid: Array = []
	for j in rings + 1:
		var row: Array = []
		var ph := PI * j / rings
		for i in n:
			var th := TAU * (i + 0.5 * (j % 2)) / n
			var k := 1.0 + rng.randf_range(-rough, rough)
			row.append(p + Vector3(sin(ph) * cos(th) * r.x, cos(ph) * r.y, sin(ph) * sin(th) * r.z) * k)
		grid.append(row)
	for j in rings:
		for i in n:
			var i2 := (i + 1) % n
			tri(grid[j][i], grid[j][i2], grid[j + 1][i], _shade(col), p)
			tri(grid[j][i2], grid[j + 1][i2], grid[j + 1][i], _shade(col), p)


func blade(p: Vector3, h: float, w: float, col: Color) -> void:
	var a := rng.randf() * TAU
	var side := Vector3(cos(a), 0, sin(a)) * w
	var tip := p + Vector3(rng.randf_range(-0.12, 0.12), h, rng.randf_range(-0.12, 0.12))
	# Lit as the ground is, or a tuft flickers dark on its shaded side.
	var i := 0
	_v[i].append_array([at * (p - side), at * tip, at * (p + side), at * (p + side), at * tip, at * (p - side)])
	for k in 6:
		_n[i].append(Vector3.UP)
		_c[i].append(col.darkened(0.25) if k % 3 != 1 else col)


# ── Things ──────────────────────────────────────────────────────────────────

func _post() -> void:
	box(Vector3.ZERO, Vector3(0.52, 0.16, 0.52), look["stone"])
	box(Vector3(0, 0.16, 0), Vector3(0.3, 1.5, 0.3), look["wood"])
	for a in 4:
		var d := Vector3(sin(a * PI / 2), 0, cos(a * PI / 2))
		box(Vector3(0, 1.25, 0) + d * 0.2, Vector3(0.12, 0.34, 0.12), look["trim"])
	box(Vector3(0, 0.95, 0.19), Vector3(0.06, 0.2, 0.08), look["metal"])
	cyl(Vector3(0, 1.13, 0.22), 0.05, 0.02, 0.13, look["glow"], 6, true)

func _neon_column() -> void:
	box(Vector3.ZERO, Vector3(0.6, 0.12, 0.6), look["trim"])
	box(Vector3(0, 0.12, 0), Vector3(0.42, 1.5, 0.42), look["metal"])
	for sx in [-0.21, 0.21]:
		box(Vector3(sx, 0.2, 0.21), Vector3(0.05, 1.3, 0.05), look["glow"], 0.0, true)
	lights.append([at.origin + Vector3(0, 0.9, 0.6), look["glow"], 3.0])

func _pipe_column() -> void:
	cyl(Vector3(-0.12, 0, 0), 0.17, 0.17, 1.6, look["metal"], 10)
	cyl(Vector3(0.2, 0, 0.08), 0.09, 0.09, 1.6, look["metal"].darkened(0.25), 8)
	for y in [0.1, 0.8, 1.45]:
		cyl(Vector3(-0.12, y, 0), 0.22, 0.22, 0.08, look["metal"].lightened(0.15), 10)
	cyl(Vector3(-0.12, 0.55, 0.16), 0.1, 0.1, 0.04, look["trim"], 8)

func _runestone() -> void:
	lying(Vector3(0, -0.05, 0), Vector3(0.05, 0.3, 0.06), 0.34, 0.2, 1.35, look["stone"], 5)
	for y in [0.35, 0.6, 0.85]:
		box(Vector3(rng.randf_range(-0.06, 0.06), y, 0.29 - y * 0.08), Vector3(0.16, 0.04, 0.04), look["glow"], 0.3, true)

func _crystal() -> void:
	for i in 6:
		var a := i * TAU / 6 + rng.randf()
		lying(Vector3(cos(a) * 0.2, 0, sin(a) * 0.2), Vector3(sin(a) * 0.35, 0, -cos(a) * 0.35), 0.13, 0.08, rng.randf_range(0.4, 0.95), look["leaf"], 6)
	cyl(Vector3(0, 0, 0), 0.16, 0.0, 1.35, look["glow2"], 6, true)
	lights.append([at.origin + Vector3(0, 0.8, 0.5), look["glow2"], 2.4])

func _slab() -> void:
	lying(Vector3(-0.3, 0.0, 0), Vector3(0, 0.3, -0.35), 0.0, 0.0, 0.0, look["stone"])
	box(Vector3(-0.08, 0, -0.05), Vector3(0.74, 0.5, 0.5), look["stone"], 0.25)
	box(Vector3(0.12, 0.42, 0), Vector3(0.6, 0.22, 0.44), look["stone"].lightened(0.06), -0.2)
	for i in 3:
		lying(Vector3(-0.2 + i * 0.2, 0.5, 0.1), Vector3(0.3, 0, 0.5 - i * 0.4), 0.015, 0.015, 0.42, Color("8a4a2c"), 4)
	lump(Vector3(0.34, 0.08, 0.32), Vector3(0.14, 0.12, 0.12), look["stone"], 0.25)

func _reeds() -> void:
	for i in 34:
		blade(Vector3(rng.randf_range(-0.47, 0.47), 0, rng.randf_range(-0.47, 0.47)), rng.randf_range(0.45, 0.95), 0.03, _shade(Color("a3a15a"), 0.2))

func _drift() -> void:
	lump(Vector3(-0.1, 0.0, 0), Vector3(0.52, 0.26, 0.4), Color("e9eef5"), 0.06, 4, 10)
	lump(Vector3(0.24, 0.0, 0.18), Vector3(0.36, 0.17, 0.3), Color("e2e9f2"), 0.06, 4, 9)

func _rubble() -> void:
	for i in 9:
		var r := rng.randf_range(0.09, 0.2)
		var p := Vector3(rng.randf_range(-0.36, 0.36), r * 0.5, rng.randf_range(-0.34, 0.34))
		if i % 3 == 0:
			box(p - Vector3(0, r * 0.5, 0), Vector3(r * 2.2, r * 1.3, r * 1.4), look["stone"].lightened(0.05), rng.randf() * 3)
		else:
			lump(p, Vector3(r, r * 0.9, r), look["stone"], 0.22, 3, 6)
	lump(Vector3(0, 0.16, 0), Vector3(0.24, 0.26, 0.22), look["stone"].darkened(0.08), 0.25, 3, 6)

func _scrap() -> void:
	for i in 7:
		box(Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0, 0.18), rng.randf_range(-0.3, 0.3)),
			Vector3(rng.randf_range(0.15, 0.5), rng.randf_range(0.05, 0.2), rng.randf_range(0.12, 0.3)),
			[look["metal"], look["trim"], look["cloth"], look["stone"]][i % 4], rng.randf() * 3)
	lying(Vector3(-0.2, 0.1, 0.1), Vector3(0.5, 0.4, -0.9), 0.05, 0.05, 0.7, look["metal"].lightened(0.1), 7)
	lying(Vector3(0.24, 0.2, 0.2), Vector3(PI / 2 - 0.4, 0.4, 0), 0.19, 0.19, 0.1, Color("22242a"), 10)

func _stones() -> void:
	for i in 7:
		var r := rng.randf_range(0.04, 0.11)
		lump(Vector3(rng.randf_range(-0.42, 0.42), r * 0.4, rng.randf_range(-0.42, 0.42)), Vector3(r, r * 0.7, r), look["stone"], 0.2, 3, 6)

func _container(wide: float) -> void:
	var c: Color = [look["cloth"], look["metal"], Color("b06a2c")][rng.randi() % 3]
	box(Vector3.ZERO, Vector3(0.98 * wide, 0.95, 0.9), c.darkened(0.15))
	for i in int(7 * wide):
		box(Vector3(-0.46 * wide + i * 0.153, 0.05, 0.45), Vector3(0.06, 0.85, 0.04), c)
	box(Vector3(0, 0.9, 0), Vector3(1.0 * wide, 0.07, 0.94), c.lightened(0.05))
	box(Vector3(0.3 * wide, 0.72, 0.48), Vector3(0.2, 0.05, 0.02), look["glow"], 0.0, true)

func _vending() -> void:
	box(Vector3.ZERO, Vector3(0.62, 1.25, 0.5), look["cloth"])
	box(Vector3(-0.07, 0.42, 0.25), Vector3(0.38, 0.7, 0.03), look["glow"].darkened(0.25), 0.0, true)
	for r in 3:
		for i in 3:
			box(Vector3(-0.19 + i * 0.12, 0.5 + r * 0.2, 0.27), Vector3(0.06, 0.12, 0.03), [look["glow2"], Color("e8d24a"), Color("e8e8e8")][(r + i) % 3])
	box(Vector3(0, 0.14, 0.25), Vector3(0.4, 0.14, 0.02), Color("15171c"))
	lights.append([at.origin + Vector3(0, 0.7, 0.8), look["glow"], 2.2])

func _console() -> void:
	box(Vector3(0, 0, -0.06), Vector3(0.86, 0.46, 0.4), look["trim"])
	box(Vector3(0, 0.46, -0.16), Vector3(0.86, 0.34, 0.1), look["metal"])
	box(Vector3(0, 0.51, -0.1), Vector3(0.74, 0.24, 0.02), look["glow"].darkened(0.2), 0.0, true)
	for i in 5:
		box(Vector3(-0.3 + i * 0.15, 0.46, 0.05), Vector3(0.07, 0.03, 0.06), [look["glow2"], look["glow"]][i % 2], 0.0, true)
	lights.append([at.origin + Vector3(0, 0.7, 0.6), look["glow"], 2.0])

func _boiler() -> void:
	cyl(Vector3(-0.08, 0.1, 0), 0.32, 0.32, 0.75, look["metal"], 12)
	lump(Vector3(-0.08, 0.85, 0), Vector3(0.32, 0.18, 0.32), look["metal"], 0.0, 4, 12)
	for y in [0.16, 0.76]:
		cyl(Vector3(-0.08, y, 0), 0.35, 0.35, 0.06, look["metal"].darkened(0.3), 12)
	cyl(Vector3(0.34, 0, 0.05), 0.07, 0.07, 1.2, look["metal"].darkened(0.15), 8)
	box(Vector3(-0.08, 0.26, 0.3), Vector3(0.24, 0.2, 0.05), look["trim"])
	box(Vector3(-0.08, 0.3, 0.32), Vector3(0.18, 0.1, 0.03), look["glow"], 0.0, true)
	lights.append([at.origin + Vector3(0, 0.4, 0.7), look["glow"], 2.0])

func _gears() -> void:
	for g in [[-0.16, 0.05, 0.0, 0.32], [0.2, 0.14, 0.16, 0.22], [0.12, 0.22, -0.2, 0.26]]:
		var keep := at
		at = at * Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.5), 0, rng.randf_range(-0.4, 0.4))), Vector3(g[0], g[1], g[2]))
		cyl(Vector3.ZERO, g[3], g[3], 0.08, look["metal"], 12)
		for i in 8:
			var a := i * TAU / 8
			box(Vector3(cos(a) * g[3], 0, sin(a) * g[3]), Vector3(0.09, 0.08, 0.09), look["metal"].darkened(0.1), -a)
		cyl(Vector3(0, 0.08, 0), g[3] * 0.35, g[3] * 0.35, 0.03, look["trim"], 8)
		at = keep

func _woodpile() -> void:
	for r in 4:
		for i in 4 - r:
			lying(Vector3(-0.44, 0.12 + r * 0.19, -0.32 + i * 0.22 + r * 0.11), Vector3(0, 0, -PI / 2), 0.11, 0.11, 0.88, _shade(look["wood"], 0.15), 7)

func _fire() -> void:
	for i in 9:
		var a := i * TAU / 9
		lump(Vector3(cos(a) * 0.36, 0.06, sin(a) * 0.36), Vector3(0.12, 0.1, 0.1), look["stone"], 0.18, 3, 6)
	for i in 3:
		lying(Vector3(cos(i * 2.1) * 0.24, 0.05, sin(i * 2.1) * 0.24), Vector3(sin(i * 2.1) * -1.1, 0, cos(i * 2.1) * 1.1), 0.045, 0.04, 0.42, look["trim"], 5)
	_flame(Vector3(0, 0.08, 0), 1.0)

func _flame(p: Vector3, s: float) -> void:
	cyl(p, 0.14 * s, 0.0, 0.52 * s, look["glow"], 6, true)
	cyl(p + Vector3(0.08, 0, 0.05) * s, 0.09 * s, 0.0, 0.34 * s, look["glow2"], 5, true)
	cyl(p + Vector3(-0.09, 0, 0.04) * s, 0.08 * s, 0.0, 0.3 * s, look["glow"].darkened(0.15), 5, true)
	lights.append([at.origin + p + Vector3(0, 0.6, 0.1), look["glow"], 6.0])

func _splinters() -> void:
	for i in 9:
		box(Vector3(rng.randf_range(-0.28, 0.28), 0.02 + 0.03 * (i % 3), rng.randf_range(-0.28, 0.28)), Vector3(rng.randf_range(0.2, 0.42), 0.04, rng.randf_range(0.05, 0.12)), _shade(look["wood"].darkened(0.15), 0.2), rng.randf() * PI)

func _brazier() -> void:
	for i in 3:
		lying(Vector3(cos(i * 2.1) * 0.24, 0, sin(i * 2.1) * 0.24), Vector3(sin(i * 2.1) * -0.3, 0, cos(i * 2.1) * 0.3), 0.03, 0.03, 0.6, look["metal"], 5)
	cyl(Vector3(0, 0.48, 0), 0.16, 0.3, 0.2, look["metal"], 9)
	_flame(Vector3(0, 0.62, 0), 0.8)


# ── Walls: borders with a body ──────────────────────────────────────────────
## A wall between two squares, `h` tall. `along` true = it runs left to right.
## Walls on the near side are cut down so nobody is hidden behind one.
func wall(kind: String, x: float, y: float, along: bool, h: float, metal: bool, stuff := "") -> void:
	rng.seed = hash("%s%.0f%.0f%s" % [kind, x, y, along])
	at = Transform3D(Basis(Vector3.UP, 0.0 if along else PI / 2), Vector3(x + (0.5 if along else 0.0), 0, y + (0.0 if along else 0.5)))
	var w: Color = of(look["wall"], STUFF_MAT[stuff]) if STUFF_MAT.has(stuff) else look["wall"]
	match kind:
		"wall", "door_shut", "window", "arrow_slit", "curtain", "door_open":
			var hole: bool = kind != "wall"
			if not hole:
				box(Vector3.ZERO, Vector3(1.0, h, 0.16), w)
				box(Vector3.ZERO, Vector3(1.02, 0.12, 0.2), look["trim"])
			else:
				for sx in [-0.44, 0.44]:
					box(Vector3(sx, 0, 0), Vector3(0.12, h + 0.08, 0.22), look["trim"])
			match kind:
				"door_shut":
					box(Vector3.ZERO, Vector3(0.78, h * 0.94, 0.08), look["wood"])
					box(Vector3(0.26, h * 0.45, 0.06), Vector3(0.07, 0.07, 0.05), look["glow2"])
				"door_open":
					box(Vector3(-0.36, 0, 0.36), Vector3(0.72, minf(h, 1.1), 0.06), look["wood"], PI / 2 - 0.15)
				"window", "arrow_slit":
					box(Vector3.ZERO, Vector3(0.8, minf(0.42, h), 0.16), w)
					if h > 0.6:
						box(Vector3(0, 0.42, 0), Vector3(0.78, h - 0.6, 0.04), look["glow2"].darkened(0.2), 0.0, true)
						box(Vector3(0, 0.42, 0), Vector3(0.05, h - 0.6, 0.07), look["trim"])
				"curtain":
					for i in 5:
						box(Vector3(-0.32 + i * 0.16, 0, 0.03 * (i % 2)), Vector3(0.15, h * 0.95, 0.05), look["cloth"])
			if h > 0.8:
				box(Vector3(0, h, 0), Vector3(1.04, 0.1, 0.24), look["trim"])
				if metal and kind == "wall":
					box(Vector3(0, h * 0.72, 0.09), Vector3(1.0, 0.035, 0.03), look["glow"], 0.0, true)
				elif kind == "wall":
					box(Vector3(-0.49, 0, 0), Vector3(0.12, h, 0.24), look["trim"])
			elif kind == "wall":
				box(Vector3(0, h, 0), Vector3(1.02, 0.05, 0.2), look["trim"])
		"breach":      # what a blast leaves: a jagged stub each side, and the rest on the floor
			for sx in [-1.0, 1.0]:
				for i in 3:
					box(Vector3(sx * (0.46 - i * 0.1), 0, 0), Vector3(0.11, h * (0.85 - i * 0.27) * rng.randf_range(0.8, 1.1), 0.16), _shade(w.darkened(0.12 * i), 0.08))
			# Scorched and thrown both ways, or side on it is only a gap in a line.
			box(Vector3(0, 0.004, 0), Vector3(0.96, 0.006, 0.9), of(Color("15100d"), "dirt"), rng.randf_range(-0.3, 0.3))
			for i in 12:
				var bit := Vector3(rng.randf_range(-0.44, 0.44), 0.03, rng.randf_range(-0.62, 0.62))
				if i % 3 == 0:
					box(bit, Vector3(rng.randf_range(0.3, 0.6), 0.06, rng.randf_range(0.08, 0.16)), _shade(w.darkened(0.1), 0.15), rng.randf() * PI)
				else:
					lump(bit, Vector3(rng.randf_range(0.07, 0.17), rng.randf_range(0.06, 0.14), rng.randf_range(0.07, 0.16)), _shade(w.darkened(0.2), 0.15), 0.35, 3, 5)
		"low_wall":
			if metal:
				box(Vector3.ZERO, Vector3(1.0, 0.46, 0.24), look["metal"])
			else:
				for i in 3:
					box(Vector3(-0.33 + i * 0.33, 0, 0), Vector3(0.32, rng.randf_range(0.38, 0.46), 0.26), look["stone"])
			box(Vector3(0, 0.42, 0), Vector3(1.02, 0.07, 0.34), look["wood"].lightened(0.1))
		"fence", "railing":
			for i in 4:
				box(Vector3(-0.375 + i * 0.25, 0, 0), Vector3(0.09, 0.52, 0.05), look["wood"].lightened(0.1) if not metal else look["metal"])
			for y2 in [0.16, 0.36]:
				box(Vector3(0, y2, 0), Vector3(1.0, 0.06, 0.07), look["wood"] if not metal else look["metal"].lightened(0.1))
		"cliff":
			for i in 3:
				lump(Vector3(-0.34 + i * 0.34, 0.06, rng.randf_range(-0.06, 0.06)), Vector3(0.24, rng.randf_range(0.22, 0.34), 0.2), look["stone"].darkened(0.08), 0.2, 4, 7)
	at = Transform3D.IDENTITY


## Rock, or bulkhead, that rooms are cut out of: a low dark mass with a lit face.
## Low, because whoever stands behind it must still be seen.
const TORCH := 6      # squares of wall to a torch

func mass(x: float, y: float, wide: int, face: bool, metal: bool) -> void:
	at = Transform3D(Basis(), Vector3(x + wide * 0.5, 0, y + 0.5))
	rng.seed = hash("m%.0f%.0f" % [x, y])
	box(Vector3.ZERO, Vector3(wide, 0.6, 1.0), of(Color("17151c"), "rock") if not metal else of(Color("12161e"), "steel"))
	if face:
		for i in wide:
			var cx := -wide * 0.5 + i + 0.5
			if metal:
				box(Vector3(cx, 0, 0.5), Vector3(0.96, 0.58, 0.06), look["wall"])
				box(Vector3(cx, 0.46, 0.54), Vector3(0.7, 0.04, 0.03), look["glow"].darkened(0.2), 0.0, i % 2 == 0)
			else:
				for row in 3:
					var off := 0.25 if row % 2 else 0.0
					for half in 2:
						box(Vector3(cx - 0.25 + half * 0.5 - off * 0.5, row * 0.19, 0.5), Vector3(0.47, 0.18, rng.randf_range(0.06, 0.12)), _shade(of(look["stone"].darkened(0.12), "stonewall"), 0.1))
				if (int(x) + i + int(y) * 2) % TORCH == 0:
					box(Vector3(cx, 0.24, 0.6), Vector3(0.07, 0.26, 0.07), look["wood"])
					_flame(Vector3(cx, 0.48, 0.62), 0.6)
					lights.append([at.origin + Vector3(cx, 0.8, 1.1), look["glow"], 4.2])
	at = Transform3D.IDENTITY


## A house, or part of a block of them, filling squares nobody can enter. The far
## eave is low and the roof climbs toward us, so the street behind it stays in view.
func house(r: Rect2i, metal: bool, flat: bool) -> void:
	rng.seed = hash("h%s" % r)
	var wide := float(r.size.x)
	var deep := float(r.size.y)
	at = Transform3D(Basis(), Vector3(r.position.x + wide * 0.5, 0, r.position.y))
	var w: Color = _shade(look["wall"], 0.2)
	var front := 0.8
	if flat:
		var deck := w.darkened(0.15) if metal else _shade(of((look["stone"] as Color).darkened(0.35), "concrete"), 0.12)
		front = rng.randf_range(0.7, 0.95)
		box(Vector3(0, 0, deep * 0.5), Vector3(wide - 0.04, front - 0.02, deep), w.darkened(0.15))
		box(Vector3(0, front - 0.04, deep * 0.5), Vector3(wide - 0.06, 0.04, deep - 0.02), deck)
		var rim: Color = look["trim"]
		for z in [0.08, deep - 0.08]:
			box(Vector3(0, front, z), Vector3(wide, 0.1, 0.14), rim)
		for sx in [-0.5, 0.5]:
			box(Vector3(sx * (wide - 0.14), front, deep * 0.5), Vector3(0.14, 0.1, deep), rim)
		for i in int(wide * deep / 7.0):
			var p := Vector3(rng.randf_range(-0.36, 0.36) * wide, front, rng.randf_range(0.25, 0.8) * deep)
			if rng.randf() < 0.6:
				box(p, Vector3(0.55, 0.24, 0.45), look["metal"].darkened(0.1))
				cyl(p + Vector3(0, 0.24, 0), 0.16, 0.16, 0.04, look["trim"])
			else:
				cyl(p, 0.05, 0.05, 0.55, look["metal"])
	else:
		var top := minf(0.5 + deep * 0.3, 1.7)
		var ridge := deep * 0.6
		front = clampf(top - 0.3, 0.45, 1.05)
		var x := wide * 0.5 - 0.02
		# Clay, slate or thatch: a street of one roof is a barracks.
		var tile := _shade([of((look["cloth"] as Color).darkened(0.35).lerp(look["wood"], 0.45), "clay"), of((look["stone"] as Color).darkened(0.42), "slate"), \
			of((look["wood"] as Color).lerp(Color("b59a5e"), 0.45).darkened(0.12), "thatch"), of((look["wood"] as Color).darkened(0.3), "boards")][rng.randi() % 4], 0.1)
		box(Vector3(0, 0, deep - 0.1), Vector3(wide - 0.06, front, 0.14), w)
		# The roof, in courses, so it reads as tiles and not as a tent.
		for side in 2:
			var z0 := -0.05 if side == 0 else deep + 0.12
			var h0 := 0.42 if side == 0 else front - 0.02
			var rows := maxi(2, roundi(absf(ridge - z0) / 0.4))
			for i in rows:
				var a := Vector2(lerpf(z0, ridge, float(i) / rows), lerpf(h0, top, float(i) / rows))
				var b := Vector2(lerpf(z0, ridge, float(i + 1) / rows), lerpf(h0, top, float(i + 1) / rows))
				var col := _shade(tile, 0.09)
				var under := Vector3(0, 0, ridge)
				tri(Vector3(-x, a.y + 0.05, a.x), Vector3(x, a.y + 0.05, a.x), Vector3(x, b.y, b.x), col, under)
				tri(Vector3(-x, a.y + 0.05, a.x), Vector3(x, b.y, b.x), Vector3(-x, b.y, b.x), col, under)
				tri(Vector3(-x, a.y - 0.03, a.x), Vector3(x, a.y - 0.03, a.x), Vector3(x, a.y + 0.05, a.x), col.darkened(0.45), under)
				tri(Vector3(-x, a.y - 0.03, a.x), Vector3(x, a.y + 0.05, a.x), Vector3(-x, a.y + 0.05, a.x), col.darkened(0.45), under)
		box(Vector3(0, top - 0.03, ridge), Vector3(wide, 0.08, 0.16), tile.darkened(0.3))
		for sx in [-1.0, 1.0]:      # gables
			for t in [[Vector3(sx * x, 0, 0), Vector3(sx * x, 0.42, 0), Vector3(sx * x, top, ridge)], [Vector3(sx * x, 0, 0), Vector3(sx * x, top, ridge), Vector3(sx * x, 0, deep)],
					[Vector3(sx * x, 0, deep), Vector3(sx * x, top, ridge), Vector3(sx * x, front, deep)]]:
				tri(t[0], t[1], t[2], w.darkened(0.2), Vector3(0, 0.2, ridge))
		if deep > 2.0:
			box(Vector3(rng.randf_range(-0.3, 0.3) * wide, 0.5, ridge - 0.5), Vector3(0.36, top - 0.1, 0.36), look["stone"])
	# The street side: windows, some lit, and a door.
	var z := deep + (0.0 if flat else -0.02)
	var door := rng.randi() % maxi(1, r.size.x)
	for i in r.size.x:
		var cx := -wide * 0.5 + i + 0.5
		if i == door:
			box(Vector3(cx, 0, z), Vector3(0.5, minf(0.72, front - 0.05), 0.07), look["wood"] if not metal else look["metal"])
			if rng.randf() < 0.5:
				lights.append([at.origin + Vector3(cx, 0.7, deep + 0.5), look["glow2"], 2.6])
		elif rng.randf() < 0.7 and front > 0.6:
			box(Vector3(cx, front * 0.36, z), Vector3(0.46, front * 0.42, 0.04), look["trim"])
			box(Vector3(cx, front * 0.4, z + 0.015), Vector3(0.36, front * 0.34, 0.04), (look["glow2"] if rng.randf() < 0.6 else look["glow"]).darkened(rng.randf_range(0.15, 0.7)), 0.0, true)
	if metal and wide > 2.0:
		box(Vector3(0, front - 0.06, deep + 0.03), Vector3(wide * 0.7, 0.05, 0.04), look["glow"], 0.0, true)
		lights.append([at.origin + Vector3(0, front, deep + 0.6), look["glow"], 3.4])
	at = Transform3D.IDENTITY
