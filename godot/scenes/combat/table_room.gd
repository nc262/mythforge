extends RefCounted
## The room the battle is played in: a map spread on a big table, the field standing on
## it, and what lies about a table where people play. Behind it a wall, shelves and a
## window. One square of the field is an inch here, and everything keeps to that, so a
## candle towers over the miniatures.
##
## Nothing tall stands on the near side, where it would hide the fight.

const Props := preload("res://scenes/combat/board_props.gd")
const SLAB := 0.5            # how thick the field is, above the map it stands on
const ROOM := 4              # the light layers of the walls, and of the table and what lies on it:
const TABLE := 8             # the light over the field is too bright for them


static func build(into: Node3D, fam: String, n: Vector2, solid: Material, glow: Material) -> Array:
	var p := Props.new(fam)
	var r := Props.new(fam)
	p.rng.seed = 7
	r.rng.seed = 11
	var steel: bool = fam in ["cyber", "space"]
	var wood: Color = p.look["trim"]
	var mid := Vector3(n.x * 0.5, 0, n.y * 0.5)
	# The table, and the map on it.
	p.box(mid + Vector3(0, -SLAB - 2.2, 1.0), Vector3(n.x + 30, 2.2, n.y + 22), wood)
	var paper := Props.of(Color("6f7c8c") if steel else Color("a98a58"), "plaster")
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
		_candle(p, Vector3(c[0], top, c[1]), c[2], steel)
	if steel:
		for d in [[n.x * 0.3, far, 0.2], [right + 1.0, n.y * 0.85, -0.4], [left - 1.0, n.y * 0.86, 0.3]]:
			p.box(Vector3(d[0], top, d[1]), Vector3(6, 0.4, 4), p.look["metal"], d[2])
			p.box(Vector3(d[0], top + 0.4, d[1]), Vector3(5.4, 0.03, 3.4), Color(p.look["glow"], 1.0).darkened(0.55), d[2], true)
	else:
		_book(p, Vector3(n.x * 0.22, top, far - 0.6), 0.1, Color("5a2420"))
		_book(p, Vector3(n.x * 0.22, top + 1.5, far - 0.6), -0.2, Color("22364e"))
		_book(p, Vector3(n.x * 0.74, top, far - 0.8), -0.12, Color("2f4327"))
		_open_book(p, Vector3(right + 3.2, top, n.y * 0.9), -0.35)
		p.cyl(Vector3(left - 3.4, top, n.y * 0.34), 1.0, 0.7, 1.5, Color("15161c"), 10)     # ink, and the quill in it
		p.lying(Vector3(left - 3.4, top + 1.0, n.y * 0.34), Vector3(-0.5, 0, 0.5), 0.05, 0.22, 7.0, Color("ddd6c6"), 4)
	p.cyl(Vector3(n.x * 0.5, top, far - 0.4), 2.1, 2.1, 0.6, Color("9a7430"), 20)      # a compass
	p.cyl(Vector3(n.x * 0.5, top + 0.6, far - 0.4), 1.8, 1.8, 0.02, Color("e4d6b0"), 20)
	p.box(Vector3(n.x * 0.5, top + 0.63, far - 0.4), Vector3(0.22, 0.05, 2.8), Color("8a1f1a"), 0.7)
	for d in [[left + 0.6, n.y + 2.0, 0.4], [left + 2.6, n.y + 4.0, 1.1], [right - 1.0, n.y + 3.6, 0.2], [n.x * 0.42, n.y + 5.6, 0.8]]:
		_die(p, Vector3(d[0], top, d[1]), d[2])
	p.at = Transform3D(Basis(), Vector3(left - 1.2, top + 0.75, n.y + 4.4))
	p.lump(Vector3.ZERO, Vector3(0.95, 0.85, 0.95), Color("7c1f2c"), 0.0, 3, 5)        # the twenty-sider
	p.at = Transform3D.IDENTITY
	for i in 11:
		p.cyl(Vector3(right + 1.0 + p.rng.randf_range(-1.6, 1.6), top + 0.09 * (i % 3), n.y * 0.28 + p.rng.randf_range(-1.6, 1.6)), 0.5, 0.5, 0.1, Color("c89b3c"), 12)
	# The room.
	var wall := Props.of(Color("4a4f5c") if steel else Color("5a5048"), "steel" if steel else "stonewall")
	var back := -30.0
	var ground := -34.0
	r.box(Vector3(mid.x, ground - 1, mid.z), Vector3(n.x + 220, 1, 220), _dim(wood, 0.4))
	r.box(Vector3(mid.x, ground, back - 2), Vector3(n.x + 220, 100, 2), wall)
	r.box(Vector3(mid.x, ground, back - 1), Vector3(n.x + 220, 27, 1.4), _dim(wood, 0.1))      # panelling to the sill
	r.box(Vector3(mid.x, ground + 27, back - 0.6), Vector3(n.x + 220, 1.2, 2.4), wood)
	for w in [-1.5, -0.5, 0.5, 1.5]:
		_window(r, Vector3(mid.x + w * (17.0 if absf(w) < 1.0 else 34.0), -5.0, back), Color("ff3fa4") if steel and w == 0.5 else Color("16294a"), wood)
	for s in [-1.0, 1.0]:
		var x: float = mid.x + s * 29.0
		r.put("scifi/Prop_Shelves_WideTall" if steel else "fantasy/Bookcase_2", Vector3(x, ground + 14, back + 4), 22, 58)
		_candle(r, Vector3(x + s * 6.0, -5.6, back + 1.4), 4.0, steel)
	for one in [p, r]:
		var inst := MeshInstance3D.new()
		inst.mesh = one.mesh()
		for i in inst.mesh.get_surface_count():
			inst.set_surface_override_material(i, glow if inst.mesh.surface_get_name(i) == "glow" else solid)
		inst.layers = TABLE if one == p else ROOM
		into.add_child(inst)
		for m in one.placed:
			for xf in one.placed[m]:
				var it := MeshInstance3D.new()
				it.mesh = m
				it.transform = xf
				it.layers = inst.layers
				into.add_child(it)
	return p.lights + r.lights


