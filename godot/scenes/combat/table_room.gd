extends RefCounted
## The player's battle room: a map spread on a big table with the field standing on it, and
## four walls round it that hold what they have won (`BattleRoom`). One square of the field
## is an inch here, and everything keeps to that, so a candle towers over the miniatures.
##
## The camera walks round outside the walls as often as inside. Each wall and what stands
## against it is one node, and `see` puts away the ones it would be looking through.

const Props := preload("res://scenes/combat/board_props.gd")
const SLAB := 0.5            # how thick the field is, above the map it stands on
const ROOM := 4              # the light layers of the walls, and of the table and what lies on it:
const TABLE := 8             # the light over the field is too bright for them
const GROUND := -34.0
const TALL := 104.0
const SHELVES := [-3.0, 8.5, 20.0]      # how high they hang
const MOST := 30             # figures on the shelves: each is a painted model of its own
const DEED_ORDER := ["hundred", "fifty", "ten", "first", "giant", "many", "unhurt", "thread", "mercy"]

const FLAME := preload("res://scenes/combat/flame.gdshader")

var lights: Array = []       # [place, colour, energy, reach, does it throw shadows]
static var _burning: ShaderMaterial = null
static var _card: QuadMesh = null
var _walls: Array = []       # [Node3D, a place on it, the way it faces]
var _into: Node3D
var _solid: Material
var _glow: Material
var _steel := false
var _wood: Color             # tables, shelves, beams, and...
var _panel: Color            # ...what the walls are lined with
var moons: Array = []        # what comes in by the windows
## What a choice of wall is made of here.
const REAL := {"stonewall": "r_blocks", "boards": "r_planks", "brick": "r_brick", "plaster": "r_plaster", "crypt": "r_castle"}
const ROOMY := "../room/"
## Where the wicks are on each candlestick, in parts of its height.
const STICKS := {"01": [Vector3(0.011, 1, 0.01)], "02": [Vector3(0.011, 1, 0.01), Vector3(-0.255, 0.956, 0.01), Vector3(0.275, 0.954, 0.01)],
	"03": [Vector3(0.008, 1, 0.007), Vector3(-0.095, 0.908, 0.174), Vector3(0.102, 0.905, 0.188), Vector3(-0.108, 0.905, -0.169), Vector3(0.113, 0.905, -0.183), Vector3(0.213, 0.899, 0.007), Vector3(-0.198, 0.899, 0.007)]}
var _cloth: Color
var _flame: Color
static var _figures := {}    # path -> Mesh: thirty of them are not read again for every fight


func _init(into: Node3D, fam: String, n: Vector2, solid: Material, glow: Material) -> void:
	_into = into
	_solid = solid
	_glow = glow
	_steel = fam in ["cyber", "space"]
	var p := Props.new(fam)
	p.rng.seed = 7
	_wood = Props.of(Color(str(BattleRoom.look("wood")[2])), "steel" if _steel and BattleRoom.own("wood") else "r_table")
	_panel = _wood if _steel and BattleRoom.own("wood") else Props.of(_wood, "r_planks")
	_cloth = Color(str(BattleRoom.look("cloth")[2]))
	_flame = Color(p.look["glow"], 1.0) if _steel and BattleRoom.own("light") else Color(str(BattleRoom.look("light")[2]))
	_table(p, n)
	_stand(p, _into, TABLE)
	_honour("left", Vector3(-6.0, -SLAB, n.y * 0.3))
	_honour("right", Vector3(n.x + 6.0, -SLAB, n.y * 0.24))
	var mid := Vector3(n.x * 0.5, 0, n.y * 0.5)
	var side := n.x * 0.5 + 58.0
	var deep := n.y * 0.5 + 30.0
	_floor(fam, mid, side, deep)
	_ceiling(fam, mid, side, deep)
	# Each wall is built facing you, with its middle at zero, then stood where it belongs.
	for w in [[Vector3(0, 0, -deep), 0.0, side, _north], [Vector3(side, 0, 0), -PI / 2, deep, _hearth], [Vector3(0, 0, deep), PI, side, _south], [Vector3(-side, 0, 0), PI / 2, deep, _arms]]:
		var at := Node3D.new()
		at.position = mid + w[0]
		at.rotation.y = w[1]
		_into.add_child(at)
		var r := Props.new(fam)
		r.rng.seed = 11
		_wall(r, w[2])
		(w[3] as Callable).call(r, at, w[2])
		_stand(r, at, ROOM)
		for l in r.lights:
			if l.size() == 5:
				lights.append([at.transform * l[0], l[1], l[2], l[3], l[4]])
		_walls.append([at, at.position, Vector3(0, 0, 1).rotated(Vector3.UP, w[1])])


## Read the figures for the shelves in the background, so the first fight does not wait for them.
static func warm() -> void:
	for k in BattleRoom.beaten().slice(0, MOST):
		var path := BattleRoom.figure(k)
		if path != "" and not _figures.has(path):
			ResourceLoader.load_threaded_request(path)


## Put away the walls between this eye and the table.
func see(eye: Vector3) -> void:
	for w in _walls:
		w[0].visible = (eye - w[1]).dot(w[2]) > 1.0


# ── The table ───────────────────────────────────────────────────────────────

