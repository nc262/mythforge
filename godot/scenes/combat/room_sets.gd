extends RefCounted
## What each kind of world puts in the battle room. The room (`table_room.gd`) owns the
## places: windows, shelves, a fire with a shelf over it, a door, a wall for arms, a table.
## A kind of world only says what stands there, from the lists here, so whatever was won
## has a place in every one of them, and a world somebody makes up gets one of these eight.
##
## Inches, like the rest of the room. Each wall is dressed as if you stood facing it: x to
## the right, y up from GROUND, z towards you. Models are named in `at()`'s short form.

const Props := preload("res://scenes/combat/board_props.gd")
const OUTSIDE := preload("res://scenes/combat/outside.gdshader")
const GROUND := -34.0
## `kind` in outside.gdshader.
const VIEWS := {"hills": 0, "city": 1, "stars": 2, "chimneys": 3, "sea": 4, "street": 5, "fjord": 6, "moor": 7, "telly": 8, "radar": 9}

## walls, panel, wood, floor: [what it is made of, its colour]. sill: how high the panelling
## goes. chair: [model, how wide, how tall]. panes: [middle, width, height] of each window,
## all on `foot`, cut in `bars` across and down, or leaded in diamonds.
##
## plan: the corners of the floor, going round from the far left, from the middle of the table;
## x to the right, z towards you. Every wall has to face the table. walls_have: for each wall,
## [what, how far along from its middle, and for windows their own panes]. stuff: on the floor,
## [model, x, z, how wide, how tall, turned, how high]. hangs: [model, x, z, how high, how wide,
## where the chain is tied, where it shines]. eye: where you stand to see the whole room, and
## where you look.
const KINDS := {
	# The top of a tower: eight walls, and beams that meet over the table.
	"fantasy": {"walls": ["r_blocks", "5a5048"], "panel": ["r_planks", "54381f"], "sill": 27.0, "wood": ["r_table", "54381f"], "floor": ["r_floor", "4b321b"],
		"rug": true, "chair": ["WoodenChair_01", 24, 58], "lamp": "candle", "flame": "ffa450", "view": "hills", "panes": [[-10.0, 17, 58], [10.0, 17, 58]], "foot": -8.0, "bars": [],
		"tall": 118.0, "roof": "point", "peak": 196.0,
		"plan": [[-48, -115], [48, -115], [115, -48], [115, 48], [48, 115], [-48, 115], [-115, 48], [-115, -48]],
		"walls_have": [[["fire", 0]], [["arms", 0]], [["windows", 0]], [["banners", 0]], [["door", 0]], [["books", 0]], [["windows", 0]], [["shelves", 0]]],
		"stuff": [["wine_barrel_01", 92, 62, 26, 30, 20], ["wine_barrel_01", 70, 86, 26, 30, 70], ["treasure_chest", 80, 46, 34, 22, -60], ["ArmChair_01", -84, 30, 34, 40, 110]],
		"hangs": [["Chandelier_01", 0, 0, 78, 46, 34, 14]], "eye": [Vector3(-34, 34, 90), Vector3(16, 10, -40)]},
	# A longhouse: long and low, under a high ridge.
	"norse": {"walls": ["r_planks", "6b5038"], "panel": ["r_oldstone", "747a80"], "sill": 20.0, "wood": ["r_table", "5d4230"], "floor": ["r_floor", "4a3826"],
		"rug": true, "chair": ["wooden_stool_01", 19, 19], "lamp": "candle", "flame": "ffa04a", "view": "fjord", "panes": [[-9.0, 14, 34], [9.0, 14, 34]], "foot": 0.0, "bars": [1, 2],
		"tall": 90.0, "roof": "ridge", "peak": 168.0,
		"plan": [[-155, -80], [155, -80], [155, 80], [-155, 80]],
		"walls_have": [[["shelves", -86], ["windows", 0], ["arms", 86]], [["fire", 0]], [["windows", -92], ["door", 0], ["windows", 92]], [["banners", 0]]],
		"stuff": [["stone_fire_pit", -92, 0, 58, 16, 0], ["wooden_stool_01", -92, -42, 19, 19, 0], ["wooden_stool_01", -92, 42, 19, 19, 40], ["wooden_stool_01", -132, 0, 19, 19, 0], ["wine_barrel_01", 122, 58, 27, 32, 0], ["wine_barrel_01", 94, 62, 27, 32, 50], ["survival/resource-wood", 128, -56, 34, 20, 90]],
		"hangs": [["lantern_chandelier_01", 78, 0, 70, 26, 38, 10]], "eye": [Vector3(-140, 22, 56), Vector3(30, 6, -16)]},
	# A loft on a corner, all glass on one side.
	"cyber": {"walls": ["r_concrete", "545b6a"], "panel": ["r_plate", "2b313d"], "sill": 24.0, "wood": ["steel", "39414f"], "floor": ["r_plate", "20252e"],
		"rug": false, "chair": ["metal_stool_01", 15, 33], "lamp": "tube", "flame": "22e6ff", "view": "city", "panes": [[-108, 41, 104], [-65, 41, 104], [-22, 41, 104], [21, 41, 104], [64, 41, 104], [107, 41, 104]], "foot": -26.0, "bars": [2, 3],
		"tall": 126.0, "roof": "flat",
		"plan": [[-95, -98], [180, -98], [180, 56], [62, 56], [62, 170], [-95, 170]],
		"walls_have": [[["windows", 0]], [["arms", 0]], [["fire", 0]], [["racks", 0]], [["door", 0]], [["racks", -72], ["shelves", 36]]],
		"stuff": [["sofa_02", 98, -64, 66, 27, 0], ["modern_coffee_table_01", 98, -26, 42, 15, 90], ["boombox", 98, -26, 18, 11, 20, 15.4], ["scifi/Prop_Crate_Large", 30, 146, 26, 22, 15], ["scifi/Prop_Barrel1", 6, 152, 19, 27, 0], ["scifi/Prop_Crate_Tarp_Large", -66, 140, 30, 26, 30]],
		"hangs": [["modern_ceiling_lamp_01", 98, -26, 78, 20, 40, -2], ["modern_ceiling_lamp_01", -20, 110, 84, 20, 40, -2]], "eye": [Vector3(-74, 30, 122), Vector3(34, 4, -50)]},
	# The bridge of a ship: it narrows to the front, and the front is all stars.
	"space": {"walls": ["steel", "8f98a8"], "panel": ["steel", "5d6676"], "sill": 24.0, "wood": ["steel", "4d5666"], "floor": ["r_plate", "3a4150"],
		"rug": false, "chair": ["scifi/Prop_Chair", 24, 37], "lamp": "tube", "flame": "9fe4ff", "view": "stars", "panes": [[-29.0, 54, 66], [29.0, 54, 66]], "foot": -18.0, "bars": [1, 1],
		"tall": 100.0, "roof": "flat",
		"plan": [[-34, -152], [34, -152], [128, -52], [128, 100], [-128, 100], [-128, -52]],
		"walls_have": [[["windows", 0, [[0.0, 60, 66]]]], [["windows", 0]], [["shelves", 0]], [["fire", -76], ["door", 0], ["arms", 78]], [["racks", 0]], [["windows", 0]]],
		"stuff": [["metal_office_desk", 0, -118, 66, 25, 180], ["vintage_spacecraft_instrument", -18, -118, 20, 14, 180, 25.6], ["vintage_spacecraft_instrument", 16, -118, 20, 14, 170, 25.6], ["scifi/Prop_Chair", -18, -92, 25, 38, 180], ["scifi/Prop_Chair", 18, -92, 25, 38, 180], ["scifi/Prop_Crate_Large", 104, 74, 28, 22, 10], ["scifi/Prop_Barrel2_Closed", 108, -34, 18, 26, 0]],
		"hangs": [], "eye": [Vector3(-84, 26, 82), Vector3(14, 6, -80)]},
	# A works, with the boiler in an alcove of its own.
	"steam": {"walls": ["r_brick", "7c4a3a"], "panel": ["r_rust", "6f4d36"], "sill": 24.0, "wood": ["r_table", "5a3c26"], "floor": ["r_floor", "4a3322"],
		"rug": false, "chair": ["metal_stool_01", 15, 33], "lamp": "pipe", "flame": "ffb45c", "view": "chimneys", "panes": [[-22.0, 38, 96], [22.0, 38, 96]], "foot": -8.0, "bars": [5, 11],
		"tall": 148.0, "roof": "flat",
		"plan": [[-150, -78], [-50, -78], [-50, -136], [50, -136], [50, -78], [150, -78], [150, 100], [-150, 100]],
		"walls_have": [[["windows", 0]], [["pipes", 0]], [["fire", 0]], [["pipes", 0]], [["windows", 0]], [["arms", 0]], [["pipes", -112], ["shelves", 0], ["pipes", 112]], [["door", 0]]],
		"stuff": [["old_drill_press", 122, -50, 28, 56, -30], ["old_drill_press", 92, -54, 28, 56, 10], ["metal_tool_chest", -100, -58, 32, 30, 0], ["wine_barrel_01", -128, -54, 25, 29, 0], ["metal_office_desk", 96, 62, 66, 26, 160], ["bench_vice_01", 76, 56, 13, 13, 150, 26.6], ["metal_jug", 112, 68, 10, 13, 0, 26.6], ["wine_barrel_01", -118, 76, 25, 29, 0], ["wine_barrel_01", -94, 82, 25, 29, 60]],
		"hangs": [["modern_ceiling_lamp_01", 88, 10, 86, 24, 46, -2], ["modern_ceiling_lamp_01", 0, 64, 92, 24, 46, -2]], "eye": [Vector3(-118, 40, 82), Vector3(24, 14, -60)]},
	# The great cabin, right aft: she narrows to the stern, and there is no headroom.
	"pirate": {"walls": ["r_planks", "7a5636"], "panel": ["r_planks", "4e331d"], "sill": 22.0, "wood": ["r_table", "6a452a"], "floor": ["r_floor", "5b4027"],
		"rug": true, "chair": ["WoodenChair_01", 24, 58], "lamp": "lantern", "flame": "ffb45c", "view": "sea",
		"panes": [[-48.0, 10, 38], [-36.0, 10, 38], [-24.0, 10, 38], [-12.0, 10, 38], [0.0, 10, 38], [12.0, 10, 38], [24.0, 10, 38], [36.0, 10, 38], [48.0, 10, 38]], "foot": -8.0, "bars": [2, 5],
		"tall": 86.0, "roof": "flat",
		"plan": [[-72, -120], [72, -120], [114, -40], [114, 112], [-114, 112], [-114, -40]],
		"walls_have": [[["windows", 0]], [["ports", 0]], [["fire", 0]], [["door", -44], ["arms", 58]], [["shelves", 0]], [["ports", 0]]],
		"stuff": [["wine_barrel_01", 92, 88, 26, 30, 0], ["wine_barrel_01", 66, 94, 26, 30, 40], ["treasure_chest", -30, -84, 36, 24, 0], ["treasure_chest", 24, -86, 30, 20, 14]],
		"hangs": [["lantern_chandelier_01", 0, -62, 52, 22, 32, 10], ["lantern_chandelier_01", 62, 40, 52, 22, 32, 10]], "eye": [Vector3(-88, 10, 94), Vector3(16, -8, -46)]},
	# A living room, with a table in the bay of the window.
	"everyday": {"walls": ["paint", "9fae9a"], "panel": ["paint", "9fae9a"], "sill": 0.0, "wood": ["r_table", "8a6440"], "floor": ["r_parquet", "9a7048"],
		"rug": true, "chair": ["dining_chair_02", 22, 40], "lamp": "globe", "flame": "ffd9a4", "view": "street", "panes": [[0.0, 44, 52]], "foot": -10.0, "bars": [2, 2],
		"tall": 98.0, "roof": "flat",
		"plan": [[-155, -76], [-50, -76], [-32, -116], [32, -116], [50, -76], [155, -76], [155, 105], [-155, 105]],
		"walls_have": [[["fire", 0]], [["windows", 0, [[0.0, 26, 52]]]], [["windows", 0]], [["windows", 0, [[0.0, 26, 52]]]], [["books", 0]], [["arms", 0]], [["door", 0], ["lamps", -100], ["lamps", 100]], [["shelves", 0]]],
		"stuff": [["modern_coffee_table_01", 88, 14, 46, 16, 0], ["tea_set_01", 88, 14, 26, 6, 90, 16.4], ["mid_century_lounge_chair", 76, 66, 36, 38, 200], ["mid_century_lounge_chair", -84, -6, 36, 38, 200], ["potted_plant_01", 134, 84, 26, 56, 0], ["potted_plant_01", -134, 86, 26, 56, 60], ["television_02", 122, -52, 20, 19, -30]],
		"hangs": [["modern_ceiling_lamp_01", 0, 0, 74, 20, 40, -2], ["modern_ceiling_lamp_01", 88, 14, 70, 16, 34, -2]], "eye": [Vector3(-122, 20, 74), Vector3(22, -4, -34)]},
	# A library in a house nobody else lives in, that ends in five tall windows.
	"horror": {"walls": ["r_wallpaper", "6f6a5c"], "panel": ["r_planks", "2c2420"], "sill": 27.0, "wood": ["r_table", "35261e"], "floor": ["r_floor", "2e241c"],
		"rug": true, "chair": ["WoodenChair_01", 24, 58], "lamp": "oil", "flame": "f2d48a", "view": "moor", "panes": [[0.0, 24, 100]], "foot": -6.0, "bars": [],
		"tall": 146.0, "roof": "flat",
		"plan": [[-92, -56], [-80, -106], [-32, -140], [32, -140], [80, -106], [92, -56], [92, 164], [-92, 164]],
		"walls_have": [[["windows", 0]], [["windows", 0]], [["windows", 0]], [["windows", 0]], [["windows", 0]], [["fire", -54], ["arms", 50]], [["door", 0]], [["books", -58], ["shelves", 50]]],
		"stuff": [["gothic_statue", 0, -108, 44, 52, 0], ["grave/coffin-old", 40, 128, 40, 18, 30], ["ArmChair_01", -56, 110, 34, 40, 130], ["vintage_grandfather_clock_01", -66, -70, 28, 64, 30]],
		"hangs": [["Chandelier_01", 0, 96, 84, 50, 36, 14], ["Chandelier_01", 0, -72, 92, 40, 30, 12]], "eye": [Vector3(-62, 28, 132), Vector3(14, 10, -50)]},
}

