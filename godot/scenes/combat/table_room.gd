extends RefCounted
## The player's battle room: a map spread on a big table with the field standing on it, and
## walls round it that hold what they have won (`BattleRoom`). One square of the field
## is an inch here, and everything keeps to that, so a candle towers over the miniatures.
##
## The camera walks round outside the walls as often as inside. Each wall and what stands
## against it is one node, and `see` puts away the ones it would be looking through.
##
## The shape of the room, and what stands where in it, depends on the kind of world: that is
## `room_sets.gd`. Every wall of a plan has to face the table, or `see` cannot tell when it is
## in the way.

const Props := preload("res://scenes/combat/board_props.gd")
const Sets := preload("res://scenes/combat/room_sets.gd")
const SLAB := 0.5            # how thick the field is, above the map it stands on
const ROOM := 4              # the light layers of the walls, and of the table and what lies on it:
const TABLE := 8             # the light over the field is too bright for them
const GROUND := -34.0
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
var tall := 104.0            # floor to ceiling, at the walls
var spots := {}              # "fire", "door"... -> where it hangs: Transform3D
var mid: Vector3
var _grow: Vector2            # how much bigger the field is than the one the plans are drawn for
var fam := "fantasy"
var kind: Dictionary          # what this kind of world puts here: Sets.KINDS
var moving: Array = []       # [Node3D, "spin" / "sway" / "shake", how fast or far]
var _lamp := "candle"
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


func _init(into: Node3D, family: String, n: Vector2, solid: Material, glow: Material) -> void:
	_into = into
	_solid = solid
	_glow = glow
	fam = family if Sets.KINDS.has(family) else "fantasy"
	kind = Sets.KINDS[fam]
	_lamp = kind["lamp"]
	_steel = _lamp == "tube"
	var p := Props.new(fam)
	p.rng.seed = 7
	_wood = _stuff("wood") if BattleRoom.own("wood") else Props.of(Color(str(BattleRoom.look("wood")[2])), "r_table")
	_panel = _stuff("panel") if BattleRoom.own("wood") else Props.of(_wood, "r_planks")
	_cloth = Color(str(BattleRoom.look("cloth")[2]))
	_flame = Color(str(kind["flame"] if BattleRoom.own("light") else BattleRoom.look("light")[2]))
	_table(p, n)
	_stand(p, _into, TABLE)
	_honour("left", Vector3(-6.0, -SLAB, n.y * 0.3))
	_honour("right", Vector3(n.x + 6.0, -SLAB, n.y * 0.24))
	mid = Vector3(n.x * 0.5, 0, n.y * 0.5)
	_grow = n * 0.5 - Vector2(15, 10)
	tall = kind["tall"]
	var plan := PackedVector2Array()
	for c in kind["plan"]:
		var q := on_floor(c[0], c[1])
		plan.append(Vector2(q.x, q.z))
	_floor(plan, n)
	_ceiling(plan)
	# Each wall is built facing you, with its middle at zero, then stood where it belongs.
	for i in plan.size():
		var a := plan[i]
		var b := plan[(i + 1) % plan.size()]
		var yaw := atan2(a.y - b.y, b.x - a.x)
		var half := a.distance_to(b) * 0.5
		var middle := Vector3((a.x + b.x) * 0.5, 0, (a.y + b.y) * 0.5)
		_part(middle, yaw, func(r, _at): _wall(r, half, kind["walls_have"][i]))
		for h in kind["walls_have"][i]:
			var off := Vector3(h[1], 0, 0).rotated(Vector3.UP, yaw)
			_part(middle + off, yaw, _furnish.bind(h, half - absf(h[1])))
	for t in kind["stuff"]:
		var p0 := on_floor(t[1], t[2]) + Vector3(0, t[6] if t.size() > 6 else 0.4, 0) + Vector3(0, GROUND, 0)
		stand_aside(Sets.at(t[0]), p0, deg_to_rad(t[5]), t[3], t[4], Color.WHITE, mid - p0)
	for h in kind["hangs"]:
		_hang(h)
	# What all of that throws back: without it a room this size is black between its lamps.
	for i in plan.size():
		var q := plan[i].lerp(Vector2(mid.x, mid.z), 0.42)
		lights.append([Vector3(q.x, GROUND + tall * 0.62, q.y), _flame.lerp(Color.WHITE, 0.35), 11.0 if fam in ["cyber", "horror"] else 6.5, 130.0, false])