func _table(p: Props, n: Vector2) -> void:
	var mid := Vector3(n.x * 0.5, 0, n.y * 0.5)
	p.planed(mid + Vector3(0, -SLAB - 2.2, 1.0), Vector3(n.x + 30, 2.2, n.y + 22), _wood, 0.5)
	p.box(mid + Vector3(0, -SLAB - 5.0, 1.0), Vector3(n.x + 24, 2.8, n.y + 16), _dim(_wood, 0.25))
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var at := mid + Vector3(x * (n.x * 0.5 + 10), GROUND, 1.0 + z * (n.y * 0.5 + 6))
			p.planed(at, Vector3(3.6, -SLAB - 5.0 - GROUND, 3.6), _dim(_wood, 0.2), 0.6)
			p.planed(at, Vector3(5.2, 4.0, 5.2), _dim(_wood, 0.3), 0.8)
	var paper := Props.of(Color("6f7c8c") if _steel else Color("b89a68"), "r_plaster")
	p.box(mid + Vector3(0, -SLAB, 0), Vector3(n.x + 7, 0.05, n.y + 6), paper, 0.012)
	p.box(mid + Vector3(-n.x * 0.3, -SLAB, n.y * 0.46), Vector3(n.x * 0.5, 0.03, 9), _dim(paper, 0.12), -0.16)
	for s in [-1.0, 1.0]:      # the ruled border every map has
		p.box(mid + Vector3(0, -SLAB + 0.05, s * (n.y * 0.5 + 1.6)), Vector3(n.x + 3.6, 0.01, 0.12), Color("4a3018"), 0.012)
		p.box(mid + Vector3(s * (n.x * 0.5 + 1.8), -SLAB + 0.05, 0), Vector3(0.12, 0.01, n.y + 3.2), Color("4a3018"), 0.012)
	var top := -SLAB
	var far := -5.0
	var left := -6.5
	var right := n.x + 6.5
	for c in [["02", left, far, 12.5], ["01", left - 3.4, far + 3.4, 8.0], ["02", right, far - 0.5, 13.5], ["01", right + 3.4, far + 3.4, 9.0], ["01", left - 2.0, n.y * 0.62, 9.0], ["01", right + 2.0, n.y * 0.55, 10.0]]:
		_stick(p, c[0], Vector3(c[1], top, c[2]), c[3])
	if _steel:
		for d in [[n.x * 0.3, far, 0.2], [right + 1.0, n.y * 0.85, -0.4], [left - 1.0, n.y * 0.86, 0.3]]:
			p.box(Vector3(d[0], top, d[1]), Vector3(6, 0.4, 4), p.look["metal"], d[2])
			p.box(Vector3(d[0], top + 0.4, d[1]), Vector3(5.4, 0.03, 3.4), Color(p.look["glow"], 1.0).darkened(0.55), d[2], true)
	else:
		for b in [[0.2, 0.0, "01", 0.1], [0.21, 1.65, "09", -0.22], [0.2, 3.1, "12", 0.35], [0.76, 0.0, "02", -0.12]]:
			_tome(p, Vector3(n.x * b[0], top + b[1], far - 0.8), b[2], b[3])
		p.put(ROOMY + "brass_goblets/brass_goblets#brass_goblet_01", Vector3(right + 5.6, top, n.y * 0.3), 9, 6.4)
		p.put(ROOMY + "brass_goblets/brass_goblets#brass_goblet_03", Vector3(left - 5.0, top, n.y * 0.42), 9, 6.0, 80)
		_open_book(p, Vector3(right + 3.2, top, n.y * 0.86), -0.35)
		p.cyl(Vector3(left - 3.4, top, n.y * 0.8), 1.0, 0.7, 1.5, Color("15161c"), 10)     # ink, and the quill in it
		p.lying(Vector3(left - 3.4, top + 1.0, n.y * 0.8), Vector3(-0.5, 0, 0.5), 0.05, 0.22, 7.0, Color("ddd6c6"), 4)
	p.put(ROOMY + "seadogs_compass/seadogs_compass", Vector3(n.x * 0.5, top, far - 0.6), 9, 5.4, 20)
	for d in [[left + 0.6, n.y + 2.0, 0.4], [left + 2.6, n.y + 4.0, 1.1], [right - 1.0, n.y + 3.6, 0.2], [n.x * 0.42, n.y + 5.6, 0.8]]:
		_die(p, Vector3(d[0], top, d[1]), d[2])
	p.at = Transform3D(Basis(), Vector3(left - 1.2, top + 0.75, n.y + 4.4))
	p.lump(Vector3.ZERO, Vector3(0.95, 0.85, 0.95), _cloth, 0.0, 3, 5)        # the twenty-sider
	p.at = Transform3D.IDENTITY
	for i in 11:
		p.cyl(Vector3(right + 1.0 + p.rng.randf_range(-1.6, 1.6), top + 0.09 * (i % 3), n.y * 0.78 + p.rng.randf_range(-1.6, 1.6)), 0.5, 0.5, 0.1, Props.of(Color("c89b3c"), "r_metal"), 16)


# ── The room ────────────────────────────────────────────────────────────────