## What is on the low shelf under the trophies (up 15.2), and on the floor beneath it, left of
## the windows and then right: [model, along, up, out, how wide, how tall, turned].
const LOW := {
	"fantasy": [[["book_encyclopedia_set_01", -11, 15.2, 4.4, 21, 9.5, 0], ["book_encyclopedia_set_01", 11, 15.2, 4.4, 21, 9.5, 0], ["treasure_chest", 0, 0, 7, 30, 13.5, 0]],
		[["book_encyclopedia_set_01", -11, 15.2, 4.4, 21, 9.5, 0], ["book_encyclopedia_set_01", 11, 15.2, 4.4, 21, 9.5, 0], ["treasure_chest", 0, 0, 7, 30, 13.5, 0]]],
	"norse": [[["metal_jug", -14, 15.2, 4.4, 9, 9, 0], ["brass_goblets#brass_goblet_01", -4, 15.2, 4.4, 9, 6, 0], ["brass_goblets#brass_goblet_02", 3, 15.2, 4.4, 9, 6, 40], ["treasure_chest", 4, 0, 7, 30, 13.5, 0]],
		[["book_encyclopedia_set_01", 8, 15.2, 4.4, 21, 8, 0], ["survival/resource-wood", -8, 0, 7, 22, 10, 0], ["wooden_stool_01", 14, 0, 9, 14, 13, 0]]],
	"cyber": [[["boombox", -9, 15.2, 4.4, 17, 10.4, 0], ["classic_laptop", 11, 15.2, 4.6, 12, 10, -10], ["metal_tool_chest", -8, 0, 7, 20, 13, 0], ["exterior_aircon_unit#exterior_aircon_unit_rusted", 13, 0, 6, 20, 13.5, 0]],
		[["television_02", -10, 15.2, 5, 11, 10.4, 12], ["gamepad", 6, 15.2, 4.6, 8, 3, 30], ["scifi/Prop_Crate_Large", -10, 0, 7, 18, 13, 0], ["scifi/Prop_Barrel1", 12, 0, 7, 13, 13.5, 0]]],
	"space": [[["vintage_spacecraft_instrument", -8, 15.2, 4.6, 14, 10, 0], ["moon_rock_01#moon_rock_01_LOD0", 11, 15.2, 4.4, 12, 6, 0], ["scifi/Prop_Crate_Large", 0, 0, 7, 20, 13, 0]],
		[["vintage_spacecraft_instrument", 8, 15.2, 4.6, 14, 10, 0], ["classic_laptop", -11, 15.2, 4.6, 12, 10, 8], ["scifi/Prop_Barrel2_Closed", -9, 0, 7, 13, 13.5, 0], ["scifi/Prop_Crate", 9, 0, 7, 15, 12, 10]]],
	"steam": [[["chemistry_set", 0, 15.2, 4.4, 26, 10.4, 0], ["metal_tool_chest", -8, 0, 7, 22, 13.5, 0], ["metal_jug", 14, 0, 7, 10, 13, 0]],
		[["mantel_clock_01", -8, 15.2, 4.4, 15, 8, 0], ["bench_vice_01", 10, 15.2, 4.6, 9, 9, 0], ["wine_barrel_01", -8, 0, 7, 12, 13.6, 0], ["metal_tool_chest", 10, 0, 7, 20, 13, 0]]],
	"pirate": [[["lambis_shell", -13, 15.2, 4.4, 9, 5, 20], ["brass_goblets#brass_goblet_01", -3, 15.2, 4.4, 9, 6, 0], ["metal_jug", 6, 15.2, 4.4, 9, 9, 0], ["seadogs_compass", 14, 15.2, 4.4, 8, 6, 0], ["treasure_chest", 0, 0, 7, 30, 13.5, 0]],
		[["book_encyclopedia_set_01", 6, 15.2, 4.4, 21, 8, 0], ["lambis_shell", -14, 15.2, 4.4, 8, 5, 140], ["wine_barrel_01", -12, 0, 7, 12, 13.6, 0], ["wine_barrel_01", 1, 0, 7, 12, 13.6, 50], ["cannon_01#cannon_01_ball", 14, 0, 7, 12, 6, 0]]],
	"everyday": [[["decorative", -11, 15.2, 4.4, 21, 9, 0], ["gamepad", 8, 15.2, 4.4, 8, 3, 20], ["boombox", -6, 0, 6, 20, 12.5, 0]],
		[["tea_set_01", 0, 15.2, 4.4, 26, 6, 0], ["decorative", 4, 0, 6, 24, 11, 0]]],
	"horror": [[["book_encyclopedia_set_01", -11, 15.2, 4.4, 21, 9.5, 0], ["mantel_clock_01", 11, 15.2, 4.4, 15, 8, 0], ["treasure_chest", 0, 0, 7, 30, 13.5, 0]],
		[["brass_goblets#brass_goblet_01", -12, 15.2, 4.4, 9, 6, 0], ["book_encyclopedia_set_01", 6, 15.2, 4.4, 21, 9.5, 0], ["grave/coffin-old", 0, 0, 7, 32, 12, 90]]],
}