## A place on the floor, from one on the plan: the walls keep their distance from the
## table whatever the size of the field on it.
func on_floor(x: float, z: float) -> Vector3:
	return mid + Vector3(x + clampf(x / 15.0, -1.0, 1.0) * _grow.x, 0, z + clampf(z / 10.0, -1.0, 1.0) * _grow.y)


## One thing a wall has, by its name in the plan, with so much wall on each side of it.
func _furnish(r: Props, at: Node3D, h: Array, half: float) -> void:
	if not spots.has(h[0]):
		spots[h[0]] = at.transform
	match h[0]:
		"windows": Sets.windows(self, r, at, h[2] if h.size() > 2 else kind["panes"])
		"shelves": _shelves(r, at)
		"fire": _hearth(r, at)
		"door": _south(r, at, half)
		"arms": Sets.arms(self, r, at)
		_: Sets.extra(self, r, at, h[0], half)


func _part(place: Vector3, yaw: float, fill: Callable) -> void:
	var at := Node3D.new()
	at.position = place
	at.rotation.y = yaw
	_into.add_child(at)
	var r := Props.new(fam)
	r.rng.seed = 11
	fill.call(r, at)
	_stand(r, at, ROOM)
	for l in r.lights:
		if l.size() == 5:
			lights.append([at.transform * l[0], l[1], l[2], l[3], l[4]])
	_walls.append([at, place, Vector3(0, 0, 1).rotated(Vector3.UP, yaw)])


## A lamp on a chain. From above it is not there: it would hang between you and the field.
func _hang(h: Array) -> void:
	var at := Node3D.new()
	at.position = on_floor(h[1], h[2]) + Vector3(0, GROUND + h[3], 0)
	_into.add_child(at)
	var q := Props.new(fam)
	Sets.put(q, h[0], Vector3.ZERO, h[4], h[4] * 3.0)
	Sets.rod(q, Vector3(0, h[5], 0), Vector3(0, 60 + tall, 0), 0.3, Props.of(Color("3a3632"), "r_metal"), false, 6)
	_orb(q, Vector3(0, h[6] + 4.0, 0), 1.7, _flame.lightened(0.3))
	_stand(q, at, ROOM)
	_walls.append([at, at.position, Vector3.DOWN])
	lights.append([at.position + Vector3(0, h[6], 0), _flame, 26.0, 190.0, true])


## Read the figures for the shelves in the background, so the first fight does not wait for them.
static func warm() -> void:
	for k in BattleRoom.beaten().slice(0, MOST):
		var path := BattleRoom.figure(k)
		if path != "" and not _figures.has(path):
			ResourceLoader.load_threaded_request(path)


func _stuff(part: String) -> Color:
	if kind[part][0] == "paint":      # nothing but its colour
		return Color(str(kind[part][1]))
	return Props.of(Color(str(kind[part][1])), str(kind[part][0]))


