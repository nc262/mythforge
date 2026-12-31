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
const TALL := 78.0
const SHELVES := [-3.0, 8.5, 20.0]      # how high they hang
const MOST := 30             # figures on the shelves: each is a painted model of its own
const DEED_ORDER := ["hundred", "fifty", "ten", "first", "giant", "many", "unhurt", "thread", "mercy"]

var lights: Array = []       # [place, colour, energy, reach]
var _walls: Array = []       # [Node3D, a place on it, the way it faces]
var _into: Node3D
var _solid: Material
var _glow: Material
var _steel := false
var _wood: Color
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
	_wood = Props.of(Color(str(BattleRoom.look("wood")[2])), "steel" if _steel and BattleRoom.own("wood") else "boards")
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
			if l.size() == 4:
				lights.append([at.transform * l[0], l[1], l[2], l[3]])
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
	p.box(mid + Vector3(0, -SLAB - 2.2, 1.0), Vector3(n.x + 30, 2.2, n.y + 22), _wood)
	p.box(mid + Vector3(0, -SLAB - 5.0, 1.0), Vector3(n.x + 24, 2.8, n.y + 16), _dim(_wood, 0.25))
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var at := mid + Vector3(x * (n.x * 0.5 + 10), GROUND, 1.0 + z * (n.y * 0.5 + 6))
			p.box(at, Vector3(3.4, -SLAB - 5.0 - GROUND, 3.4), _dim(_wood, 0.2))
			p.box(at, Vector3(4.6, 3.0, 4.6), _dim(_wood, 0.3))
	var paper := Props.of(Color("6f7c8c") if _steel else Color("a98a58"), "plaster")
	p.box(mid + Vector3(0, -SLAB, 0), Vector3(n.x + 7, 0.05, n.y + 6), paper, 0.012)
	p.box(mid + Vector3(-n.x * 0.3, -SLAB, n.y * 0.46), Vector3(n.x * 0.5, 0.03, 9), _dim(paper, 0.12), -0.16)
	for s in [-1.0, 1.0]:      # the ruled border every map has
		p.box(mid + Vector3(0, -SLAB + 0.05, s * (n.y * 0.5 + 1.6)), Vector3(n.x + 3.6, 0.01, 0.12), Color("4a3018"), 0.012)
		p.box(mid + Vector3(s * (n.x * 0.5 + 1.8), -SLAB + 0.05, 0), Vector3(0.12, 0.01, n.y + 3.2), Color("4a3018"), 0.012)
	var top := -SLAB
	var far := -5.0
	var left := -6.5
	var right := n.x + 6.5
	for c in [[left, far, 7.5], [left - 2.6, far + 2.2, 4.6], [right, far - 0.5, 8.5], [right + 2.4, far + 2.6, 5.2], [left - 1.5, n.y * 0.62, 5.6], [right + 1.5, n.y * 0.55, 6.4]]:
		_candle(p, Vector3(c[0], top, c[1]), c[2])
	if _steel:
		for d in [[n.x * 0.3, far, 0.2], [right + 1.0, n.y * 0.85, -0.4], [left - 1.0, n.y * 0.86, 0.3]]:
			p.box(Vector3(d[0], top, d[1]), Vector3(6, 0.4, 4), p.look["metal"], d[2])
			p.box(Vector3(d[0], top + 0.4, d[1]), Vector3(5.4, 0.03, 3.4), Color(p.look["glow"], 1.0).darkened(0.55), d[2], true)
	else:
		_book(p, Vector3(n.x * 0.22, top, far - 0.6), 0.1, Color("5a2420"))
		_book(p, Vector3(n.x * 0.22, top + 1.5, far - 0.6), -0.2, Color("22364e"))
		_book(p, Vector3(n.x * 0.74, top, far - 0.8), -0.12, Color("2f4327"))
		_open_book(p, Vector3(right + 3.2, top, n.y * 0.9), -0.35)
		p.cyl(Vector3(left - 3.4, top, n.y * 0.8), 1.0, 0.7, 1.5, Color("15161c"), 10)     # ink, and the quill in it
		p.lying(Vector3(left - 3.4, top + 1.0, n.y * 0.8), Vector3(-0.5, 0, 0.5), 0.05, 0.22, 7.0, Color("ddd6c6"), 4)
	p.cyl(Vector3(n.x * 0.5, top, far - 0.4), 2.1, 2.1, 0.6, Color("9a7430"), 20)      # a compass
	p.cyl(Vector3(n.x * 0.5, top + 0.6, far - 0.4), 1.8, 1.8, 0.02, Color("e4d6b0"), 20)
	p.box(Vector3(n.x * 0.5, top + 0.63, far - 0.4), Vector3(0.22, 0.05, 2.8), Color("8a1f1a"), 0.7)
	for d in [[left + 0.6, n.y + 2.0, 0.4], [left + 2.6, n.y + 4.0, 1.1], [right - 1.0, n.y + 3.6, 0.2], [n.x * 0.42, n.y + 5.6, 0.8]]:
		_die(p, Vector3(d[0], top, d[1]), d[2])
	p.at = Transform3D(Basis(), Vector3(left - 1.2, top + 0.75, n.y + 4.4))
	p.lump(Vector3.ZERO, Vector3(0.95, 0.85, 0.95), _cloth, 0.0, 3, 5)        # the twenty-sider
	p.at = Transform3D.IDENTITY
	for i in 11:
		p.cyl(Vector3(right + 1.0 + p.rng.randf_range(-1.6, 1.6), top + 0.09 * (i % 3), n.y * 0.78 + p.rng.randf_range(-1.6, 1.6)), 0.5, 0.5, 0.1, Color("c89b3c"), 12)


