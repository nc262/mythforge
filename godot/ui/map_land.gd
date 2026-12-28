extends Node2D
## WILD COUNTRY AS A PAINTED MAP: ranges that overlap, woods that are one mass,
## all lit from the upper left. The Atlas scattered small identical outlines
## evenly over flat ground, which is what made it look flat.
##
## One mesh, back to front. Names, pins and roads are kept clear BEFORE anything
## is planted, so art never runs under a word.

const SHADER := preload("res://ui/land_relief.gdshader")
const LOOK := {
	"fantasy": {"low": "b9bb83", "mid": "cbb782", "high": "d9ccb0", "shallow": "9fbdb4", "deep": "5f8791",
		"wood": "6f8450", "rock": "d8c9a6", "shade": "77685a", "snow": 0.0, "tree": "round"},
	"norse": {"low": "a9b3a4", "mid": "c3c8c4", "high": "e8ecee", "shallow": "8fa9b5", "deep": "3f5b70",
		"wood": "4d6660", "rock": "b9c0c6", "shade": "56616f", "snow": 0.55, "tree": "pine"},
	"pirate": {"low": "c4be80", "mid": "d8c48b", "high": "cdb48a", "shallow": "8cc6ba", "deep": "3f8693",
		"wood": "67894f", "rock": "d6bf94", "shade": "7c6650", "snow": 0.0, "tree": "round"},
	"horror": {"low": "8f8f7c", "mid": "9d9786", "high": "b5aea0", "shallow": "7f8b88", "deep": "465256",
		"wood": "56604f", "rock": "aaa294", "shade": "4c463f", "snow": 0.0, "tree": "pine"},
}

var _mesh := ArrayMesh.new()
var _vx := PackedVector2Array()
var _cl := PackedColorArray()


func _draw() -> void:
	if _mesh.get_surface_count() > 0:
		draw_mesh(_mesh, null)


static func ground_material(ground: WorldTerrain) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var look: Dictionary = LOOK[ground.family]
	m.set_shader_parameter("height_tex", ground.height_field())
	m.set_shader_parameter("shore_tex", _shore(ground))
	m.set_shader_parameter("sea_level", ground.sea)
	m.set_shader_parameter("land_band", ground.land_band)
	m.set_shader_parameter("relief", float(WorldTerrain.GROUND[ground.family]["relief"]))
	m.set_shader_parameter("c_ink", ground.ink_colour())
	for k in ["low", "mid", "high", "shallow", "deep"]:
		m.set_shader_parameter("c_" + k, Color(str(look[k])))
	return m


## How far each water cell lies from land, in cells: two sweeps over the grid.
static func _shore(ground: WorldTerrain) -> ImageTexture:
	var w := WorldTerrain.W
	var h := WorldTerrain.H
	var d := PackedFloat32Array()
	d.resize(w * h)
	for i in w * h:
		d[i] = 0.0 if ground.elev[i] > ground.sea else 99.0
	for pass_i in 2:
		var s := 1 if pass_i == 0 else -1
		for yy in h:
			var y := yy if s == 1 else h - 1 - yy
			for xx in w:
				var x := xx if s == 1 else w - 1 - xx
				var v := d[y * w + x]
				for o: Vector2i in [Vector2i(-s, 0), Vector2i(0, -s), Vector2i(-s, -s), Vector2i(s, -s)]:
					var n := Vector2i(x, y) + o
					if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h:
						v = minf(v, d[n.y * w + n.x] + (1.414 if o.x != 0 and o.y != 0 else 1.0))
				d[y * w + x] = v
	return ImageTexture.create_from_image(
		Image.create_from_data(w, h, false, Image.FORMAT_RF, d.to_byte_array()))