## Everything that turns, sways or trembles, as it is at this second.
func move(t: float) -> void:
	for a in moving:
		if not is_instance_valid(a[0]):
			continue
		match a[1]:
			"spin": a[0].rotation.z = fmod(t * a[2], TAU)
			"sway": a[0].rotation.z = sin(t * 0.7) * a[2]
			"shake": a[0].rotation.z = -a[2] + 0.12 * sin(t * 1.7 + a[2] * 9.0) + 0.03 * sin(t * 23.0)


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
	var paper := Props.of(Color("6f7c8c") if _steel else (Color("7f9a78") if fam == "everyday" else Color("b89a68")), "r_plaster")
	p.box(mid + Vector3(0, -SLAB, 0), Vector3(n.x + 7, 0.05, n.y + 6), paper, 0.012)
	p.box(mid + Vector3(-n.x * 0.3, -SLAB, n.y * 0.46), Vector3(n.x * 0.5, 0.03, 9), _dim(paper, 0.12), -0.16)
	for s in [-1.0, 1.0]:      # the ruled border every map has
		p.box(mid + Vector3(0, -SLAB + 0.05, s * (n.y * 0.5 + 1.6)), Vector3(n.x + 3.6, 0.01, 0.12), Color("4a3018"), 0.012)
		p.box(mid + Vector3(s * (n.x * 0.5 + 1.8), -SLAB + 0.05, 0), Vector3(0.12, 0.01, n.y + 3.2), Color("4a3018"), 0.012)
	var top := -SLAB
	var far := -5.0
	var left := -6.5
	var right := n.x + 6.5
	for c in [["desk", left, far, 17.0], ["desk", right, far, 17.0]] if _lamp == "globe" else [["02", left, far, 12.5], ["01", left - 3.4, far + 3.4, 8.0], ["02", right, far - 0.5, 13.5], ["01", right + 3.4, far + 3.4, 9.0], ["01", left - 2.0, n.y * 0.62, 9.0], ["01", right + 2.0, n.y * 0.55, 10.0]]:
		_stick(p, c[0], Vector3(c[1], top, c[2]), c[3])
	if _steel:
		for d in [[n.x * 0.24, far, 0.2], [right + 1.0, n.y * 0.85, -0.4], [left - 1.0, n.y * 0.86, 0.3]]:
			p.planed(Vector3(d[0], top, d[1]), Vector3(6, 0.4, 4), Props.of(Color("4a5262"), "r_metal"), 0.15)
			p.box(Vector3(d[0], top + 0.4, d[1]), Vector3(5.4, 0.03, 3.4), _flame.darkened(0.55), 0.0, true)
	else:
		if fam != "everyday":
			for b in [[0.2, 0.0, "01", 0.1], [0.21, 1.65, "09", -0.22], [0.2, 3.1, "12", 0.35], [0.76, 0.0, "02", -0.12]]:
				_tome(p, Vector3(n.x * b[0], top + b[1], far - 0.8), b[2], b[3])
			p.cyl(Vector3(left - 3.4, top, n.y * 0.8), 1.0, 0.7, 1.5, Color("15161c"), 10)     # ink, and the quill in it
			p.lying(Vector3(left - 3.4, top + 1.0, n.y * 0.8), Vector3(-0.5, 0, 0.5), 0.05, 0.22, 7.0, Color("ddd6c6"), 4)
		_open_book(p, Vector3(right + 3.2, top, n.y * 0.86), -0.35)
	for c in Sets.CLUTTER[fam]:
		Sets.put(p, c[0], Vector3(n.x * c[1] + c[2], top + c[8], n.y * c[3] + c[4]), c[5], c[6], c[7])
	for d in [[left + 0.6, n.y + 2.0, 0.4], [left + 2.6, n.y + 4.0, 1.1], [right - 1.0, n.y + 3.6, 0.2], [n.x * 0.42, n.y + 5.6, 0.8]]:
		_die(p, Vector3(d[0], top, d[1]), d[2])
	p.at = Transform3D(Basis(), Vector3(left - 1.2, top + 0.75, n.y + 4.4))
	p.lump(Vector3.ZERO, Vector3(0.95, 0.85, 0.95), _cloth, 0.0, 3, 5)        # the twenty-sider
	p.at = Transform3D.IDENTITY
	for i in 11:
		p.cyl(Vector3(right + 1.0 + p.rng.randf_range(-1.6, 1.6), top + 0.09 * (i % 3), n.y * 0.78 + p.rng.randf_range(-1.6, 1.6)), 0.5, 0.5, 0.1, Props.of(Color("c89b3c"), "r_metal"), 16)


# ── The room ────────────────────────────────────────────────────────────────

func _floor(plan: PackedVector2Array, n: Vector2) -> void:
	var r := Props.new(fam)
	var parts := Geometry2D.triangulate_polygon(plan)
	for i in range(0, parts.size(), 3):
		var c: Array = [0, 1, 2].map(func(k): return Vector3(plan[parts[i + k]].x, GROUND, plan[parts[i + k]].y))
		r.tri(c[0], c[1], c[2], _stuff("floor"), (c[0] + c[1] + c[2]) / 3.0 - Vector3(0, 9, 0))
	if kind["rug"]:      # and its border
		var wide := Vector3(n.x + 96.0, 0, n.y + 80.0)
		r.box(mid + Vector3(0, GROUND, 0), wide + Vector3(0, 0.3, 0), Props.of(_cloth, "r_carpet"))
		r.box(mid + Vector3(0, GROUND + 0.3, 0), wide * 0.93 + Vector3(0, 0.05, 0), Props.of(Color("a98238"), "r_carpet"))
		r.box(mid + Vector3(0, GROUND + 0.35, 0), wide * 0.9 + Vector3(0, 0.05, 0), Props.of(_cloth, "r_carpet"))
	_stand(r, _into, ROOM)
	# A seat for everyone who will ever play here.
	for c in [[-1, 1, 180], [1, 1, 180], [-1, -1, 0], [1, -1, 0]]:      # none at the ends: a tall back would hide the wall
		stand_aside(Sets.at(kind["chair"][0]), mid + Vector3(c[0] * (n.x * 0.135 + 15.6), GROUND + 0.4, c[1] * (n.y * 0.5 + 17.0)), deg_to_rad(c[2]), kind["chair"][1], kind["chair"][2])