# ── The room ────────────────────────────────────────────────────────────────

func _floor(fam: String, mid: Vector3, side: float, deep: float) -> void:
	var r := Props.new(fam)
	r.box(mid + Vector3(0, GROUND - 1, 0), Vector3(side * 2, 1, deep * 2), _dim(_wood, 0.35))
	r.box(mid + Vector3(0, GROUND, 0), Vector3(side * 1.5, 0.3, deep * 1.55), Color(_cloth, 1.0))      # the rug, and its border
	r.box(mid + Vector3(0, GROUND + 0.3, 0), Vector3(side * 1.4, 0.05, deep * 1.42), Color("a98238"))
	r.box(mid + Vector3(0, GROUND + 0.35, 0), Vector3(side * 1.36, 0.05, deep * 1.37), Color(_cloth.darkened(0.25), 1.0))
	# A seat for everyone who will ever play here.
	var chair := "scifi/Prop_Chair" if _steel else "fantasy/Chair_1"
	for c in [[-0.24, 1.0, 180], [0.24, 1.0, 180], [-0.24, -1.0, 0], [0.24, -1.0, 0]]:
		r.put(chair, mid + Vector3(c[0] * side * 1.1, GROUND + 0.4, 1.0 + c[1] * (deep - 13.0)), 21, 37, c[2])
	r.put(chair, mid + Vector3(-side + 32.0, GROUND + 0.4, 0), 21, 37, 90)      # none by the fire: it would hide it
	_stand(r, _into, ROOM)


## Only for whoever looks up from inside.
func _ceiling(fam: String, mid: Vector3, side: float, deep: float) -> void:
	var at := Node3D.new()
	at.position = mid + Vector3(0, GROUND + TALL, 0)
	_into.add_child(at)
	var r := Props.new(fam)
	for c in [[-1.0, -1.0], [1.0, 1.0]]:
		r.tri(Vector3(c[0] * side, 0, c[1] * deep), Vector3(side, 0, -deep), Vector3(-side, 0, deep), _dim(_wood, 0.45), Vector3(0, 9, 0))
	for i in range(-3, 4):
		r.box(Vector3(i * side / 3.5, -3.4, 0), Vector3(3, 3.4, deep * 2), _dim(_wood, 0.3))
	_stand(r, at, ROOM)
	_walls.append([at, at.position, Vector3.DOWN])