func _floor(fam: String, mid: Vector3, side: float, deep: float) -> void:
	var r := Props.new(fam)
	r.box(mid + Vector3(0, GROUND - 1, 0), Vector3(side * 2, 1, deep * 2), Props.of(_dim(_wood, 0.1), "steel" if _steel else "r_floor"))
	r.box(mid + Vector3(0, GROUND, 0), Vector3(side * 1.5, 0.3, deep * 1.55), Props.of(_cloth, "r_carpet"))      # the rug, and its border
	r.box(mid + Vector3(0, GROUND + 0.3, 0), Vector3(side * 1.4, 0.05, deep * 1.42), Props.of(Color("a98238"), "r_carpet"))
	r.box(mid + Vector3(0, GROUND + 0.35, 0), Vector3(side * 1.36, 0.05, deep * 1.37), Props.of(_cloth.darkened(0.25), "r_carpet"))
	# A seat for everyone who will ever play here.
	_stand(r, _into, ROOM)
	var chair := "scifi/Prop_Chair" if _steel else ROOMY + "WoodenChair_01/WoodenChair_01"
	var row := side * 0.27
	for c in [[-row, deep - 13.0, 180], [row, deep - 13.0, 180], [-row, 13.0 - deep, 0], [row, 13.0 - deep, 0], [-side + 32.0, 0.0, 90]]:      # none by the fire: it would hide it
		var at := Node3D.new()
		at.position = mid + Vector3(c[0], GROUND + 0.4, c[1])
		at.rotation.y = deg_to_rad(c[2])
		_into.add_child(at)
		var q := Props.new(fam)
		q.put(chair, Vector3.ZERO, 24, 37 if _steel else 58)
		_stand(q, at, ROOM)
		_walls.append([at, at.position, Vector3(0, 0, 1).rotated(Vector3.UP, at.rotation.y)])      # a tall back: not between you and the board


## Only for whoever looks up from inside.
func _ceiling(fam: String, mid: Vector3, side: float, deep: float) -> void:
	var at := Node3D.new()
	at.position = mid + Vector3(0, GROUND + TALL, 0)
	_into.add_child(at)
	var r := Props.new(fam)
	for c in [[-1.0, -1.0], [1.0, 1.0]]:
		r.tri(Vector3(c[0] * side, 0, c[1] * deep), Vector3(side, 0, -deep), Vector3(-side, 0, deep), _dim(_panel, 0.35), Vector3(0, 9, 0))
	for i in range(-3, 4):
		r.box(Vector3(i * side / 3.5, -5.0, 0), Vector3(5, 5.0, deep * 2), _dim(_wood, 0.25))
	_stand(r, at, ROOM)
	_walls.append([at, at.position, Vector3.DOWN])


## A wall, from the inside only: from behind it is not there.
func _wall(r: Props, half: float) -> void:
	var pick: Array = BattleRoom.look("walls")[2]
	var stone := Props.of(Color("4a4f5c"), "steel") if _steel and BattleRoom.own("walls") else Props.of(Color(str(pick[1])), REAL[str(pick[0])])
	r.box(Vector3(0, GROUND, -1), Vector3(half * 2, TALL, 1), stone)
	r.box(Vector3(0, GROUND, -0.5), Vector3(half * 2, 27, 1), _panel)      # panelling to the sill
	var i := -half + 6.0
	while i < half:
		r.planed(Vector3(i, GROUND + 3, 0.2), Vector3(2.0, 23, 1.0), _dim(_wood, 0.15), 0.35)
		i += 13.0
	r.planed(Vector3(0, GROUND, 0.2), Vector3(half * 2, 4, 1.6), _dim(_wood, 0.2), 0.5)
	r.planed(Vector3(0, GROUND + 26, 0.4), Vector3(half * 2, 1.8, 3.0), _wood, 0.5)
	r.planed(Vector3(0, GROUND + TALL - 9, 0.6), Vector3(half * 2, 7, 4), _dim(_wood, 0.15), 0.8)
	for s in [-1.0, 1.0]:
		r.box(Vector3(s * half, GROUND, 0), Vector3(6, TALL, 6), _dim(_wood, 0.2))


## Behind the table as you sit: windows, and on both sides the shelves with what you beat.
func _north(r: Props, at: Node3D, half: float) -> void:
	for w in [-0.5, 0.5]:
		_window(r, Vector3(w * 17.0, -5.0, 0))
		_moon(at.transform * Vector3(w * 17.0, 26.0, 2.0), Color(str(BattleRoom.look("sky")[2])))
	var keys := BattleRoom.beaten().filter(func(k): return BattleRoom.figure(k) != "")
	var wide := minf(half - 26.0, 44.0)
	var per := int(wide / 7.4)
	for s in [-1.0, 1.0]:
		var x: float = s * (19.5 + wide * 0.5)
		for lamp in [0.18, 0.82]:
			_sconce(r, Vector3(s * (19.5 + wide * lamp), 44.0, 0))
		r.lights.append([Vector3(x, 14.0, 26.0), _flame.lerp(Color.WHITE, 0.3), 4.5, 48.0, false])      # so that what was won can be seen
		for y in SHELVES:
			r.planed(Vector3(x, y - 1.1, 3.2), Vector3(wide, 1.1, 6.4), _wood, 0.25)
			for b in [-0.42, 0.42]:
				r.planed(Vector3(x + b * wide, y - 4.6, 1.2), Vector3(1.0, 3.5, 2.6), _dim(_wood, 0.2), 0.3)
		if not _steel:      # a low shelf of books, and a chest for what was carried home
			r.planed(Vector3(x, GROUND + 14, 4.0), Vector3(wide, 1.2, 8.0), _wood, 0.25)
			for b in 2:
				r.put(ROOMY + "book_encyclopedia_set_01/book_encyclopedia_set_01", Vector3(x + (b - 0.5) * 22.0 * minf(1.0, wide / 44.0), GROUND + 15.2, 4.4), minf(21.6, wide * 0.48), 9.5)
			r.put(ROOMY + "treasure_chest/treasure_chest", Vector3(x, GROUND, 7.0), 30, 13.5)
	for i in mini(keys.size(), mini(MOST, per * 6)):
		# The first ones at eye level, next to the windows, one side and then the other.
		var s := -1.0 if i % 2 == 0 else 1.0
		var row: float = SHELVES[[1, 0, 2][(i / 2) / per]]
		var x := s * (19.5 + 3.7 + ((i / 2) % per) * 7.4)
		_figure(at, r, keys[i], Vector3(x, row, 3.2), 7.6, 5.4)