## Something as tall as a chair, on the floor: put away like a wall, when you look at its back.
func stand_aside(path: String, p: Vector3, yaw: float, wide: float, high: float, dyed := Color.WHITE, face := Vector3.ZERO) -> void:
	var at := Node3D.new()
	at.position = p
	at.rotation.y = yaw
	_into.add_child(at)
	var q := Props.new(fam)
	q.put(path, Vector3.ZERO, wide, high)
	_stand(q, at, ROOM, dyed)
	_walls.append([at, p, Vector3(0, 0, 1).rotated(Vector3.UP, yaw) if face == Vector3.ZERO else Vector3(face.x, 0, face.z).normalized()])


## Only for whoever looks up from inside. Flat on beams, or up to a point, or to a ridge.
func _ceiling(plan: PackedVector2Array) -> void:
	var at := Node3D.new()
	at.position = Vector3(0, GROUND + tall, 0)
	_into.add_child(at)
	var r := Props.new(fam)
	var boards := Color("d9d5c8") if fam == "everyday" else _dim(_panel, 0.35)
	var beam := _dim(_wood, 0.25)
	var up: float = kind.get("peak", tall) - tall
	var box := Rect2(plan[0], Vector2.ZERO)
	for c in plan:
		box = box.expand(c)
	var out := func(c: Vector2, y := 0.0) -> Vector3: return Vector3(c.x, y, c.y)
	match kind["roof"]:
		"point":
			var top := Vector3(mid.x, up, mid.z)
			for i in plan.size():
				var a: Vector3 = out.call(plan[i])
				r.tri(a, out.call(plan[(i + 1) % plan.size()]), top, boards, a + Vector3(0, 90, 0))
				Sets.rod(r, a - Vector3(0, 3, 0), top - Vector3(0, 3, 0), 3.0, beam, false, 6)
			r.cyl(top - Vector3(0, 14, 0), 5.0, 8.0, 12.0, beam, 8)
		"ridge":
			var z := box.get_center().y
			for e in [box.position.y, box.end.y]:
				for t in [[box.position.x, box.end.x, box.end.x], [box.position.x, box.end.x, box.position.x]]:
					r.tri(Vector3(t[0], 0 if t[2] == t[1] else up, e if t[2] == t[1] else z), Vector3(t[1], 0 if t[2] == t[1] else up, e if t[2] == t[1] else z), Vector3(t[2], up if t[2] == t[1] else 0, z if t[2] == t[1] else e), boards, Vector3(mid.x, up + 60, e))
			for e in [box.position.x, box.end.x]:      # the two ends
				r.tri(Vector3(e, 0, box.position.y), Vector3(e, 0, box.end.y), Vector3(e, up, z), _panel, Vector3(e + (e - mid.x), up * 0.3, z))
			for i in 7:      # and what carries it
				var x := lerpf(box.position.x + 4, box.end.x - 4, i / 6.0)
				for e in [box.position.y, box.end.y]:
					Sets.rod(r, Vector3(x, -2, e), Vector3(x, up - 2, z), 2.8, beam, false, 6)
				r.planed(Vector3(x, -6, z), Vector3(6, 7, box.size.y), beam, 0.8)
				r.planed(Vector3(x, 0, z), Vector3(4.4, up, 4.4), beam, 0.6)
			Sets.rod(r, Vector3(box.position.x, up - 3, z), Vector3(box.end.x, up - 2.99, z), 3.4, beam, false, 6)
		_:
			var parts := Geometry2D.triangulate_polygon(plan)
			for i in range(0, parts.size(), 3):
				var a: Vector3 = out.call(plan[parts[i]])
				r.tri(a, out.call(plan[parts[i + 1]]), out.call(plan[parts[i + 2]]), boards, a + Vector3(0, 90, 0))
			if fam != "everyday":
				var apart := 26.0 if fam == "pirate" else 38.0
				var x := box.position.x + apart * 0.5
				while x < box.end.x:
					for run in Geometry2D.intersect_polyline_with_polygon([Vector2(x, box.position.y - 9), Vector2(x, box.end.y + 9)], plan):
						r.planed(Vector3(x, -6.0, (run[0].y + run[-1].y) * 0.5), Vector3(5, 6.0, absf(run[0].y - run[-1].y)), beam, 0.6)
					x += apart
			if fam == "space":      # light let into the roof
				for s in [-1.0, 1.0]:
					r.box(Vector3(mid.x + s * 57.0, -0.8, mid.z + 20.0), Vector3(5, 0.5, 130), _flame, 0.0, true)
					for z in [-30.0, 62.0]:
						lights.append([Vector3(mid.x + s * 57.0, GROUND + tall - 9.0, mid.z + z), _flame, 11.0, 170.0, false])
	_stand(r, at, ROOM)
	_walls.append([at, at.position, Vector3.DOWN])