## `keep` are boxes nothing may be planted on, `ways` the roads, `groves` places
## that must have woods round them.
func build(size: Vector2, ground: WorldTerrain, keep: Array, ways: Array, groves: Array) -> void:
	_vx.clear()
	_cl.clear()
	var s := size.x / 1600.0
	var look: Dictionary = LOOK[ground.family]
	var closed := {}
	for r: Rect2 in keep:
		for y in range(int(r.position.y / 8.0), int(r.end.y / 8.0) + 1):
			for x in range(int(r.position.x / 8.0), int(r.end.x / 8.0) + 1):
				closed[Vector2i(x, y)] = true
	for w in ways:
		for i in range(1, w.size()):
			for k in 3:
				var c := Vector2i(w[i - 1].lerp(w[i], k / 3.0) / 8.0)
				for oy in range(-1, 2):
					for ox in range(-1, 2):
						closed[c + Vector2i(ox, oy)] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = ground.seed_used + 311
	var cover := FastNoiseLite.new()
	cover.seed = ground.seed_used + 5417
	cover.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	cover.frequency = 0.0042 / s
	var stamps: Array = []           # [foot y, kind, at, size, roll]
	var peaks: Array = []
	# Peaks first and largest first: the high ground claims its room.
	var high: Array = []
	for y in range(1, WorldTerrain.H - 1):
		for x in range(1, WorldTerrain.W - 1):
			var k := ground.klass(Vector2i(x, y))
			if k == WorldTerrain.PEAK or k == WorldTerrain.HILL:
				high.append([ground.height(Vector2i(x, y)) + rng.randf() * 0.02 * ground.land_band, Vector2i(x, y), k])
	high.sort_custom(func(a, b): return a[0] > b[0])
	for c in high:
		var p: Vector2 = ground.pct_of(c[1]) / 100.0 * size \
			+ Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)) * s
		var up := clampf((c[0] - ground.sea) / ground.land_band, 0.0, 1.0)
		var peak: bool = c[2] == WorldTerrain.PEAK
		if not peak and cover.get_noise_2d(p.x, p.y + 900.0) < 0.18:
			continue
		var w: float = (lerpf(22.0, 46.0, pow(up, 1.6)) if peak else rng.randf_range(15.0, 22.0)) * s
		if _closed(closed, p, w, w * (1.3 if peak else 0.7)):
			continue
		var clear := true
		for q in peaks:
			var gap: Vector2 = (p - q[0]) * Vector2(1.0, 1.75)
			if gap.length() < (w + q[1]) * 0.62:
				clear = false
				break
		if clear:
			peaks.append([p, w])
			stamps.append([p.y, "peak" if peak else "hill", p, w, rng.randf()])
	# Woods: a dense lattice inside a patch, so the crowns merge into one mass.
	var step := 8.5 * s
	for gy in int(size.y / step):
		for gx in int(size.x / step):
			var p := Vector2(gx + (0.5 if gy % 2 == 1 else 0.0) + rng.randf_range(-0.3, 0.3),
				gy + rng.randf_range(-0.3, 0.3)) * step
			var roll := rng.randf()
			var cv := cover.get_noise_2d(p.x, p.y)
			for q: Vector2 in groves:
				cv += 0.75 * maxf(0.0, 1.0 - p.distance_to(q) / (150.0 * s))
			if cv < 0.24 and not (cv > 0.12 and roll < 0.05):
				continue
			var pct := p / size * 100.0
			var h := (ground.height_at_pct(pct) - ground.sea) / ground.land_band
			if h < 0.05 or h > 0.72 or _closed(closed, p, 7.0 * s, 10.0 * s):
				continue
			var under := false
			for q in peaks:
				if absf(p.x - q[0].x) < q[1] * 0.9 and p.y > q[0].y - q[1] * 1.2 and p.y < q[0].y + 5.0 * s:
					under = true
					break
			if not under:
				stamps.append([p.y, "tree", p, (6.4 + 2.6 * roll) * s, roll])
	stamps.sort_custom(func(a, b): return a[0] < b[0])
	var ink := ground.ink_colour()
	var wood := Color(str(look["wood"]))
	var rock := Color(str(look["rock"]))
	var shade := Color(str(look["shade"]))
	for t in stamps:
		match t[1]:
			"peak": _peak(t[2], t[3], t[4], rock, shade, ink, float(look["snow"]))
			"hill": _hill(t[2], t[3], Color(str(look["mid"])), shade, ink)
			"tree": _tree(t[2], t[3], t[4], wood, ink, look["tree"] == "pine")
	_mesh.clear_surfaces()
	if not _vx.is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = _vx
		arr[Mesh.ARRAY_COLOR] = _cl
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	queue_redraw()


func _closed(closed: Dictionary, p: Vector2, half: float, tall: float) -> bool:
	for y in range(int((p.y - tall) / 8.0), int(p.y / 8.0) + 1):
		for x in range(int((p.x - half) / 8.0), int((p.x + half) / 8.0) + 1):
			if closed.has(Vector2i(x, y)):
				return true
	return false