## On the table, beside the map: [model, x: of its width, and past that, z: of its depth, and
## past that, how wide, how tall, turned, up].
const CLUTTER := {
	"fantasy": [["brass_goblets#brass_goblet_01", 1, 12.1, 0.3, 0, 9, 6.4, 0, 0], ["brass_goblets#brass_goblet_03", 0, -11.5, 0.42, 0, 9, 6, 80, 0], ["seadogs_compass", 0.5, 0, 0, -5.6, 9, 5.4, 20, 0]],
	"norse": [["brass_goblets#brass_goblet_01", 1, 12.1, 0.3, 0, 9, 6.4, 0, 0], ["brass_goblets#brass_goblet_03", 0, -11.5, 0.42, 0, 9, 6, 80, 0], ["metal_jug", 0.5, 0, 0, -6, 9, 8.4, 20, 0]],
	"cyber": [["classic_laptop", 0.5, 0, 0, -6.4, 13, 9.4, 0, 0], ["gamepad", 1, 9, 0.92, 0, 8, 4, 200, 0]],
	"space": [["vintage_spacecraft_instrument", 0.5, 0, 0, -6.2, 12, 8, 0, 0], ["moon_rock_01#moon_rock_01_LOD0", 1, 11, 0.32, 0, 7, 5, 40, 0]],
	"steam": [["bench_vice_01", 1, 11.4, 0.3, 0, 7, 8, -60, 0], ["mantel_clock_01", 0.5, 0, 0, -6, 13, 6.2, 0, 0], ["seadogs_compass", 0, -11, 0.42, 0, 8, 5, 60, 0]],
	"pirate": [["lambis_shell", 1, 11.6, 0.3, 0, 6, 4, 30, 0], ["brass_goblets#brass_goblet_03", 0, -11.5, 0.42, 0, 9, 6, 80, 0], ["seadogs_compass", 0.5, 0, 0, -5.6, 9, 5.4, 20, 0]],
	"everyday": [["tea_set_01", 0.5, 0, 0, -6, 24, 5.4, 0, 0], ["gamepad", 0, -9, 0.6, 0, 8, 4, 160, 0], ["gamepad", 1, 9.6, 0.5, 0, 8, 4, 200, 0]],
	"horror": [["brass_goblets#brass_goblet_01", 1, 12.1, 0.3, 0, 9, 6.4, 0, 0], ["mantel_clock_01", 0.5, 0, 0, -6, 13, 6.2, 0, 0]],
}


## A model's file from its short name: `thing#part` is in assets3d/room, `pack/thing` on the board's own shelf.
static func at(what: String) -> String:
	if what == "decorative":      # books, for a room with no encyclopedias in it
		what = "book_encyclopedia_set_01"
	if what.contains("/"):
		return what
	var thing := what.get_slice("#", 0)
	return "../room/%s/%s" % [thing, what]


static func put(r, what: String, p: Vector3, wide: float, tall: float, turn := 0.0) -> void:
	r.put(at(what), p, wide, tall, turn)


## How high up and how far out the shelf for the deeds is, over whatever warms the room.
static func ledge(fam: String) -> Vector2:
	return Vector2(GROUND + 22.3, 11.0) if fam == "everyday" else Vector2(GROUND + 30.6, 5.0)


# ── Windows and screens ─────────────────────────────────────────────────────

static func view(m, into: Node3D, kind: String, p: Vector3, size: Vector2, across := 0.0, bright := 1.0) -> void:
	var q := MeshInstance3D.new()
	q.mesh = QuadMesh.new()
	q.position = p
	q.scale = Vector3(size.x, size.y, 1.0)
	var mat := ShaderMaterial.new()
	mat.shader = OUTSIDE
	mat.set_shader_parameter("kind", VIEWS[kind])
	mat.set_shader_parameter("ink", Color(str(BattleRoom.look("sky")[2])))
	mat.set_shader_parameter("size", size)
	mat.set_shader_parameter("across", across)
	mat.set_shader_parameter("bright", bright)
	q.material_override = mat
	q.layers = m.ROOM
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	into.add_child(q)


static func windows(m, r, into: Node3D, panes: Array) -> void:
	var k: Dictionary = m.kind
	var foot: float = k["foot"]
	var frame: Color = Color("e2ddd0") if m.fam == "everyday" else (Props.of(Color("5a3c1e"), "r_table") if m.fam == "pirate" else m._wood)
	var span: float = absf(panes[0][0]) + panes[0][1] * 0.5
	for w in panes:
		var c := Vector3(w[0], foot, 0)
		var wide: float = w[1]
		var tall: float = w[2]
		view(m, into, k["view"], c + Vector3(0, tall * 0.5, 0.12), Vector2(wide, tall), w[0] + (into.position.x - m.mid.x if absf(into.rotation.y) < 1.4 else 0.0), 0.8)
		var thick := 0.9 if wide < 10.0 else 1.6
		for s in [-1.0, 1.0]:
			r.planed(c + Vector3(s * wide * 0.5, -thick * 0.5, 1.0), Vector3(thick, tall + thick, 2.0), frame, 0.25)
		for y in [0.0, tall]:
			r.planed(c + Vector3(0, y - thick * 0.5, 1.0), Vector3(wide + thick, thick, 2.2), frame, 0.25)
		if k["bars"].is_empty():
			r.box(c + Vector3(0, 0, 0.7), Vector3(0.7, tall, 0.9), frame)
			r.box(c + Vector3(0, tall * 0.5, 0.7), Vector3(wide, 0.9, 0.9), frame)
			m._lead_panes(r, c, wide, tall)
		else:
			var thin := 0.35 if m.fam in ["pirate", "steam"] else 0.8
			for i in range(1, k["bars"][0]):
				r.box(c + Vector3(wide * (float(i) / k["bars"][0] - 0.5), 0, 0.6), Vector3(thin, tall, 0.7), frame)
			for i in range(1, k["bars"][1]):
				r.box(c + Vector3(0, tall * i / k["bars"][1], 0.6), Vector3(wide, thin, 0.7), frame)
		if m.fam == "space":      # a port, not a window: its corners are filled
			for sx in [-1.0, 1.0]:
				for sy in [0.0, 1.0]:
					var q := c + Vector3(sx * wide * 0.5, sy * tall, 0.9)
					var iny := 9.0 if sy == 0.0 else -9.0
					r.tri(q, q + Vector3(-sx * 9, 0, 0), q + Vector3(0, iny, 0), frame, q + Vector3(0, 0, -9))
	var sky := Color(str(BattleRoom.look("sky")[2])).lightened(0.45)
	for i in 2 if span > 30.0 or panes.size() > 1 else 1:
		var col := sky
		if m.fam == "cyber":
			col = accent(m) if i == 0 else m._flame
		m._moon(into.transform * Vector3((i - 0.5) * span if span > 30.0 or panes.size() > 1 else 0.0, foot + 38.0, 2.0), col, k["bars"].is_empty(), into.rotation.y)
	if m.fam == "everyday":
		for s in [-1.0, 1.0]:
			curtain(m, r, Vector3(s * (span + 2.6), foot + 58.0, 2.6), 7.0, 78.0)
		rod(r, Vector3(-span - 6.5, foot + 58.5, 2.8), Vector3(span + 6.5, foot + 58.5, 2.8), 0.45, Props.of(Color("2a2a2c"), "r_metal"))
	elif m.fam == "pirate":      # a seat under the stern windows, and the gilding over them
		r.planed(Vector3(0, GROUND + 14, 6), Vector3(span * 2 + 5, 1.6, 12), m._wood, 0.4)
		r.box(Vector3(0, GROUND, 5.6), Vector3(span * 2 + 4, 14, 10.8), m._panel)
		r.planed(Vector3(0, GROUND + 15.6, 6), Vector3(span * 2 + 4, 2.4, 11), Props.of(m._cloth, "r_velvet"), 0.9)
		for s in [-1.0, 1.0]:
			rod(r, Vector3(s * 0.4, foot + 44, 1.6), Vector3(s * span, foot + 39.6, 1.6), 0.7, frame)
		r.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, foot + 44.4, 1.4))
		r.cyl(Vector3.ZERO, 2.6, 2.0, 1.2, frame, 8)
		r.at = Transform3D.IDENTITY