## To the right: the fire, the shelf over it with your deeds, and a place of honour.
func _hearth(r: Props, at: Node3D, half: float) -> void:
	var stone := Props.of(Color("4d5260") if _steel else Color("7d7468"), "steel" if _steel else "r_oldstone")
	for s in [-1.0, 1.0]:
		r.box(Vector3(s * 13, GROUND, 3), Vector3(7, 29, 8), stone)
	r.box(Vector3(0, GROUND + 21, 3), Vector3(19, 8, 8), stone)
	r.box(Vector3(0, GROUND, 0.6), Vector3(19, 21, 0.6), Color("0c0a0a"))
	r.box(Vector3(0, GROUND, 6), Vector3(38, 1.4, 14), stone)
	r.planed(Vector3(0, GROUND + 29, 4), Vector3(56, 1.6, 9.5), _wood, 0.4)      # the mantel: at -3.4
	r.box(Vector3(0, GROUND + 30.6, 1.5), Vector3(24, TALL - 31, 5), stone)
	for i in 4:
		r.lying(Vector3(-6 + (i % 2) * 1.5, GROUND + 2.6 + (i / 2) * 1.9, 2.5 + (i % 2) * 2.4), Vector3(0, 0, -PI / 2), 1.2, 1.1, 11, Props.of(Color("3a2718"), "r_planks"), 10)
	for i in 26:      # embers
		r.lump(Vector3(r.rng.randf_range(-7, 7), GROUND + 1.7, r.rng.randf_range(1.6, 6.0)), Vector3(0.9, 0.5, 0.8), Color("ff5a14").darkened(r.rng.randf_range(0.1, 0.7)), 0.0, 3, 4)
	for i in 11:
		var tall := 9.0 + 7.0 * r.rng.randf() * (1.0 - absf(i - 5) / 7.0)
		r.flames.append([Vector3(-6.0 + i * 1.2, GROUND + 3.0, 2.4 + r.rng.randf_range(-0.8, 1.6)), 6.5, tall, _flame, 1.0])
	r.lights.append([Vector3(0, GROUND + 9, 9), _flame, 9.0, 84.0, true])
	var won: Dictionary = BattleRoom.data()["deeds"]
	var row := DEED_ORDER.filter(func(d): return won.has(d))
	for i in row.size():
		var s := -1.0 if i % 2 == 0 else 1.0
		_deed(r, at, row[i], Vector3(s * (8.0 + (i / 2) * 4.6), GROUND + 30.6, 5.0))
	var top := BattleRoom.honoured("mantel")
	if top != "":
		_figure(at, r, top, Vector3(0, GROUND + 30.6, 5.6), 15.0, 12.0)
	if not _steel:
		r.at = Transform3D(Basis(), Vector3(0, GROUND + 52, 4.3))
		r.put(ROOMY + "fancy_picture_frame_01/fancy_picture_frame_01", Vector3.ZERO, 22, 17)
		r.at = Transform3D.IDENTITY
		for s in [-1.0, 1.0]:
			var at_fire := Node3D.new()
			at_fire.position = at.transform * Vector3(s * 33.0, GROUND + 0.4, 17.0)
			at_fire.rotation.y = at.rotation.y + deg_to_rad(180 + s * 60)
			_into.add_child(at_fire)
			var q := Props.new("fantasy")
			q.put(ROOMY + "ArmChair_01/ArmChair_01", Vector3.ZERO, 32, 38)
			_stand(q, at_fire, ROOM, _cloth.lightened(0.15))
			_walls.append([at_fire, at_fire.position, Vector3(0, 0, 1).rotated(Vector3.UP, at_fire.rotation.y)])
	for s in [-1.0, 1.0]:
		_sconce(r, Vector3(s * 19.0, 12, 0))
		_banner(r, Vector3(s * minf(half - 9.0, 36.0), GROUND + 88, 1.0))