## A wall, from the inside only: from behind it is not there.
func _wall(r: Props, half: float) -> void:
	var pick: Array = BattleRoom.look("walls")[2]
	var stone := Props.of(Color("4a4f5c"), "steel") if _steel and BattleRoom.own("walls") else Props.of(Color(str(pick[1])), str(pick[0]))
	r.box(Vector3(0, GROUND, -1), Vector3(half * 2, TALL, 1), stone)
	r.box(Vector3(0, GROUND, -0.5), Vector3(half * 2, 27, 1), _dim(_wood, 0.1))      # panelling to the sill
	var i := -half + 6.0
	while i < half:
		r.box(Vector3(i, GROUND + 3, 0.2), Vector3(1.2, 23, 0.6), _dim(_wood, 0.2))
		i += 13.0
	r.box(Vector3(0, GROUND, 0.2), Vector3(half * 2, 3, 0.8), _dim(_wood, 0.25))
	r.box(Vector3(0, GROUND + 27, 0.4), Vector3(half * 2, 1.2, 2.4), _wood)
	r.box(Vector3(0, GROUND + TALL - 6, 0.6), Vector3(half * 2, 5, 3), _dim(_wood, 0.15))
	for s in [-1.0, 1.0]:
		r.box(Vector3(s * half, GROUND, 0), Vector3(4, TALL, 4), _dim(_wood, 0.2))


## Behind the table as you sit: windows, and on both sides the shelves with what you beat.
func _north(r: Props, at: Node3D, half: float) -> void:
	for w in [-0.5, 0.5]:
		_window(r, Vector3(w * 17.0, -5.0, 0))
	var keys := BattleRoom.beaten().filter(func(k): return BattleRoom.figure(k) != "")
	var wide := minf(half - 26.0, 44.0)
	var per := int(wide / 7.4)
	for s in [-1.0, 1.0]:
		var x: float = s * (19.5 + wide * 0.5)
		for lamp in [0.18, 0.82]:
			_sconce(r, Vector3(s * (19.5 + wide * lamp), 32.0, 0))
		for y in SHELVES:
			r.box(Vector3(x, y - 0.8, 3.0), Vector3(wide, 0.8, 6.0), _wood)
			for b in [-0.42, 0.42]:
				r.box(Vector3(x + b * wide, y - 3.4, 1.2), Vector3(0.7, 2.6, 2.4), _dim(_wood, 0.2))
	for i in mini(keys.size(), mini(MOST, per * 6)):
		# The first ones at eye level, next to the windows, one side and then the other.
		var s := -1.0 if i % 2 == 0 else 1.0
		var row: float = SHELVES[[1, 0, 2][(i / 2) / per]]
		var x := s * (19.5 + 3.7 + ((i / 2) % per) * 7.4)
		_figure(at, r, keys[i], Vector3(x, row, 3.2), 7.6, 5.4)