# ── What warms the room ─────────────────────────────────────────────────────

## The fire itself, and the shelf over it that every kind of room has.
static func fire(m, r, into: Node3D) -> void:
	var led := ledge(m.fam)
	if m.fam == "everyday":
		_telly(m, r, into)
		return
	if m.fam == "steam":
		_stove(m, r)
	else:
		_chimney(m, r)
	r.planed(Vector3(0, led.x - 1.6, 4), Vector3(56, 1.6, 9.5), m._wood, 0.4)
	match m.fam:
		"fantasy":
			r.at = Transform3D(Basis(), Vector3(0, GROUND + 52, 4.3))
			put(r, "fancy_picture_frame_01", Vector3.ZERO, 22, 17)
			r.at = Transform3D.IDENTITY
			_seats(m, into, "ArmChair_01", 32, 38)
		"norse":
			put(r, "kite_shield", Vector3(0, GROUND + 50, 5.6), 24, 25)
			for s in [-1.0, 1.0]:
				r.at = Transform3D(Basis(Vector3(0, 0, 1), s * 0.75), Vector3(s * 8.0, GROUND + 50, 4.8))
				put(r, "wooden_axe", Vector3.ZERO, 26, 27, 90)
				r.at = Transform3D.IDENTITY
				put(r, "wooden_stool_01", Vector3(s * 30.0, GROUND, 18), 17, 18, s * 30)
			put(r, "stone_fire_pit", Vector3(0, GROUND, 17), 27, 9)
			for i in 9:
				r.flames.append([Vector3(-5.0 + i * 1.25, GROUND + 2.0, 17.0 + r.rng.randf_range(-3, 3)), 5.0, 5.0 + 6.0 * r.rng.randf(), m._flame, 1.0])
		"horror":
			put(r, "ornate_mirror_01", Vector3(0, GROUND + 47, 4.6), 26, 34)
			_seats(m, into, "ArmChair_01", 32, 38)
		"pirate":
			_wheel(m, into, Vector3(0, GROUND + 60, 6.0), 9.5)
			put(r, "wine_barrel_01", Vector3(-31, GROUND, 15), 24, 28, 20)
			put(r, "treasure_chest", Vector3(31, GROUND, 14), 28, 17, -12)
		"cyber":
			_fan(m, r, into, Vector3(0, GROUND + 61, 4.0), 11.0)
			for s in [-1.0, 1.0]:
				tube(r, Vector3(s * 27.0, GROUND + 26, 1.2), Vector3(s * 27.0, GROUND + 78, 1.2), 0.5, accent(m))
				r.lights.append([Vector3(s * 27.0, GROUND + 52, 7), accent(m), 3.0, 40.0, false])
				put(r, "scifi/Prop_Locker", Vector3(s * 34.0, GROUND, 8), 14, 26)
		"space":
			view(m, into, "radar", Vector3(0, GROUND + 60, 4.6), Vector2(24, 18), 0.0, 0.9)
			frame_round(r, Vector3(0, GROUND + 60, 4.6), Vector2(24, 18), m._wood)
			for s in [-1.0, 1.0]:
				put(r, "scifi/Prop_Locker", Vector3(s * 31.0, GROUND, 8), 16, 29)
		"steam":
			for s in [-1.0, 1.0]:
				put(r, "modular_industrial_pipes_01#modular_industrial_pipes_01_pipe02", Vector3(s * 34.0, GROUND, 5.0), 9, 78)
			gauge(m, r, into, Vector3(0, GROUND + 62, 1.4), 7.5, 0.5)
			for s in [-1.0, 1.0]:
				gauge(m, r, into, Vector3(s * 11.5, GROUND + 57, 1.0), 3.4, 0.9 + s * 0.3)
			put(r, "old_drill_press", Vector3(30.0, GROUND, 14), 24, 42, -20)
			put(r, "wine_barrel_01", Vector3(-30.0, GROUND, 15), 22, 25, 20)


static func _seats(m, into: Node3D, what: String, wide: float, tall: float) -> void:
	for s in [-1.0, 1.0]:
		m.stand_aside(at(what), into.transform * Vector3(s * 33.0, GROUND + 0.4, 17.0), into.rotation.y + deg_to_rad(180 + s * 60), wide, tall, m._cloth.lightened(0.15) if what == "ArmChair_01" else Color.WHITE)


## A chimney breast and what burns in it: logs, or in a world of steel a row of hot bars.
static func _chimney(m, r) -> void:
	var stuff: Color = {"norse": Props.of(Color("6d7278"), "r_oldstone"), "horror": Props.of(Color("4c4a4a"), "r_castle"), "pirate": Props.of(Color("6e4638"), "r_brick"),
		"cyber": Props.of(Color("3b4352"), "r_plate"), "space": Props.of(Color("7b8494"), "steel")}.get(m.fam, Props.of(Color("7d7468"), "r_oldstone"))
	for s in [-1.0, 1.0]:
		r.planed(Vector3(s * 13, GROUND, 3), Vector3(7, 29, 8), stuff, 0.4)
	r.box(Vector3(0, GROUND + 21, 3), Vector3(19, 8, 8), stuff)
	r.box(Vector3(0, GROUND, 0.6), Vector3(19, 21, 0.6), Color("0c0a0a"))
	r.planed(Vector3(0, GROUND, 6), Vector3(38, 1.4, 14), stuff, 0.4)
	r.box(Vector3(0, GROUND + 30.6, 1.5), Vector3(24, m.tall - 31, 5), stuff)
	if m._lamp == "tube":
		var hot: Color = Color("ff5a1e") if m.fam == "cyber" else m._flame
		for i in 6:
			tube(r, Vector3(-8.0 + i * 3.2, GROUND + 3, 3.0), Vector3(-8.0 + i * 3.2, GROUND + 19, 3.0), 0.55, hot)
		for y in [6.0, 11.0, 16.0]:
			rod(r, Vector3(-9.4, GROUND + y, 5.4), Vector3(9.4, GROUND + y, 5.4), 0.35, Props.of(Color("2a2e36"), "r_metal"))
		r.lights.append([Vector3(0, GROUND + 10, 9), hot, 8.0, 80.0, true])
		return
	for i in 4:
		r.lying(Vector3(-6 + (i % 2) * 1.5, GROUND + 2.6 + (i / 2) * 1.9, 2.5 + (i % 2) * 2.4), Vector3(0, 0, -PI / 2), 1.2, 1.1, 11, Props.of(Color("3a2718"), "r_planks"), 10)
	for i in 26:      # embers
		r.lump(Vector3(r.rng.randf_range(-7, 7), GROUND + 1.7, r.rng.randf_range(1.6, 6.0)), Vector3(0.9, 0.5, 0.8), Color("ff5a14").darkened(r.rng.randf_range(0.1, 0.7)), 0.0, 3, 4)
	for i in 11:
		var tall: float = 9.0 + 7.0 * r.rng.randf() * (1.0 - absf(i - 5) / 7.0)
		r.flames.append([Vector3(-6.0 + i * 1.2, GROUND + 3.0, 2.4 + r.rng.randf_range(-0.8, 1.6)), 6.5, tall, m._flame, 1.0])
	r.lights.append([Vector3(0, GROUND + 9, 9), m._flame, 9.0, 84.0, true])