## Across from the windows: the door you came in by, and how many fights you have won.
func _south(r: Props, at: Node3D, half: float) -> void:
	if _steel:
		r.box(Vector3(0, GROUND, 0.6), Vector3(34, 62, 1.6), _dim(_wood, 0.25))
		for s in [-1.0, 1.0]:
			r.planed(Vector3(s * 7.6, GROUND, 1.4), Vector3(14.6, 58, 1.6), _wood)
	else:
		r.box(Vector3(0, GROUND, 0.4), Vector3(58, 27.8, 1.4), Color("0c0a0a"))
		r.put(ROOMY + "large_castle_door/large_castle_door", Vector3(0, GROUND, 2.4), 90, 80)
		r.put(ROOMY + "wine_barrel_01/wine_barrel_01", Vector3(half - 20.0, GROUND, 17), 26, 30, 30)
		r.put(ROOMY + "wine_barrel_01/wine_barrel_01", Vector3(half - 46.0, GROUND, 15), 26, 30, 110)
	r.lights.append([Vector3(0, 16.0, 30.0), _flame.lerp(Color.WHITE, 0.3), 4.5, 56.0, false])
	for s in [-1.0, 1.0]:
		_sconce(r, Vector3(s * 34.0, 12, 0))
		_banner(r, Vector3(s * 48.0, GROUND + 88, 1.0))
	var n := int(BattleRoom.data()["wins"])
	if n > 0:
		_words(at, "%d %s" % [n, "fight won" if n == 1 else "fights won"], Vector3(0, GROUND + 86, 1.6), 0.09, Color("d9b35c"))


## To the left: arms on the wall, and a long case under them.
func _arms(r: Props, _at: Node3D, half: float) -> void:
	for s in [-1.0, 1.0]:
		if not _steel:
			for t in [-1.0, 1.0]:
				r.at = Transform3D(Basis(Vector3(0, 0, 1), t * 0.62), Vector3(s * 32.0 + t * 9.0, 2.0, 1.2))
				r.put("../weapons/Sword_Big", Vector3.ZERO, 30, 30)
			r.at = Transform3D.IDENTITY
			r.put(ROOMY + "kite_shield/kite_shield", Vector3(s * 32.0, 2.0, 3.0), 30, 27)
		else:
			_banner(r, Vector3(s * minf(half - 9.0, 29.0), GROUND + 88, 1.0))
		_sconce(r, Vector3(s * 21.5 if _steel else s * minf(half - 6.0, 44.0), 12, 0))
	if _steel:
		for x in [-18.0, 0.0, 18.0]:
			r.put("scifi/Prop_Locker", Vector3(x, GROUND, 6), 16, 30)
	else:
		r.put(ROOMY + "GothicCabinet_01/GothicCabinet_01", Vector3(0, GROUND, 13), 60, 58)
		r.put(ROOMY + "marble_bust_01/marble_bust_01", Vector3(0, GROUND + 58, 13), 12, 14)
		for s in [-1.0, 1.0]:
			_stick(r, "03", Vector3(s * 14.0, GROUND + 58, 13), 17.0)


## A light on the wall, and the glow it throws on what hangs there.
func _sconce(r: Props, at: Vector3, bright := 7.0) -> void:
	r.planed(at + Vector3(0, -5.0, 2.4), Vector3(5.0, 1.0, 5.4), _dim(_wood, 0.1), 0.3)
	r.planed(at + Vector3(0, -8.6, 1.0), Vector3(1.4, 3.6, 2.2), _dim(_wood, 0.2), 0.3)
	_stick(r, "01", at + Vector3(0, -4.0, 2.8), 9.5, false)
	r.lights.append([at + Vector3(0, 7.4, 6.0), _flame, bright, 60.0, true])


func _banner(r: Props, top: Vector3) -> void:
	var w := 12.0
	r.lying(top + Vector3(-w * 0.6, 0, 0.9), Vector3(0, 0, -PI / 2), 0.4, 0.4, w * 1.2, Props.of(Color("9a7430"), "r_metal"), 12)
	var cloth := Props.of(_cloth, "r_velvet")
	for i in 24:      # hung in folds, not ironed flat
		var x0 := -w * 0.5 + w * i / 24.0
		var x1 := x0 + w / 24.0
		var z := func(x: float) -> float: return 0.5 + 0.38 * sin(x * 2.1) + 0.16 * sin(x * 5.3 + 1.0)
		var a := top + Vector3(x0, 0, z.call(x0) * 0.4 + 0.3)
		var b := top + Vector3(x1, 0, z.call(x1) * 0.4 + 0.3)
		var c := top + Vector3(x1, -25 - absf(x1), z.call(x1))      # cut in a swallow tail
		var d := top + Vector3(x0, -25 - absf(x0), z.call(x0))
		var strip := Props.of(Color("a98238"), "r_velvet") if absf(absf((x0 + x1) * 0.5) - w * 0.42) < 0.3 else cloth
		r.tri(a, b, c, strip, top + Vector3(0, -13, -40))
		r.tri(a, c, d, strip, top + Vector3(0, -13, -40))
	r.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), top + Vector3(0, -13, 1.0))
	r.cyl(Vector3.ZERO, 2.6, 2.6, 0.15, Props.of(Color("a98238"), "r_velvet"), 4)
	r.cyl(Vector3(0, 0.1, 0), 1.7, 1.7, 0.15, cloth, 4)
	r.at = Transform3D.IDENTITY


# ── What was won ────────────────────────────────────────────────────────────