## To the right: the fire, the shelf over it with your deeds, and a place of honour.
func _hearth(r: Props, at: Node3D, half: float) -> void:
	var stone := Props.of(Color("4d5260") if _steel else Color("6d665c"), "steel" if _steel else "stonewall")
	for s in [-1.0, 1.0]:
		r.box(Vector3(s * 13, GROUND, 3), Vector3(7, 29, 8), stone)
	r.box(Vector3(0, GROUND + 21, 3), Vector3(19, 8, 8), stone)
	r.box(Vector3(0, GROUND, 0.6), Vector3(19, 21, 0.6), Color("0c0a0a"))
	r.box(Vector3(0, GROUND, 6), Vector3(38, 1.4, 14), stone)
	r.box(Vector3(0, GROUND + 29, 4), Vector3(56, 1.6, 9.5), _wood)      # the mantel: at -3.4
	r.box(Vector3(0, GROUND + 30.6, 1.5), Vector3(24, TALL - 31, 5), stone)
	for i in 4:
		r.lying(Vector3(-6 + (i % 2) * 1.5, GROUND + 2.6 + (i / 2) * 1.9, 2.5 + (i % 2) * 2.4), Vector3(0, 0, -PI / 2), 1.2, 1.1, 11, Props.of(Color("3a2718"), "boards"), 8)
	for i in 9:
		var tall := 5.0 + 5.0 * r.rng.randf() * (1.0 - absf(i - 4) / 6.0)
		r.cyl(Vector3(-5.6 + i * 1.4, GROUND + 4.4, 3.0 + r.rng.randf_range(-1, 1)), 1.1, 0.0, tall, _flame.darkened(0.42).lerp(Color("ffd070"), 0.22 * (i % 3)), 7, true)
	r.lights.append([Vector3(0, GROUND + 12, 12), _flame, 7.0, 74.0])
	var won: Dictionary = BattleRoom.data()["deeds"]
	var row := DEED_ORDER.filter(func(d): return won.has(d))
	for i in row.size():
		var s := -1.0 if i % 2 == 0 else 1.0
		_deed(r, at, row[i], Vector3(s * (8.0 + (i / 2) * 4.6), GROUND + 30.6, 5.0))
	var top := BattleRoom.honoured("mantel")
	if top != "":
		_figure(at, r, top, Vector3(0, GROUND + 30.6, 5.6), 15.0, 12.0)
	for s in [-1.0, 1.0]:
		_sconce(r, Vector3(s * 19.0, 10, 0))
		_banner(r, Vector3(s * minf(half - 9.0, 36.0), GROUND + 68, 1.0))


## Across from the windows: the door you came in by, and how many fights you have won.
func _south(r: Props, at: Node3D, half: float) -> void:
	r.box(Vector3(0, GROUND, 0.6), Vector3(34, 62, 1.6), _dim(_wood, 0.25))
	for s in [-1.0, 1.0]:
		r.box(Vector3(s * 7.6, GROUND, 1.4), Vector3(14.6, 58, 1.0), _wood)
		for y in [10.0, 30.0, 50.0]:
			r.box(Vector3(s * 8.4, GROUND + y, 1.9), Vector3(12, 1.6, 0.5), Color("26262b"))
		r.cyl(Vector3(s * 1.8, GROUND + 27, 2.6), 0.7, 0.7, 1.4, Color("9a7430"), 10)
		_sconce(r, Vector3(s * 21.0, 10, 0))
		_banner(r, Vector3(s * 32.0, GROUND + 68, 1.0))
	var n := int(BattleRoom.data()["wins"])
	if n > 0:
		_words(at, "%d %s" % [n, "fight won" if n == 1 else "fights won"], Vector3(0, GROUND + 66, 1.6), 0.09, Color("d9b35c"))


## To the left: arms on the wall, and a long case under them.
func _arms(r: Props, _at: Node3D, half: float) -> void:
	r.put("../weapons/Shield_Heater", Vector3(0, 3, 2.4), 15, 15)
	for s in [-1.0, 1.0]:
		r.at = Transform3D(Basis(Vector3(0, 0, 1), s * 0.8) * Basis(), Vector3(s * 9.0, -1.0, 1.2))
		r.put("../weapons/Sword_Big", Vector3.ZERO, 26, 26)
		r.at = Transform3D.IDENTITY
		_sconce(r, Vector3(s * 18.0, 14, 0))
		_banner(r, Vector3(s * minf(half - 9.0, 29.0), GROUND + 68, 1.0))
	if _steel:
		for x in [-18.0, 0.0, 18.0]:
			r.put("scifi/Prop_Locker", Vector3(x, GROUND, 6), 16, 30)
	else:
		r.put("fantasy/Cabinet", Vector3(-15, GROUND, 6), 26, 30)
		r.put("fantasy/Cabinet", Vector3(15, GROUND, 6), 26, 30)
		r.put("fantasy/Barrel_Holder", Vector3(minf(half - 12.0, 38.0), GROUND, 8), 18, 18, -90)
	for s in [-1.0, 1.0]:
		_candle(r, Vector3(s * 15.0, GROUND + 26.5, 6), 5.0)