## An old drum with a door cut in it.
static func _stove(m, r) -> void:
	r.planed(Vector3(0, GROUND, 10), Vector3(40, 1.4, 22), Props.of(Color("4a4642"), "r_brick"), 0.4)
	r.box(Vector3(0, GROUND, 0.2), Vector3(44, 29, 0.8), Props.of(Color("5a5a5c"), "r_rust"))
	put(r, "barrel_stove", Vector3(0, GROUND + 1.4, 12), 24, 25)
	rod(r, Vector3(0, GROUND + 22, 0), Vector3(0, GROUND + 23, 8), 2.2, Props.of(Color("3a3634"), "r_rust"), false, 14)
	r.planed(Vector3(0, GROUND + 7, 20.2), Vector3(11, 9.5, 1.2), Props.of(Color("2c2a2a"), "r_rust"), 0.3)
	r.box(Vector3(0, GROUND + 8.4, 20.7), Vector3(8.6, 6.8, 0.3), Color("ff7a24"), 0.0, true)
	for i in 5:
		r.box(Vector3(-3.4 + i * 1.7, GROUND + 8.2, 20.95), Vector3(0.45, 7.2, 0.3), Color("191615"))
	for i in 5:
		r.flames.append([Vector3(-3.0 + i * 1.5, GROUND + 8.4, 21.3), 2.6, 4.4 + 2.0 * r.rng.randf(), m._flame, 1.0])
	r.lights.append([Vector3(0, GROUND + 12, 27), m._flame, 9.0, 84.0, true])


## What a living room gathers round.
static func _telly(m, r, into: Node3D) -> void:
	put(r, "modern_wooden_cabinet", Vector3(0, GROUND, 11), 80, 22.3)
	var c := Vector3(0, GROUND + 58, 1.9)
	r.planed(c + Vector3(0, -13.6, -0.9), Vector3(47, 27.2, 1.6), Color("0a0a0c"), 0.3)
	view(m, into, "telly", c + Vector3(0, 0, 0.1), Vector2(45.4, 25.8), 0.0, 1.0)
	r.lights.append([c + Vector3(0, 0, 16), Color("9cc4ff"), 6.0, 70.0, true])
	put(r, "potted_plant_01", Vector3(-35, GROUND, 24), 22, 46)
	m.stand_aside(at("mid_century_lounge_chair"), into.transform * Vector3(32.0, GROUND + 0.4, 30.0), into.rotation.y + deg_to_rad(215), 34, 36, Color.WHITE)


# ── The door ────────────────────────────────────────────────────────────────

static func door(m, r, into: Node3D, half: float) -> void:
	var iron := Props.of(Color("3a3836"), "r_rust")
	match m.fam:
		"fantasy", "norse", "horror":
			r.box(Vector3(0, GROUND, 0.4), Vector3(58, 27.8, 1.4), Color("0c0a0a"))
			put(r, "large_castle_door", Vector3(0, GROUND, 2.4), 90, 69)
			if m.fam == "horror":
				put(r, "gothic_statue", Vector3(-46, GROUND, 20), 40, 46, 12)
				put(r, "grave/coffin-old", Vector3(48, GROUND, 15), 40, 18, 90)
			else:
				put(r, "wine_barrel_01", Vector3(43, GROUND, 17), 26, 30, 30)
		"cyber":
			r.box(Vector3(0, GROUND, 0.4), Vector3(33, 66, 1.2), Color("0c0a0a"))
			put(r, "rollershutter_door#rollershutter_door_graffiti", Vector3(0, GROUND, 8.0), 60, 69)
			put(r, "exterior_aircon_unit#exterior_aircon_unit_rusted", Vector3(-38, GROUND + 50, 8), 26, 26)
			put(r, "metal_tool_chest", Vector3(38, GROUND, 11), 28, 26)
			put(r, "scifi/Prop_Barrel1", Vector3(-38, GROUND, 13), 20, 26)
			put(r, "security_camera_01", Vector3(29, GROUND + 66, 7), 13, 9, -20)
			_duct(r, Vector3(half - 4.0, GROUND + 78, 9), half - 28.0)
			ring(r, Vector3(40, GROUND + 52, 1.6), 9.0, 0.45, m._flame, true)
			for i in 3:
				tube(r, Vector3(35.0 + i * 5.0, GROUND + 47.5, 1.8), Vector3(33.6 + i * 5.0 + 1.4, GROUND + 57, 1.8), 0.45, accent(m))
			r.lights.append([Vector3(40, GROUND + 52, 9), m._flame, 3.5, 44.0, false])
		"space":
			_hatch(m, r)
			put(r, "scifi/Prop_Crate_Tarp_Large", Vector3(46, GROUND, 15), 30, 28, 8)
			put(r, "scifi/Prop_Barrel2_Closed", Vector3(-44, GROUND, 13), 20, 27)
			_duct(r, Vector3(-28, GROUND + 78, 9), half - 32.0)
		"steam":
			_leaves(r, iron, Props.of(Color("8a5a34"), "r_rust"))
			ring(r, Vector3(0, GROUND + 34, 6.0), 6.5, 0.7, Props.of(Color("b0803c"), "r_metal"))
			for a in 3:
				var way := Vector3(cos(a * PI / 3), sin(a * PI / 3), 0) * 6.5
				rod(r, Vector3(0, GROUND + 34, 6) - way, Vector3(0, GROUND + 34, 6) + way, 0.45, Props.of(Color("b0803c"), "r_metal"))
			for x in [-27.0, 27.0]:
				put(r, "modular_industrial_pipes_01#modular_industrial_pipes_01_pipe02", Vector3(x, GROUND, 5), 9, 78)
			put(r, "vintage_grandfather_clock_01", Vector3(50, GROUND, 12), 30, 62)
			put(r, "wine_barrel_01", Vector3(-46, GROUND, 16), 25, 29, 30)
			lever(r, Vector3(35, GROUND + 38, 1.2), 0.5)
			lever(r, Vector3(41, GROUND + 38, 1.2), -0.4)
		"pirate":
			_leaves(r, m._wood, Props.of(Color("5a3c24"), "r_planks"))
			ring(r, Vector3(-9, GROUND + 46, 3.4), 4.4, 0.8, Props.of(Color("b0803c"), "r_metal"))
			ring(r, Vector3(9, GROUND + 46, 3.4), 4.4, 0.8, Props.of(Color("b0803c"), "r_metal"))
			for s in [-1.0, 1.0]:
				put(r, "wine_barrel_01", Vector3(s * 40.0, GROUND, 15), 24, 28, s * 30)
		"everyday":
			var white := Color("e2ddd0")
			for s in [-1.0, 1.0]:
				r.planed(Vector3(s * 18.5, GROUND, 1.0), Vector3(3.4, 68, 2.4), white, 0.4)
			r.planed(Vector3(0, GROUND + 66, 1.0), Vector3(40.4, 3.6, 2.6), white, 0.4)
			r.planed(Vector3(0, GROUND, 0.6), Vector3(34, 66, 1.4), white, 0.3)
			for x in [-1.0, 1.0]:
				for y in [[5, 23], [32, 30]]:
					r.planed(Vector3(x * 7.8, GROUND + y[0], 1.3), Vector3(12, y[1], 0.9), white, 0.45)
			rod(r, Vector3(13.4, GROUND + 33, 1.2), Vector3(13.4, GROUND + 33.01, 3.4), 0.5, Props.of(Color("9a9a9c"), "r_metal"))
			rod(r, Vector3(8.6, GROUND + 33, 3.4), Vector3(13.8, GROUND + 33.1, 3.4), 0.5, Props.of(Color("9a9a9c"), "r_metal"))
			put(r, "modern_coffee_table_01", Vector3(-46, GROUND, 12), 40, 17, 90)
			put(r, "television_02", Vector3(-46, GROUND + 15.6, 12), 17, 17, 8)
			put(r, "potted_plant_01", Vector3(26, GROUND, 13), 18, 38)


## Two leaves of a door, ironed.
static func _leaves(r, frame: Color, leaf: Color) -> void:
	for s in [-1.0, 1.0]:
		r.planed(Vector3(s * 19.5, GROUND, 1.4), Vector3(4, 66, 3.4), frame, 0.6)
		r.planed(Vector3(s * 8.8, GROUND, 1.0), Vector3(17.2, 62, 2.0), leaf, 0.4)
		for y in [7.0, 29.0, 52.0]:
			r.planed(Vector3(s * 9.4, GROUND + y, 2.2), Vector3(15, 3.0, 0.9), Props.of(Color("35322f"), "r_metal"), 0.3)
			for i in 4:
				r.lump(Vector3(s * (3.6 + i * 3.8), GROUND + y + 1.5, 2.8), Vector3.ONE * 0.55, Props.of(Color("4a4642"), "r_metal"), 0.0, 4, 8)
	r.planed(Vector3(0, GROUND + 62, 1.4), Vector3(43, 5, 3.6), frame, 0.6)