func _honour(place: String, at: Vector3) -> void:
	var key := BattleRoom.honoured(place)
	if key == "":
		return
	var p := Props.new("fantasy")
	_figure(_into, p, key, at, 6.0, 5.0, TABLE)
	_stand(p, _into, TABLE)


## A creature you have beaten, on what it has earned: wood, bronze, silver, gold.
func _figure(into: Node3D, p: Props, key: String, at: Vector3, tall: float, wide: float, layer := ROOM) -> void:
	var path := BattleRoom.figure(key)
	if path == "":
		return
	var k: Dictionary = BattleRoom.data()["kills"][key]
	if not _figures.has(path):
		var coming := ResourceLoader.load_threaded_get_status(path) in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED]
		_figures[path] = ResourceLoader.load_threaded_get(path) if coming else load(path)
	var mesh := _figures[path] as Mesh
	if mesh == null:
		return
	var rank: Array = BattleRoom.plinth(int(k["n"]))
	var foot := Props.of(Color(str(rank[2])), "r_table" if rank[1] == "wood" else "r_metal")
	var h := tall * 0.13
	p.planed(at, Vector3(wide * 0.92, h * 0.6, wide * 0.7), foot, h * 0.1)
	p.planed(at + Vector3(0, h * 0.6, 0), Vector3(wide * 0.82, h * 0.4, wide * 0.62), foot, h * 0.08)
	var body := MeshInstance3D.new()
	body.mesh = mesh
	var box := mesh.get_aabb().size
	body.scale = Vector3.ONE * minf((tall - h) / box.y, wide / maxf(box.x, box.z))
	body.position = at + Vector3(0, h, 0)
	body.rotation.y = 0.12
	body.layers = layer
	var tint := Color(str(k.get("tint", "ffffff")))
	if tint != Color.WHITE:
		var skin := mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		skin.albedo_color = tint
		body.material_override = skin
	into.add_child(body)
	_words(into, "%s  ·  %d" % [str(k["name"]), int(k["n"])], at + Vector3(0, h * 0.36, wide * 0.35 + 0.05), wide * 0.0021, Color("1a120c"), layer)


## A letter seen small and at a slant falls to pieces unless it has smaller ones to fall back on.
static var _prints := {}
static func _print(f: Font) -> Font:
	if not _prints.has(f):
		var small := f.duplicate()
		small.set("generate_mipmaps", true)
		_prints[f] = small
	return _prints[f]


func _words(into: Node3D, text: String, at: Vector3, big: float, ink: Color, layer := ROOM) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = _print(Ui.display)
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.font_size = 48
	l.pixel_size = big
	l.modulate = ink
	l.outline_size = 0
	l.position = at
	l.layers = layer
	into.add_child(l)


func _deed(r: Props, into: Node3D, deed: String, at: Vector3) -> void:
	var gold := Props.of(Color("d9a93c"), "r_metal")
	r.box(at, Vector3(3.8, 0.7, 3.2), _dim(_wood, 0.3))
	var up := at + Vector3(0, 0.7, 0)
	match deed:
		"first", "ten", "fifty", "hundred":
			var metal := Props.of(Color({"first": "a9713c", "ten": "b9c2cc", "fifty": "d9a93c", "hundred": "f0c452"}[deed]), "r_metal")
			var k: float = {"first": 0.8, "ten": 1.0, "fifty": 1.15, "hundred": 1.35}[deed]
			r.cyl(up, 1.1 * k, 0.8 * k, 0.4 * k, metal, 14)
			r.cyl(up + Vector3(0, 0.4, 0) * k, 0.25 * k, 0.25 * k, 1.5 * k, metal, 10)
			r.cyl(up + Vector3(0, 1.9, 0) * k, 0.4 * k, 1.35 * k, 2.1 * k, metal, 16)
			for s in [-1.0, 1.0]:
				r.lying(up + Vector3(s * 1.1, 2.4, 0) * k, Vector3(0, 0, -s * 0.9), 0.14 * k, 0.14 * k, 1.1 * k, metal, 6)
				r.lying(up + Vector3(s * 1.95, 3.1, 0) * k, Vector3(0, 0, s * 0.9), 0.14 * k, 0.14 * k, 1.1 * k, metal, 6)
		"unhurt":
			r.put("../weapons/Shield_Celtic_Golden", up, 4.6, 4.6)
		"thread":      # a blade broken short
			r.box(up + Vector3(0, 0, 0), Vector3(0.7, 2.2, 0.2), Color("aab2bc"), 0.2)
			r.at = Transform3D(Basis(Vector3(0, 0, 1), 0.35), up + Vector3(0, 2.1, 0))
			r.box(Vector3.ZERO, Vector3(2.4, 0.35, 0.5), gold)
			r.box(Vector3(0, 0.35, 0), Vector3(0.36, 1.5, 0.36), Color("4b2a1a"))
		"giant":       # a pair of horns
			r.cyl(up, 0.9, 0.7, 0.9, Color("4b3a2c"), 10)
			for s in [-1.0, 1.0]:
				r.lying(up + Vector3(s * 0.4, 0.7, 0), Vector3(0, 0, -s * 1.0), 0.55, 0.4, 1.5, Color("cdbb94"), 8)
				r.lying(up + Vector3(s * 1.6, 1.5, 0), Vector3(0, 0, -s * 0.1), 0.42, 0.02, 2.6, Color("e4d6b4"), 8)
		"many":
			for s in [-1.0, 1.0]:
				r.at = Transform3D(Basis(Vector3(0, 0, 1), s * 0.4), up + Vector3(s * 1.0, 0, 0))
				r.put("../weapons/Sword_Golden", Vector3.ZERO, 5, 5)
		"mercy":       # a white flag
			r.cyl(up, 0.12, 0.12, 5.0, Color("6b4a30"), 8)
			r.box(up + Vector3(1.4, 2.8, 0), Vector3(2.6, 1.9, 0.12), Color("e6e2d6"), 0.12)
	r.at = Transform3D.IDENTITY
	_words(into, str(BattleRoom.DEEDS[deed][0]), at + Vector3(0, 0.36, 1.65), 0.0085, Color("d9b35c"))