## A mountain: a lit face, a shaded face with a hard broken edge between them,
## darkest at the crest, and feet that melt into the ground.
func _peak(at: Vector2, w: float, roll: float, rock: Color, shade: Color, ink: Color, snow: float) -> void:
	var h := w * (1.05 + 0.45 * roll)
	var j := func(k: float) -> float: return fposmod(roll * k, 1.0) - 0.5
	var top := at + Vector2(w * 0.25 * j.call(7.3), -h)
	var left := PackedVector2Array([top, top.lerp(at + Vector2(-w, 0), 0.34) + Vector2(w * 0.10 * j.call(13.1), h * 0.05),
		top.lerp(at + Vector2(-w, 0), 0.68) + Vector2(0, h * 0.07), at + Vector2(-w, 0)])
	var right := PackedVector2Array([top, top.lerp(at + Vector2(w, 0), 0.30) + Vector2(w * 0.12 * j.call(19.7), h * 0.02),
		top.lerp(at + Vector2(w, 0), 0.66) + Vector2(0, h * 0.09), at + Vector2(w, 0)])
	var spine := PackedVector2Array([top, top + Vector2(w * 0.14, h * 0.30), top + Vector2(-w * 0.03, h * 0.55),
		at + Vector2(w * (0.20 + 0.2 * j.call(3.7)), 0)])
	var lit := rock.lightened(0.16)
	var dark := shade.darkened(0.12)
	var foot := Color(rock, 0.0)
	for i in 3:
		var lt := float(i) / 3.0
		var lb := float(i + 1) / 3.0
		_quad(left[i], spine[i], spine[i + 1], left[i + 1], lit.lerp(rock, lt), foot if i == 2 else lit.lerp(rock, lb))
		_quad(spine[i], right[i], right[i + 1], spine[i + 1], dark.lerp(shade, lt), Color(shade, 0.0) if i == 2 else dark.lerp(shade, lb))
	if snow > 0.0:
		var a := left[0].lerp(left[1], 1.0)
		var b := spine[0].lerp(spine[1], 1.0)
		var c := right[0].lerp(right[1], 1.0)
		_tri(top, b, a, Color("f6f8fa"), Color("f6f8fa"), Color("e6ecf1"))
		_tri(top, c, b, Color("a9b8c8"), Color("a9b8c8"), Color("9aabbd"))
	# Hachures down the shaded face.
	for i in 3:
		var t := 0.30 + 0.20 * i
		var a: Vector2 = top.lerp(right[3], t)
		_line(a + Vector2(-w * 0.03, h * 0.05), a + Vector2(-w * 0.13, h * (0.24 - 0.03 * i)), Color(ink, 0.45), w * 0.030)
	for i in 3:
		_line(left[i], left[i + 1], Color(ink, 0.85 - 0.2 * i), w * (0.062 - 0.010 * i))
		_line(right[i], right[i + 1], Color(ink, 0.95 - 0.2 * i), w * (0.078 - 0.010 * i))


func _hill(at: Vector2, w: float, body: Color, shade: Color, ink: Color) -> void:
	var prev := at + Vector2(-w, 0)
	for i in range(1, 13):
		var a := PI + PI * float(i) / 12.0
		var p := at + Vector2(cos(a) * w, sin(a) * w * 0.55)
		var k := float(i) / 12.0
		var c := body.lightened(0.20).lerp(shade.lerp(body, 0.35), smoothstep(0.35, 1.0, k))
		_tri(prev, p, at, c, c, Color(body, 0.0))
		_line(prev, p, Color(ink, 0.25 + 0.45 * sin(PI * k)), w * 0.055)
		prev = p


func _tree(at: Vector2, r: float, roll: float, wood: Color, ink: Color, pine: bool) -> void:
	var tone := wood.lightened(0.10 * roll) if roll > 0.5 else wood.darkened(0.12 * roll)
	_fan(at + Vector2(r * 0.45, r * 0.30), r * 1.05, 0.55, Color(ink, 0.20), Color(ink, 0.0))
	if pine:
		var top := at + Vector2(0, -r * 2.1)
		_tri(top + Vector2(0, -r * 0.2), at + Vector2(r * 0.86, r * 0.12), at + Vector2(-r * 0.86, r * 0.12), Color(ink, 0.8), Color(ink, 0.8), Color(ink, 0.8))
		_tri(top, at, at + Vector2(-r * 0.68, 0), tone.lightened(0.22), tone, tone.lightened(0.10))
		_tri(top, at + Vector2(r * 0.68, 0), at, tone.darkened(0.15), tone.darkened(0.38), tone.darkened(0.25))
		return
	var c := at + Vector2(0, -r * 0.55)
	_fan(c, r * 1.12, 0.92, Color(ink, 0.80), Color(ink, 0.80))
	_fan(c, r * 0.94, 0.92, tone, tone.darkened(0.28))
	_fan(c + Vector2(-r * 0.28, -r * 0.28), r * 0.52, 0.92, tone.lightened(0.30), tone.lightened(0.02))


func _tri(a: Vector2, b: Vector2, c: Vector2, ca: Color, cb: Color, cc: Color) -> void:
	_vx.append_array([a, b, c])
	_cl.append_array([ca, cb, cc])


func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, up: Color, down: Color) -> void:
	_tri(a, b, c, up, up, down)
	_tri(a, c, d, up, down, down)


func _fan(c: Vector2, r: float, squash: float, mid: Color, rim: Color) -> void:
	var prev := c + Vector2(r, 0)
	for i in range(1, 10):
		var a := TAU * float(i) / 9.0
		var p := c + Vector2(cos(a), sin(a) * squash) * r
		_tri(c, prev, p, mid, rim, rim)
		prev = p


## A stroke with soft edges: a mesh has no antialiasing of its own.
func _line(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	var n := (b - a).normalized().orthogonal() * maxf(w, 0.9)
	var out := Color(col, 0.0)
	_tri(a - n, b - n, b, out, out, col)
	_tri(a - n, b, a, out, col, col)
	_tri(a, b, b + n, col, col, out)
	_tri(a, b + n, a + n, col, out, out)