static func _hatch(m, r) -> void:
	var skin := Props.of(Color("9aa3b2"), "steel")
	r.planed(Vector3(0, GROUND, 1.0), Vector3(50, 69, 3.0), Props.of(Color("3e4654"), "steel"), 1.0)
	for s in [-1.0, 1.0]:
		r.planed(Vector3(s * 9.4, GROUND + 2, 2.0), Vector3(18.2, 62, 2.4), skin, 0.8)
		r.planed(Vector3(s * 9.4, GROUND + 36, 3.0), Vector3(9, 18, 0.8), Color("10151d"), 0.3)
		tube(r, Vector3(s * 21.6, GROUND + 4, 3.0), Vector3(s * 21.6, GROUND + 64, 3.0), 0.45, m._flame)
		r.lights.append([Vector3(s * 24.0, GROUND + 44, 10), m._flame, 3.0, 46.0, false])
	for i in 7:      # hazard stripes
		r.box(Vector3(-15.0 + i * 5.0, GROUND + 28, 3.3), Vector3(2.6, 3.0, 0.2), Color("d9a21b"), 0.0)


# ── The wall for arms ───────────────────────────────────────────────────────

static func arms(m, r, into: Node3D) -> void:
	var lamps := 44.0
	r.lights.append([Vector3(0, 6.0, 44.0), m._flame.lerp(Color.WHITE, 0.3), 5.0, 70.0, false])
	match m.fam:
		"fantasy", "horror":
			put(r, "GothicCabinet_01", Vector3(0, GROUND, 13), 60, 58)
			put(r, "marble_bust_01", Vector3(0, GROUND + 58, 13), 12, 14)
			for s in [-1.0, 1.0]:
				m._stick(r, "03", Vector3(s * 14.0, GROUND + 58, 13), 17.0)
			if m.fam == "horror":
				put(r, "vintage_grandfather_clock_01", Vector3(-31.0, GROUND, 11), 27, 62)
				put(r, "ornate_mirror_01", Vector3(31.0, GROUND + 32, 1.6), 24, 32)
				lamps = 21.5
			else:
				for s in [-1.0, 1.0]:
					_crossed(r, "../weapons/Sword_Big", Vector3(s * 32.0, 2.0, 1.2), 9.0, 30.0)
					put(r, "kite_shield", Vector3(s * 32.0, 2.0, 3.0), 30, 27)
		"norse":
			_board(m, r, 58.0)
			for s in [-1.0, 1.0]:
				put(r, "kite_shield", Vector3(s * 30.0, GROUND + 38, 3.0), 26, 30)
				_crossed(r, at("wooden_axe"), Vector3(s * 14.0, GROUND + 36, 2.0), 0.0, 24.0, 90.0, s)
				put(r, "brass_goblets#brass_goblet_01", Vector3(s * 17.0, GROUND + 22, 10), 8, 6.5, s * 40)
				m._stick(r, "02", Vector3(s * 24.0, GROUND + 22, 10), 13.0)
			put(r, "bull_head", Vector3(0, GROUND + 22, 10), 22, 26)
			lamps = 44.0
		"cyber":
			put(r, "metal_office_desk", Vector3(0, GROUND, 16), 58, 23)
			put(r, "classic_laptop", Vector3(-13, GROUND + 22.8, 15), 18, 14, 14)
			put(r, "television_02", Vector3(14, GROUND + 22.8, 13), 17, 16, -10)
			view(m, into, "radar", Vector3(0, GROUND + 53, 1.8), Vector2(27, 18), 0.0, 0.9)
			r.planed(Vector3(0, GROUND + 43, 0.9), Vector3(29, 20, 1.4), Color("0a0a0c"), 0.3)
			for s in [-1.0, 1.0]:
				put(r, "steel_frame_shelves_01", Vector3(s * 34.0, GROUND, 9), 21, 44, 0)
				put(r, "scifi/Prop_Crate", Vector3(s * 34.0, GROUND + 11.6, 9), 11, 8)
				put(r, "boombox" if s < 0.0 else "metal_tool_chest", Vector3(s * 34.0, GROUND + 20.6, 9), 14, 8)
				tube(r, Vector3(s * 18.5, GROUND + 45, 1.6), Vector3(s * 18.5, GROUND + 69, 1.6), 0.45, accent(m))
			sign_(m, r, into, WorldSkin.world_name(GameState.world_id()), Vector3(0, GROUND + 73, 2.0), 0.17, accent(m))
			lamps = 25.0
		"space":
			put(r, "metal_office_desk", Vector3(0, GROUND, 16), 58, 23)
			for s in [-1.0, 1.0]:
				put(r, "vintage_spacecraft_instrument", Vector3(s * 16.0, GROUND + 22.8, 14), 19, 13, -s * 8)
				put(r, "scifi/Prop_Locker", Vector3(s * 34.0, GROUND, 8), 16, 31)
			put(r, "moon_rock_01#moon_rock_01_LOD0", Vector3(0, GROUND + 22.8, 17), 10, 6)
			view(m, into, "radar", Vector3(0, GROUND + 58, 2.0), Vector2(34, 24), 0.0, 0.9)
			frame_round(r, Vector3(0, GROUND + 58, 2.0), Vector2(34, 24), m._wood)
			lamps = 26.0
		"steam":
			_bench(m, r)
			put(r, "bench_vice_01", Vector3(-22, GROUND + 25, 15), 12, 12, 0)
			put(r, "chemistry_set", Vector3(6, GROUND + 25, 12), 36, 15)
			put(r, "metal_tool_chest", Vector3(17, GROUND, 13), 24, 19)
			var brass := Props.of(Color("b0803c"), "r_metal")
			var dark := Props.of(Color("7a6a58"), "r_rust")
			gear(m, into, Vector3(-9, GROUND + 63, 2.4), 10.0, 0.4, brass)
			gear(m, into, Vector3(7.2, GROUND + 63, 2.4), 6.4, -0.625, dark)
			gear(m, into, Vector3(15.6, GROUND + 55, 2.4), 5.4, 0.74, brass)
			for i in 3:
				lever(r, Vector3(-36.0 + i * 5.0, GROUND + 38, 1.2), [0.5, -0.5, 0.2][i])
			gauge(m, r, into, Vector3(30, GROUND + 46, 1.0), 5.0, 0.7)
			put(r, "modular_industrial_pipes_01#modular_industrial_pipes_01_pipe03", Vector3(34, GROUND, 6), 26, 40)
			lamps = 27.0
		"pirate":
			_board(m, r, 56.0)
			put(r, "dutch_ship_large_01", Vector3(0, GROUND + 22, 12), 46, 40)
			for s in [-1.0, 1.0]:
				_crossed(r, at("wooden_handle_saber"), Vector3(s * 33.0, GROUND + 34, 1.6), 9.0, 27.0, 90.0)
				put(r, "wine_barrel_01", Vector3(s * 34.0, GROUND, 13), 20, 23, s * 30)
			lamps = 24.0
		"everyday":
			m.stand_aside(at("sofa_02"), into.transform * Vector3(0, GROUND + 0.4, 19), into.rotation.y, 62, 26, Color.WHITE)
			for i in 3:
				var c := Vector3(-19.0 + i * 19.0, GROUND + 42 + (i % 2) * 2.0, 1.0)
				picture(m, r, into, c, Vector2(14, 18), i)
			put(r, "potted_plant_01", Vector3(-36, GROUND, 13), 21, 47)
			bookcase(r, Vector3(36, GROUND, 10), 24.0)
			lamps = 29.0
	for s in [-1.0, 1.0]:
		m._sconce(r, Vector3(s * lamps, 12, 0))