# ── Pieces ──────────────────────────────────────────────────────────────────

## What a set of shapes and models comes to, standing in the room.
func _stand(p: Props, into: Node3D, layer: int, dyed := Color.WHITE) -> void:
	var inst := MeshInstance3D.new()
	inst.mesh = p.mesh()
	for i in inst.mesh.get_surface_count():
		inst.set_surface_override_material(i, _glow if inst.mesh.surface_get_name(i) == "glow" else _solid)
	inst.layers = layer
	into.add_child(inst)
	for m in p.placed:
		for xf in p.placed[m]:
			var it := MeshInstance3D.new()
			it.mesh = m
			it.transform = xf
			if dyed != Color.WHITE:
				var skin := (m as Mesh).surface_get_material(0).duplicate() as BaseMaterial3D
				skin.albedo_color = dyed
				it.material_override = skin
			it.layers = layer
			into.add_child(it)
	if _burning == null:
		_burning = ShaderMaterial.new()
		_burning.shader = FLAME
		_card = QuadMesh.new()
	for f in p.flames:
		var fl := MeshInstance3D.new()
		fl.mesh = _card
		fl.material_override = _burning
		fl.position = f[0]
		fl.scale = Vector3(f[1], f[2], 1)
		fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fl.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		fl.set_instance_shader_parameter("ink", f[3])
		fl.set_instance_shader_parameter("wild", f[4])
		fl.layers = layer
		into.add_child(fl)
	if into == _into:
		lights += p.lights


static func _dim(c: Color, by: float) -> Color:
	return Color(c.darkened(by), c.a)


func _candle(p: Props, at: Vector3, tall: float) -> void:
	p.cyl(at, 1.5, 1.7, 0.25, p.look["metal"] if _steel else Color("8a6a34"), 14)
	if _steel:
		p.cyl(at + Vector3(0, 0.25, 0), 0.3, 0.3, tall, p.look["metal"], 8)
		p.cyl(at + Vector3(0, tall * 0.55, 0), 0.62, 0.62, tall * 0.45, _flame, 10, true)
	else:
		p.cyl(at + Vector3(0, 0.25, 0), 0.72, 0.6, tall * 0.7, Color("d8bd86"), 12)
		p.cyl(at + Vector3(0, 0.25 + tall * 0.7, 0), 0.64, 0.58, tall * 0.3, _flame.darkened(0.3), 12, true)      # lit through, near the top
		p.cyl(at + Vector3(0.5, 0.25, 0.3), 0.26, 0.12, tall * 0.7, Color("dcc797"), 6)      # what ran down it
		p.cyl(at + Vector3(0, tall + 0.25, 0), 0.04, 0.04, 0.35, Color("201810"), 4)
		p.flames.append([at + Vector3(0, tall + 0.3, 0), 1.35, 2.7, _flame, 0.0])
	p.lights.append([at + Vector3(0, tall + 2.0, 0), _flame, 3.4, 34.0, tall > 6.0])


## One of the twenty, lying on its side.
static func _tome(p: Props, at: Vector3, which: String, yaw: float) -> void:
	p.at = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, 1), PI / 2), at + Vector3(4.7, 0.82, 0).rotated(Vector3.UP, yaw))
	p.put(ROOMY + "book_encyclopedia_set_01/book_encyclopedia_set_01#book_encyclopedia_set_01_book" + which, Vector3.ZERO, 20, 9.5)
	p.at = Transform3D.IDENTITY


## A brass candlestick with its candles lit; in a world of steel, a lamp.
func _stick(p: Props, kind: String, at: Vector3, tall: float, shines := true) -> void:
	if _steel:
		_candle(p, at, tall * 0.6)
		if not shines:
			p.lights.pop_back()
		return
	p.put(ROOMY + "brass_candleholders/brass_candleholders#brass_candleholder_" + kind, at, 99, tall)
	for w in STICKS[kind]:
		p.flames.append([at + w * tall - Vector3(0, 0.12, 0), 1.15, 2.4, _flame, 0.0])
	if shines:
		p.lights.append([at + Vector3(0, tall + 2.2, 0), _flame, 2.4 + 0.8 * STICKS[kind].size(), 38.0, kind != "01"])