## A light on the wall, and the glow it throws on what hangs there.
func _sconce(r: Props, at: Vector3, bright := 3.4) -> void:
	r.box(at + Vector3(0, -2.6, 0.2), Vector3(1.8, 4.4, 0.4), Color("26262b"))
	r.lying(at + Vector3(0, -1.4, 0.3), Vector3(PI / 2, 0, 0), 0.22, 0.22, 2.4, Color("26262b"), 6)
	r.cyl(at + Vector3(0, -1.4, 2.7), 0.5, 1.2, 0.8, Color("26262b"), 10)
	r.cyl(at + Vector3(0, -0.6, 2.7), 0.6, 0.6, 1.5, _flame.darkened(0.15), 8, true)
	r.cyl(at + Vector3(0, 0.9, 2.7), 0.5, 0.0, 1.9, _flame.lerp(Color("fff4d8"), 0.5), 8, true)
	r.lights.append([at + Vector3(0, 1.5, 9.0), _flame.lerp(Color.WHITE, 0.25), bright, 46.0])


func _banner(r: Props, top: Vector3) -> void:
	var w := 10.0
	r.lying(top + Vector3(-w * 0.6, 0, 0.6), Vector3(0, 0, -PI / 2), 0.35, 0.35, w * 1.2, Color("9a7430"), 8)
	var cloth := Color(_cloth, 1.0)
	r.box(top + Vector3(0, -26, 0.4), Vector3(w, 26, 0.3), cloth)
	for s in [-1.0, 1.0]:
		r.box(top + Vector3(s * w * 0.42, -26, 0.6), Vector3(0.6, 26, 0.2), Color("a98238"))
		r.tri(top + Vector3(s * w * 0.5, -26, 0.5), top + Vector3(0, -26, 0.5), top + Vector3(s * w * 0.25, -31, 0.5), cloth, top + Vector3(0, -28, -9))
	r.at = Transform3D(Basis(Vector3.RIGHT, PI / 2), top + Vector3(0, -13, 0.6))
	r.cyl(Vector3.ZERO, 2.6, 2.6, 0.15, Color("a98238"), 4)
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
	var foot := Color(str(BattleRoom.plinth(int(k["n"]))[2]))
	var h := tall * 0.13
	p.box(at, Vector3(wide * 0.92, h * 0.6, wide * 0.7), foot)
	p.box(at + Vector3(0, h * 0.6, 0), Vector3(wide * 0.82, h * 0.4, wide * 0.62), foot.lightened(0.12))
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


func _words(into: Node3D, text: String, at: Vector3, big: float, ink: Color, layer := ROOM) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = Ui.display
	l.font_size = 48
	l.pixel_size = big
	l.modulate = ink
	l.outline_size = 0
	l.position = at
	l.layers = layer
	into.add_child(l)


func _deed(r: Props, into: Node3D, deed: String, at: Vector3) -> void:
	var gold := Color("d9a93c")
	r.box(at, Vector3(3.8, 0.7, 3.2), _dim(_wood, 0.3))
	var up := at + Vector3(0, 0.7, 0)
	match deed:
		"first", "ten", "fifty", "hundred":
			var metal := Color({"first": "a9713c", "ten": "b9c2cc", "fifty": "d9a93c", "hundred": "f0c452"}[deed])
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
	_words(into, str(BattleRoom.DEEDS[deed][0]), at + Vector3(0, 0.36, 1.65), 0.0085, gold)


# ── Pieces ──────────────────────────────────────────────────────────────────