## The walls between: what there is more of in a room this size.
static func extra(m, r, into: Node3D, what: String, half: float) -> void:
	match what:
		"banners":
			for s in [-1.0, 1.0]:
				m._banner(r, Vector3(s * 26.0, GROUND + 92, 1.0))
				m._sconce(r, Vector3(s * 40.0, 12, 0))
			put(r, "kite_shield", Vector3(0, GROUND + 48, 3.0), 34, 38)
			_crossed(r, at("wooden_axe") if m.fam == "norse" else "../weapons/Sword_Big", Vector3(0, GROUND + 48, 1.4), 9.0, 40.0, 90.0 if m.fam == "norse" else 0.0)
			_board(m, r, 60.0)
			for s in [-1.0, 1.0]:
				m._stick(r, "03", Vector3(s * 22.0, GROUND + 22, 10), 16.0)
			put(r, "treasure_chest", Vector3(0, GROUND + 22, 10), 22, 14)
		"books":
			var n := int(minf(half, 46.0) * 2.0 / 40.0)
			for i in n:
				bookcase(r, Vector3((i - (n - 1) * 0.5) * 41.0, GROUND, 11), 40.0)
				if m.fam == "horror":      # and more on top of them, up to the dark
					bookcase(r, Vector3((i - (n - 1) * 0.5) * 41.0, GROUND + 60, 11), 40.0)
			r.lights.append([Vector3(0, 14.0, 34.0), m._flame.lerp(Color.WHITE, 0.3), 4.5, 60.0, false])
		"racks":
			for s in [-1.0, 1.0]:
				put(r, "steel_frame_shelves_01", Vector3(s * 26.0, GROUND, 11), 38, 76)
				put(r, "scifi/Prop_Crate", Vector3(s * 26.0 - 8, GROUND + 20.4, 11), 14, 11)
				put(r, "television_02", Vector3(s * 26.0 + 8, GROUND + 20.4, 11), 13, 13, -10)
				put(r, "vintage_spacecraft_instrument" if m.fam == "space" else "boombox", Vector3(s * 26.0, GROUND + 36.0, 11), 20, 12)
				m._sconce(r, Vector3(s * 50.0, 12, 0))
			tube(r, Vector3(0, GROUND + 14, 1.4), Vector3(0, GROUND + 76, 1.4), 0.5, accent(m) if m.fam == "cyber" else m._flame)
			r.lights.append([Vector3(0, GROUND + 46, 12), accent(m) if m.fam == "cyber" else m._flame, 6.0, 70.0, false])
		"pipes":
			var wide := minf(half, 30.0)
			for s in [-1.0, 1.0]:
				put(r, "modular_industrial_pipes_01#modular_industrial_pipes_01_pipe02", Vector3(s * (wide - 7.0), GROUND, 6), 10, 84)
				rod(r, Vector3(s * (wide - 7.0), GROUND + 83, 6), Vector3(s * (wide - 7.0) + 0.01, GROUND + m.tall, 6), 3.4, Props.of(Color("4c6058"), "r_rust"), false, 16)
			for y in [58.0, 66.0]:
				rod(r, Vector3(-wide - 2, GROUND + y, 3), Vector3(wide + 2, GROUND + y + 0.01, 3), 1.5, Props.of(Color("a8763a"), "r_metal"), false, 14)
			gauge(m, r, into, Vector3(0, GROUND + 48, 1.2), 5.0, 0.6)
			for s in [-1.0, 1.0]:
				lever(r, Vector3(s * 5.0, GROUND + 36, 1.2), s * 0.5)
			m._sconce(r, Vector3(0, 40, 0))
		"ports":      # a gun run out on each side
			var c := Vector3(0, GROUND + 11, 0)
			view(m, into, "sea", c + Vector3(0, 13, 0.12), Vector2(26, 26), into.position.x - m.mid.x, 0.8)
			for s in [-1.0, 1.0]:
				r.planed(c + Vector3(s * 14, -1.5, 1.0), Vector3(3, 29, 3), m._wood, 0.4)
				r.planed(c + Vector3(0, 12.5 + s * 14, 1.0), Vector3(31, 3, 3), m._wood, 0.4)
				m._sconce(r, Vector3(s * 26.0, 12, 0))
			r.at = Transform3D(Basis(Vector3.RIGHT, -1.0), c + Vector3(0, 28, 2))
			r.planed(Vector3.ZERO, Vector3(27, 25, 1.6), m._dim(m._wood, 0.1), 0.4)
			r.at = Transform3D.IDENTITY
			put(r, "cannon_01", Vector3(0, GROUND, 30), 60, 28, 180)
			for i in 3:
				put(r, "cannon_01#cannon_01_ball", Vector3(28 + (i % 2) * 6, GROUND, 14 + i * 5), 12, 6, i * 50)
		"lamps":
			for s in [-1.0, 1.0]:
				m._sconce(r, Vector3(s * minf(half - 8.0, 26.0), 12, 0))
			for i in 2:
				picture(m, r, into, Vector3((i - 0.5) * 24.0, GROUND + 40, 1.0), Vector2(18, 24), i)


static func _crossed(r, path: String, c: Vector3, apart: float, tall: float, turn := 0.0, only := 0.0) -> void:
	for t in [-1.0, 1.0]:
		if only == 0.0 or only == t:
			r.at = Transform3D(Basis(Vector3(0, 0, 1), t * 0.62), c + Vector3(t * apart, 0, 0))
			r.put(path, Vector3.ZERO, tall, tall, turn)
	r.at = Transform3D.IDENTITY


## A long low case, for what is worth showing.
static func _board(m, r, wide: float) -> void:
	r.box(Vector3(0, GROUND + 2, 9), Vector3(wide - 2, 18.4, 14), m._panel)
	r.planed(Vector3(0, GROUND + 20.4, 9.4), Vector3(wide, 1.6, 16.4), m._wood, 0.4)
	r.planed(Vector3(0, GROUND, 9.2), Vector3(wide, 3, 15.6), m._dim(m._wood, 0.15), 0.5)
	for i in 4:
		var x := (i - 1.5) * (wide - 3) / 4.0
		r.planed(Vector3(x, GROUND + 4.4, 15.9), Vector3((wide - 3) / 4.0 - 1.4, 14.6, 1.0), m._wood, 0.45)
		r.lump(Vector3(x + (3.6 if i % 2 == 0 else -3.6), GROUND + 12, 16.8), Vector3.ONE * 0.7, Props.of(Color("9a7430"), "r_metal"), 0.0, 5, 10)


static func _bench(m, r) -> void:
	r.planed(Vector3(-2, GROUND + 22, 12), Vector3(62, 3, 20), m._wood, 0.4)
	r.planed(Vector3(-2, GROUND + 5, 12), Vector3(58, 1.6, 17), m._dim(m._wood, 0.2), 0.3)
	for x in [-30.0, 26.0]:
		for z in [4.0, 20.0]:
			r.planed(Vector3(x, GROUND, z), Vector3(3.4, 22, 3.4), m._dim(m._wood, 0.2), 0.4)


# ── Pieces ──────────────────────────────────────────────────────────────────

## The brighter colour of a room of neon: the one its owner hung the others in.
static func accent(m) -> Color:
	var c: Color = m._cloth
	return Color.from_hsv(fposmod(c.h - 0.06, 1.0) if c.h > 0.9 or c.h < 0.05 else c.h, 0.85, 1.0)


static func rod(r, a: Vector3, b: Vector3, thick: float, col: Color, glow := false, n := 10) -> void:
	if b.y < a.y:
		var t := a
		a = b
		b = t
	r.at = Transform3D(Basis(Quaternion(Vector3.UP, (b - a).normalized())), a)
	r.cyl(Vector3.ZERO, thick, thick, a.distance_to(b), col, n, glow)
	r.at = Transform3D.IDENTITY


## Neon, and what holds it off the wall.
static func tube(r, a: Vector3, b: Vector3, thick: float, col: Color) -> void:
	rod(r, a, b, thick, col, true, 8)
	for e in [a, b]:
		r.lump(e, Vector3.ONE * thick * 1.7, Color("1a1c22"), 0.0, 4, 8)


static func ring(r, c: Vector3, wide: float, thick: float, col: Color, glow := false) -> void:
	for i in 28:
		var a := TAU * i / 28.0
		var b := TAU * (i + 1.06) / 28.0
		rod(r, c + Vector3(cos(a), sin(a), 0) * wide, c + Vector3(cos(b), sin(b), 0) * wide, thick, col, glow, 8)


static func sign_(m, r, into: Node3D, text: String, c: Vector3, big: float, col: Color) -> void:
	m._words(into, text, c, big, Color(col.r * 2.6, col.g * 2.6, col.b * 2.6))
	r.lights.append([c + Vector3(0, 0, 9), col, 4.0, 52.0, false])


static func frame_round(r, c: Vector3, size: Vector2, col: Color) -> void:
	for s in [-1.0, 1.0]:
		r.planed(c + Vector3(s * size.x * 0.5, -size.y * 0.5 - 0.8, 0.2), Vector3(1.6, size.y + 1.6, 1.8), col, 0.4)
		r.planed(c + Vector3(0, s * size.y * 0.5 - 0.8, 0.2), Vector3(size.x + 1.6, 1.6, 1.8), col, 0.4)


## A framed look at another world: each has the view from one of the windows in this list.
static func picture(m, r, into: Node3D, c: Vector3, size: Vector2, which: int) -> void:
	view(m, into, ["hills", "sea", "fjord"][which % 3], c + Vector3(0, size.y * 0.5, 0.3), size * 0.86, which * 9.0, 0.8)
	for s in [-1.0, 1.0]:
		r.planed(c + Vector3(s * size.x * 0.5, 0, 0.2), Vector3(0.9, size.y, 1.2), Color("191919"), 0.2)
		r.planed(c + Vector3(0, (s * 0.5 + 0.5) * (size.y - 0.9), 0.2), Vector3(size.x, 0.9, 1.2), Color("191919"), 0.2)
	r.box(c + Vector3(0, 0.4, -0.2), Vector3(size.x - 0.6, size.y - 0.8, 0.4), Color("d9d5ca"))