## A wall, from the inside only: from behind it is not there.
func _wall(r: Props, half: float, has: Array) -> void:
	var pick: Array = BattleRoom.look("walls")[2]
	var stone := _stuff("walls") if BattleRoom.own("walls") else Props.of(Color(str(pick[1])), REAL[str(pick[0])])
	var sill: float = kind["sill"]
	var trim := Color("e2ddd0") if fam == "everyday" else _dim(_wood, 0.2)
	r.box(Vector3(0, GROUND, -1), Vector3(half * 2, tall, 1), stone)
	r.planed(Vector3(0, GROUND, 0.2), Vector3(half * 2, 4, 1.6), trim, 0.5)
	r.planed(Vector3(0, GROUND + tall - 9, 0.6), Vector3(half * 2, 7, 4), trim, 0.8)
	if sill > 0.0:      # panelling to the sill
		r.box(Vector3(0, GROUND, -0.5), Vector3(half * 2, sill, 1), _panel)
		r.planed(Vector3(0, GROUND + sill - 1, 0.4), Vector3(half * 2, 1.8, 3.0), _wood, 0.5)
		var i := -half + 6.0
		while i < half and not _steel:
			r.planed(Vector3(i, GROUND + 3, 0.2), Vector3(2.0, sill - 4, 1.0), _dim(_wood, 0.15), 0.35)
			i += 13.0
	match fam:
		"pirate", "norse":      # her ribs, and the knees that carry the deck: or the posts of a hall
			var x := -half + 13.0
			while x < half:
				if not has.any(func(h): return absf(x - h[1]) < {"windows": 60.0 if fam == "pirate" else 20.0, "ports": 20.0, "door": 26.0, "fire": 26.0}.get(h[0], 0.0)):
					r.planed(Vector3(x, GROUND, 0.4), Vector3(4.4, tall, 2.6), _dim(_wood, 0.2), 0.7)
					if fam == "pirate":
						r.at = Transform3D(Basis(Vector3.RIGHT, 0.8), Vector3(x, GROUND + tall - 32, 1.0))
						r.planed(Vector3.ZERO, Vector3(4.0, 34, 3.4), _dim(_wood, 0.25), 0.7)
						r.at = Transform3D.IDENTITY
				x += 26.0
		"cyber", "space":      # seams of light
			for s in [-1.0, 1.0] if half > 45.0 else []:
				Sets.tube(r, Vector3(s * (half - 4.0), GROUND + 6, 3.6), Vector3(s * (half - 4.0), GROUND + tall - 10, 3.6), 0.4, _flame if fam == "space" else Sets.accent(self))
	for s in [-1.0, 1.0]:
		r.box(Vector3(s * half, GROUND, 0), Vector3(3 if fam == "everyday" else 6, tall, 3 if fam == "everyday" else 6), stone if fam == "everyday" else _dim(_wood, 0.2))