## Your own book of battles, open at the last page.
func _open_book(p: Props, at: Vector3, yaw: float) -> void:
	p.at = Transform3D(Basis(Vector3.UP, yaw), at)
	p.box(Vector3.ZERO, Vector3(11.4, 0.2, 8.0), Color("4b2a1a"))
	var d := BattleRoom.data()
	var left := "The Book of Battles\n\n%d fought and won" % int(d["wins"])
	for deed in DEED_ORDER.filter(func(k): return d["deeds"].has(k)).slice(0, 6):
		left += "\n" + str(BattleRoom.DEEDS[deed][0])
	var right := "Fallen before you\n"
	for k in BattleRoom.beaten().slice(0, 9):
		right += "\n%s   %d" % [d["kills"][k]["name"], int(d["kills"][k]["n"])]
	if d["kills"].is_empty():
		right += "\nNobody, yet."
	for page in [[-2.75, left], [2.75, right]]:
		var l := Label3D.new()
		l.text = page[1]
		l.font = _print(Ui.serif)
		l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		l.font_size = 64
		l.pixel_size = 0.0075
		l.modulate = Color("3a2413")
		l.outline_size = 0
		l.shaded = true
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		l.transform = p.at * Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(page[0], 0.79, -3.4))
		l.offset = Vector2(0, 0)
		l.layers = TABLE
		_into.add_child(l)
	for s in [-1.0, 1.0]:
		p.box(Vector3(s * 2.75, 0.2, 0), Vector3(5.3, 0.55, 7.5), Color("dcc99c"))
	p.at = Transform3D.IDENTITY


static func _die(p: Props, at: Vector3, yaw: float) -> void:
	p.at = Transform3D(Basis(Vector3.UP, yaw), at)
	p.box(Vector3.ZERO, Vector3.ONE * 1.1, Color("e8dcc0"))
	for q in [[0, 0], [-0.28, -0.28], [0.28, 0.28], [0.28, -0.28], [-0.28, 0.28]]:
		p.cyl(Vector3(q[0], 1.1, q[1]), 0.1, 0.1, 0.01, Color("2a1c14"), 8)
	for q in [[-0.26, 0.8], [0.0, 0.55], [0.26, 0.3]]:
		p.box(Vector3(q[0], q[1] - 0.08, 0.55), Vector3(0.17, 0.17, 0.01), Color("2a1c14"))
	p.at = Transform3D.IDENTITY


## What the night outside throws on the floor, through the lead of the panes.
static var _lead: ImageTexture = null
static func _leaded() -> ImageTexture:
	if _lead == null:
		var im := Image.create(256, 256, false, Image.FORMAT_RGB8)
		for y in 256:
			for x in 256:
				var u := (x - 128) / 60.0
				var v := (y - 128) / 110.0
				var on := absf(u) < 1.0 and absf(v) < 1.0 and absf(u) > 0.03
				var d := minf(absf(fposmod(u * 3.0 + v * 3.4, 1.0) - 0.5), absf(fposmod(u * 3.0 - v * 3.4, 1.0) - 0.5))
				im.set_pixel(x, y, Color.WHITE * (smoothstep(0.03, 0.09, d) if on else 0.0))
		im.generate_mipmaps()
		_lead = ImageTexture.create_from_image(im)
	return _lead


func _moon(at: Vector3, sky: Color) -> void:
	var m := SpotLight3D.new()
	m.position = at
	m.rotation = Vector3(-0.62, PI, 0)
	m.light_color = sky.lightened(0.45)
	m.light_energy = 4.0
	m.light_cull_mask = ROOM | TABLE      # the field has its own sky
	m.spot_range = 130.0
	m.spot_angle = 24.0
	m.spot_attenuation = 0.4
	m.light_projector = _leaded()
	m.light_volumetric_fog_energy = 5.0
	m.shadow_enabled = true
	moons.append(m)


## A tall window with the sky in it, its panes leaded in diamonds.
func _window(r: Props, at: Vector3) -> void:
	var sky := Color("ff3fa4") if _steel and at.x > 0.0 else Color(str(BattleRoom.look("sky")[2]))
	var w := 15.0
	var h := 46.0
	for i in 48:      # darker and darker towards the top
		r.box(at + Vector3(0, h * i / 48.0, 0.1), Vector3(w, h / 48.0, 0.2), sky.darkened(0.35).lerp(sky.darkened(0.88), i / 47.0), 0.0, true)
	for s in [-1.0, 0.0, 1.0]:
		r.box(at + Vector3(s * w * 0.5, -0.6, 0.5), Vector3(1.2 if s != 0.0 else 0.7, h + 1.2, 1.0), _wood)
	for y in [0.0, 0.5, 1.0]:
		r.box(at + Vector3(0, y * h - 0.6, 0.5), Vector3(w + 1.2, 1.1, 1.0), _wood)
	for i in range(-6, 13):
		for s in [-1.0, 1.0]:
			var x0 := -w * 0.5 + i * 2.6
			var a := Vector2(x0, 0)
			var b := Vector2(x0 + h * 0.45, h)
			var lo := clampf((-w * 0.5 - a.x) / (b.x - a.x), 0.0, 1.0)
			var hi := clampf((w * 0.5 - a.x) / (b.x - a.x), 0.0, 1.0)
			if hi - lo < 0.01:
				continue
			var from := a.lerp(b, lo)
			var to := a.lerp(b, hi)
			r.lying(at + Vector3(from.x * s, from.y, 0.45), Vector3(0, 0, -s * atan2(to.x - from.x, to.y - from.y)), 0.09, 0.09, from.distance_to(to), Color("14131a"), 4)