static func _dim(c: Color, by: float) -> Color:
	return Color(c.darkened(by), c.a)


static func _candle(p: Props, at: Vector3, tall: float, lamp: bool) -> void:
	p.cyl(at, 1.5, 1.7, 0.25, p.look["metal"] if lamp else Color("8a6a34"), 14)
	if lamp:
		p.cyl(at + Vector3(0, 0.25, 0), 0.3, 0.3, tall, p.look["metal"], 8)
		p.cyl(at + Vector3(0, tall * 0.55, 0), 0.62, 0.62, tall * 0.45, Color(p.look["glow"], 1.0), 10, true)
	else:
		p.cyl(at + Vector3(0, 0.25, 0), 0.72, 0.6, tall * 0.7, Color("d8bd86"), 12)
		p.cyl(at + Vector3(0, 0.25 + tall * 0.7, 0), 0.64, 0.58, tall * 0.3, Color("b9702c"), 12, true)      # lit through, near the top
		p.cyl(at + Vector3(0.5, 0.25, 0.3), 0.26, 0.12, tall * 0.7, Color("dcc797"), 6)      # what ran down it
		p.cyl(at + Vector3(0, tall + 0.25, 0), 0.04, 0.04, 0.35, Color("201810"), 4)
		p.cyl(at + Vector3(0, tall + 0.45, 0), 0.14, 0.3, 0.45, Color("ffb050"), 8, true)
		p.cyl(at + Vector3(0, tall + 0.9, 0), 0.3, 0.0, 1.3, Color("ffd890"), 8, true)
	p.lights.append([at + Vector3(0, tall + 1.6, 0.4), Color(p.look["glow"], 1.0) if lamp else Color("ffa450")])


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


## A tall window with the night in it, its panes leaded in diamonds.
static func _window(r: Props, at: Vector3, sky: Color, wood: Color) -> void:
	var w := 15.0
	var h := 34.0
	for i in 12:      # darker and darker towards the top
		r.box(at + Vector3(0, h * i / 12.0, 0.1), Vector3(w, h / 12.0, 0.2), sky.lerp(sky.darkened(0.75), i / 11.0), 0.0, true)
	for s in [-1.0, 0.0, 1.0]:
		r.box(at + Vector3(s * w * 0.5, -0.6, 0.5), Vector3(1.2 if s != 0.0 else 0.7, h + 1.2, 1.0), wood)
	for y in [0.0, 0.5, 1.0]:
		r.box(at + Vector3(0, y * h - 0.6, 0.5), Vector3(w + 1.2, 1.1, 1.0), wood)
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