## What you beat, on three shelves: the first ones at eye level.
func _shelves(r: Props, at: Node3D) -> void:
	var keys := BattleRoom.beaten().filter(func(k): return BattleRoom.figure(k) != "")
	var wide := 44.0
	var per := int(wide / 7.4)
	for s in [-1.0, 1.0]:
		var x: float = s * 23.0
		for lamp in [-0.36, 0.36]:
			_sconce(r, Vector3(x + wide * lamp, minf(44.0, GROUND + tall - 18.0), 0))
		r.lights.append([Vector3(x, 14.0, 30.0), _flame.lerp(Color.WHITE, 0.45), 9.0, 56.0, false])      # so that what was won can be seen
		for y in SHELVES:
			r.planed(Vector3(x, y - 1.1, 3.2), Vector3(wide, 1.1, 6.4), _wood, 0.25)
			for b in [-0.42, 0.42]:
				r.planed(Vector3(x + b * wide, y - 4.6, 1.2), Vector3(1.0, 3.5, 2.6), _dim(_wood, 0.2), 0.3)
			if _steel:      # lit from under each one
				Sets.tube(r, Vector3(x - wide * 0.46, y - 1.6, 5.6), Vector3(x + wide * 0.46, y - 1.6, 5.6), 0.28, _flame)
		r.planed(Vector3(x, GROUND + 14, 4.0), Vector3(wide, 1.2, 8.0), _wood, 0.25)
		for l in Sets.LOW[fam][0 if s < 0.0 else 1]:
			Sets.put(r, l[0], Vector3(x + l[1], GROUND + l[2], l[3]), l[4], l[5], l[6])
	for i in mini(keys.size(), mini(MOST, per * 6)):
		var s := -1.0 if i % 2 == 0 else 1.0
		var row: float = SHELVES[[1, 0, 2][(i / 2) / per]]
		var x := s * (1.0 + 3.7 + ((i / 2) % per) * 7.4)
		_figure(at, r, keys[i], Vector3(x, row, 3.2), 7.6, 5.4)


## What warms the room, the shelf over it with your deeds, and a place of honour.
func _hearth(r: Props, at: Node3D) -> void:
	Sets.fire(self, r, at)
	var ledge: Vector2 = Sets.ledge(fam)
	var won: Dictionary = BattleRoom.data()["deeds"]
	var row := DEED_ORDER.filter(func(d): return won.has(d))
	for i in row.size():
		var s := -1.0 if i % 2 == 0 else 1.0
		_deed(r, at, row[i], Vector3(s * (8.0 + (i / 2) * 4.6), ledge.x, ledge.y))
	var top := BattleRoom.honoured("mantel")
	if top != "":
		_figure(at, r, top, Vector3(0, ledge.x, ledge.y + 0.6), 15.0, 12.0)
	for s in [-1.0, 1.0]:
		_sconce(r, Vector3(s * (28.0 if fam == "everyday" else 19.0), 12, 0))
		if fam in ["fantasy", "horror"]:
			_banner(r, Vector3(s * 36.0, GROUND + 88, 1.0))


## The door you came in by, and how many fights you have won.
func _south(r: Props, at: Node3D, half: float) -> void:
	Sets.door(self, r, at, half)
	r.lights.append([Vector3(0, 16.0, 30.0), _flame.lerp(Color.WHITE, 0.3), 4.5, 56.0, false])
	for s in [-1.0, 1.0]:
		_sconce(r, Vector3(s * (30.0 if fam == "everyday" else 34.0), 12, 0))
		if fam in ["fantasy", "horror", "norse"]:
			_banner(r, Vector3(s * minf(half - 6.0, 52.0), GROUND + 88, 1.0))
	var n := int(BattleRoom.data()["wins"])
	if n > 0:
		var said := "%d %s" % [n, "fight won" if n == 1 else "fights won"]
		if _steel:
			Sets.sign_(self, r, at, said, Vector3(0, GROUND + 76, 2.6), 0.13, Sets.accent(self))
		else:
			_words(at, said, Vector3(0, GROUND + 75, 1.8), 0.09, Color("4a4036") if fam == "everyday" else Color("d9b35c"))


## A light on the wall, and the glow it throws on what hangs there.
func _sconce(r: Props, at: Vector3, bright := 7.0) -> void:
	if _lamp == "globe":
		Sets.rod(r, at + Vector3(0, 0, 0.2), at + Vector3(0, 0.01, 4.0), 0.35, Props.of(Color("a08040"), "r_metal"))
		_orb(r, at + Vector3(0, 2.6, 4.0), 2.6, _flame)
	else:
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