static func bookcase(r, p: Vector3, wide: float) -> void:
	put(r, "wooden_bookshelf_worn", p, wide, wide * 1.5)
	var tall := wide * 1.5
	for i in 5:
		var row: float = p.y + tall * (0.055 + 0.158 * i)
		put(r, "book_encyclopedia_set_01", Vector3(p.x + (wide * 0.08 if i % 2 == 0 else -wide * 0.08), row, p.z), wide * 0.62, tall * 0.115, 0.0)


static func curtain(m, r, top: Vector3, wide: float, tall: float) -> void:
	var col := Props.of(m._cloth, "r_velvet")
	var fold := func(x: float) -> float: return 0.9 * sin(x * 2.4) + 0.3 * sin(x * 5.1 + 1.0)
	for i in 40:
		var x0 := -wide * 0.5 + wide * i / 40.0
		var x1 := x0 + wide / 40.0
		var a := top + Vector3(x0, 0, fold.call(x0) * 0.6)
		var b := top + Vector3(x1, 0, fold.call(x1) * 0.6)
		var c := top + Vector3(x1 * 1.1, -tall, fold.call(x1))
		var d := top + Vector3(x0 * 1.1, -tall, fold.call(x0))
		r.tri(a, b, c, col, top + Vector3(0, -tall * 0.5, -40))
		r.tri(a, c, d, col, top + Vector3(0, -tall * 0.5, -40))


## Square ducting along the top of a wall, leftwards from `p`.
static func _duct(r, p: Vector3, run: float) -> void:
	var one := 36.0
	var i := 0
	while i * one < run - 4.0:
		put(r, "modular_airduct_rectangular_01#modular_airduct_rectangular_01_tripple_01", p + Vector3(-(i + 0.5) * one, 0, 0), one, 11, 90)
		i += 1


## A cogwheel that turns: `speed` in radians a second. Two that mesh turn against each other.
static func gear(m, into: Node3D, c: Vector3, wide: float, speed: float, col: Color) -> void:
	var node := Node3D.new()
	node.position = c
	into.add_child(node)
	var q := Props.new("steam")
	q.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO)
	q.cyl(Vector3(0, -0.8, 0), wide * 0.88, wide * 0.88, 1.6, col, 40)
	q.cyl(Vector3(0, 0.82, 0), wide * 0.7, wide * 0.7, 0.05, Color("17120f"), 40)
	q.cyl(Vector3(0, 0.8, 0), wide * 0.2, wide * 0.16, 1.2, col, 20)
	var teeth := int(wide * 2.2)
	for i in teeth:
		q.at = Transform3D(Basis(Vector3(0, 0, 1), TAU * i / teeth), Vector3.ZERO)
		q.box(Vector3(0, wide * 0.84, 0), Vector3(wide * TAU / teeth * 0.46, wide * 0.18, 1.6), col)
	for i in 5:
		q.at = Transform3D(Basis(Vector3(0, 0, 1), TAU * i / 5), Vector3.ZERO)
		q.box(Vector3(0, wide * 0.1, 0.85), Vector3(wide * 0.13, wide * 0.64, 0.7), col)
	q.at = Transform3D.IDENTITY
	m._stand(q, node, m.ROOM)
	m.moving.append([node, "spin", speed])


static func gauge(m, r, into: Node3D, c: Vector3, wide: float, speed: float) -> void:
	r.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), c)
	r.cyl(Vector3.ZERO, wide, wide * 0.94, wide * 0.3, Props.of(Color("b0803c"), "r_metal"), 32)
	r.cyl(Vector3(0, wide * 0.3, 0), wide * 0.82, wide * 0.82, 0.05, Color("e4dcc6"), 32)
	r.at = Transform3D.IDENTITY
	for i in 11:
		var a := deg_to_rad(225.0 - 27.0 * i)
		var way := Vector3(cos(a), sin(a), 0)
		rod(r, c + way * wide * 0.62 + Vector3(0, 0, wide * 0.3 + 0.1), c + way * wide * 0.76 + Vector3(0, 0, wide * 0.3 + 0.1), wide * 0.02, Color("a02418") if i > 8 else Color("1c1612"), false, 5)
	m._words(into, "PSI", c + Vector3(0, -wide * 0.42, wide * 0.3 + 0.15), wide * 0.0055, Color("1c1612"))
	for i in 9:      # where it should not go
		var a := deg_to_rad(18.0 - 7.5 * i)
		var b := deg_to_rad(10.0 - 7.5 * i)
		rod(r, c + Vector3(cos(a), sin(a), 0) * wide * 0.7 + Vector3(0, 0, wide * 0.3 + 0.08), c + Vector3(cos(b), sin(b), 0) * wide * 0.7 + Vector3(0, 0, wide * 0.3 + 0.08), wide * 0.05, Color("b02a18"), false, 5)
	var node := Node3D.new()
	node.position = c + Vector3(0, 0, wide * 0.3 + 0.25)
	into.add_child(node)
	var q := Props.new("steam")
	q.box(Vector3(0, -wide * 0.12, 0), Vector3(wide * 0.06, wide * 0.76, 0.12), Color("1c1612"))
	m._stand(q, node, m.ROOM)
	m.moving.append([node, "shake", speed])


static func lever(r, p: Vector3, lean: float) -> void:
	var iron := Props.of(Color("4a4642"), "r_rust")
	r.planed(p + Vector3(0, -5, 0), Vector3(3.2, 10, 1.4), iron, 0.3)
	r.box(p + Vector3(0, -4, 0.75), Vector3(0.8, 8, 0.1), Color("120f0d"))
	var end := p + Vector3(0, sin(lean) * 6.0, 1.0 + cos(lean) * 6.0)
	rod(r, p + Vector3(0, 0, 0.6), end, 0.45, Props.of(Color("9a9a98"), "r_metal"))
	r.lump(end, Vector3.ONE * 1.1, Color("8a1c16"), 0.0, 6, 12)


## Something big pulls the air out of the back of the noodle bar.
static func _fan(m, r, into: Node3D, c: Vector3, wide: float) -> void:
	r.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), c)
	r.cyl(Vector3(0, 0.2, 0), wide, wide, 0.1, Color("0a2a33").lerp(m._flame, 0.35), 40, true)
	r.at = Transform3D.IDENTITY
	ring(r, c + Vector3(0, 0, 1.0), wide + 0.6, 1.2, Props.of(Color("2c313b"), "r_metal"))
	var node := Node3D.new()
	node.position = c + Vector3(0, 0, 1.4)
	into.add_child(node)
	var q := Props.new("cyber")
	for i in 5:
		q.at = Transform3D(Basis(Vector3(0, 0, 1), TAU * i / 5) * Basis(Vector3.UP, 0.5), Vector3.ZERO)
		q.box(Vector3(0, wide * 0.1, 0), Vector3(wide * 0.42, wide * 0.84, 0.3), Props.of(Color("1c2028"), "r_metal"))
	q.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO)
	q.cyl(Vector3(0, -0.8, 0), wide * 0.2, wide * 0.16, 2.2, Props.of(Color("4a5262"), "r_metal"), 18)
	q.at = Transform3D.IDENTITY
	m._stand(q, node, m.ROOM)
	m.moving.append([node, "spin", -2.4])
	for i in 3:
		rod(r, c + Vector3(-wide, (i - 1) * wide * 0.5, 3.4), c + Vector3(wide, (i - 1) * wide * 0.5 + 0.01, 3.4), 0.25, Props.of(Color("2c313b"), "r_metal"))
	r.lights.append([c + Vector3(0, 0, 8), m._flame, 5.0, 60.0, false])


## The wheel of the first ship you took.
static func _wheel(m, into: Node3D, c: Vector3, wide: float) -> void:
	var node := Node3D.new()
	node.position = c
	into.add_child(node)
	var q := Props.new("pirate")
	var brass := Props.of(Color("b0803c"), "r_metal")
	ring(q, Vector3.ZERO, wide, 0.9, m._wood)
	ring(q, Vector3(0, 0, 0.7), wide, 0.35, brass)
	for i in 8:
		var way := Vector3(cos(TAU * i / 8), sin(TAU * i / 8), 0)
		rod(q, way * wide * 0.15, way * wide * 1.12, 0.5, m._wood)
		rod(q, way * wide * 1.12, way * wide * 1.38, 0.75, m._wood)
	q.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO)
	q.cyl(Vector3(0, -1.0, 0), wide * 0.24, wide * 0.2, 2.4, brass, 24)
	q.at = Transform3D.IDENTITY
	m._stand(q, node, m.ROOM)
	m.moving.append([node, "sway", 0.12])