## What a set of shapes and models comes to, standing in the room.
func _stand(p: Props, into: Node3D, layer: int) -> void:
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
			it.layers = layer
			into.add_child(it)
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
		p.cyl(at + Vector3(0, tall + 0.45, 0), 0.14, 0.3, 0.45, _flame, 8, true)
		p.cyl(at + Vector3(0, tall + 0.9, 0), 0.3, 0.0, 1.3, _flame.lerp(Color("fff4d8"), 0.5), 8, true)
	p.lights.append([at + Vector3(0, tall + 1.6, 0.4), _flame, 3.0, 30.0])


static func _book(p: Props, at: Vector3, yaw: float, cover: Color) -> void:
	p.box(at, Vector3(8.4, 0.2, 6.0), cover, yaw)
	p.box(at + Vector3(0, 0.2, 0), Vector3(8.0, 1.0, 5.6), Color("cdb98c"), yaw)
	p.box(at + Vector3(0, 1.2, 0), Vector3(8.4, 0.2, 6.0), cover, yaw)
	var on := Transform3D(Basis(Vector3.UP, yaw), at + Vector3(0, 1.4, 0))
	for s in [-1.0, 1.0]:      # tooled in gold: a border, and corners
		p.box(on * Vector3(0, 0, s * 2.5), Vector3(7.4, 0.015, 0.09), Color("a98238"), yaw)
		p.box(on * Vector3(s * 3.7, 0, 0), Vector3(0.09, 0.015, 5.0), Color("a98238"), yaw)
		for t in [-1.0, 1.0]:
			p.box(on * Vector3(s * 3.75, -0.02, t * 2.55), Vector3(0.9, 0.05, 0.9), Color("8a6a34"), yaw)
	p.cyl(on * Vector3.ZERO, 0.9, 0.9, 0.03, Color("a98238"), 6)


static func _open_book(p: Props, at: Vector3, yaw: float) -> void:
	p.at = Transform3D(Basis(Vector3.UP, yaw), at)
	p.box(Vector3.ZERO, Vector3(11.4, 0.2, 8.0), Color("4b2a1a"))
	for s in [-1.0, 1.0]:
		p.box(Vector3(s * 2.75, 0.2, 0), Vector3(5.3, 0.55, 7.5), Color("dcc99c"))
		for i in 9:
			p.box(Vector3(s * 2.75 - 0.3 * float(i % 4 == 3), 0.75, -2.8 + i * 0.68), Vector3(4.2 - 0.6 * float(i % 4 == 3), 0.01, 0.14), Color("5a452c"))
	p.at = Transform3D.IDENTITY


static func _die(p: Props, at: Vector3, yaw: float) -> void:
	p.at = Transform3D(Basis(Vector3.UP, yaw), at)
	p.box(Vector3.ZERO, Vector3.ONE * 1.1, Color("e8dcc0"))
	for q in [[0, 0], [-0.28, -0.28], [0.28, 0.28], [0.28, -0.28], [-0.28, 0.28]]:
		p.cyl(Vector3(q[0], 1.1, q[1]), 0.1, 0.1, 0.01, Color("2a1c14"), 8)
	for q in [[-0.26, 0.8], [0.0, 0.55], [0.26, 0.3]]:
		p.box(Vector3(q[0], q[1] - 0.08, 0.55), Vector3(0.17, 0.17, 0.01), Color("2a1c14"))
	p.at = Transform3D.IDENTITY


## A tall window with the sky in it, its panes leaded in diamonds.
func _window(r: Props, at: Vector3) -> void:
	var sky := Color("ff3fa4") if _steel and at.x > 0.0 else Color(str(BattleRoom.look("sky")[2]))
	var w := 15.0
	var h := 34.0
	for i in 12:      # darker and darker towards the top
		r.box(at + Vector3(0, h * i / 12.0, 0.1), Vector3(w, h / 12.0, 0.2), sky.lerp(sky.darkened(0.75), i / 11.0), 0.0, true)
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