## A light that stands: a brass candlestick with its candles lit, or what this kind of world has instead.
func _stick(p: Props, kind_: String, at: Vector3, tall: float, shines := true) -> void:
	var glow_at := at + Vector3(0, tall + 2.2, 0)
	var many := 1
	match _lamp:
		"tube":
			_candle(p, at, tall * 0.6)
			if not shines:
				p.lights.pop_back()
			return
		"candle":
			p.put(ROOMY + "brass_candleholders/brass_candleholders#brass_candleholder_" + kind_, at, 99, tall)
			for w in STICKS[kind_]:
				p.flames.append([at + w * tall - Vector3(0, 0.12, 0), 1.15, 2.4, _flame, 0.0])
			many = STICKS[kind_].size()
		"pipe":
			Sets.put(p, "industrial_pipe_lamp", at, 99, tall, 0.0 if at.z < 6.0 else 160.0)
			glow_at = at + Vector3(0, tall * 0.95, 2.0)
		"lantern":
			Sets.put(p, "wooden_lantern_01", at, 99, tall)
			p.cyl(at + Vector3(0, tall * 0.1, 0), tall * 0.05, tall * 0.045, tall * 0.16, Color("d8bd86"), 10)
			p.flames.append([at + Vector3(0, tall * 0.25, 0), tall * 0.1, tall * 0.22, _flame, 0.0])
			glow_at = at + Vector3(0, tall + 1.0, 0)
		"oil":
			Sets.put(p, "vintage_oil_lamp", at, 99, tall)
			p.flames.append([at + Vector3(0, tall * 0.57, 0), tall * 0.07, tall * 0.16, _flame, 0.0])
		"globe":
			if kind_ == "desk":
				Sets.put(p, "desk_lamp_arm_01", at, 99, tall, 0.0)
				many = 3
			else:
				p.cyl(at, 1.6, 1.4, 0.5, Props.of(Color("a08040"), "r_metal"), 16)
				_orb(p, at + Vector3(0, 3.0, 0), 2.6, _flame)
	if shines:
		p.lights.append([glow_at, _flame, 2.4 + 0.8 * many, 38.0, kind_ != "01"])


## A round lamp, lit.
static func _orb(p: Props, c: Vector3, wide: float, col: Color) -> void:
	for i in 8:
		var a := PI * (i / 8.0 - 0.5)
		var b := PI * ((i + 1) / 8.0 - 0.5)
		p.cyl(c + Vector3(0, sin(a) * wide, 0), cos(a) * wide, cos(b) * wide, (sin(b) - sin(a)) * wide, col, 20, true)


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


## What the night outside throws on the floor, through the lead of the panes or between the bars.
static var _shapes := {}
static func _leaded(lead: bool) -> ImageTexture:
	if not _shapes.has(lead):
		var im := Image.create(256, 256, false, Image.FORMAT_RGB8)
		for y in 256:
			for x in 256:
				var u := (x - 128) / 60.0
				var v := (y - 128) / 110.0
				var on := absf(u) < 1.0 and absf(v) < 1.0 and absf(u) > 0.03
				var d := minf(absf(fposmod(u * 3.0 + v * 3.4, 1.0) - 0.5), absf(fposmod(u * 3.0 - v * 3.4, 1.0) - 0.5)) if lead else minf(absf(fposmod(u * 1.5 + 0.5, 1.0) - 0.5), absf(fposmod(v * 2.0, 1.0) - 0.5))
				im.set_pixel(x, y, Color.WHITE * (smoothstep(0.03, 0.09, d) if on else 0.0))
		im.generate_mipmaps()
		_shapes[lead] = ImageTexture.create_from_image(im)
	return _shapes[lead]


func _moon(at: Vector3, col: Color, lead: bool, yaw: float) -> void:
	var m := SpotLight3D.new()
	m.position = at
	m.rotation = Vector3(-0.36, PI + yaw, 0)
	m.light_color = col
	m.light_energy = 6.0
	m.light_cull_mask = ROOM | TABLE      # the field has its own sky
	m.spot_range = 230.0
	m.spot_angle = 24.0
	m.spot_attenuation = 0.4
	m.light_projector = _leaded(lead)
	m.light_volumetric_fog_energy = 5.0
	m.shadow_enabled = true
	moons.append(m)


## Diamonds of lead across a window.
func _lead_panes(r: Props, at: Vector3, w: float, h: float) -> void:
	for i in range(-9, 13):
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
