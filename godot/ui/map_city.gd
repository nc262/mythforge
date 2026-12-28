extends Node2D
## A MEGACITY IS NOT COUNTRY. The Atlas drew every world as the same coastline,
## hills and winding lanes in another ink, so Neon Spire was a rural chart in
## cyan. Where the land is built on, this plate is drawn over the ground instead:
## blocks and towers seen from above at an angle, one light colour per district.
##
## THE GROUND PLAN STAYS TRUE. Buildings rise straight up from their real
## footprint, so a pin is still exactly where the engine says the place is.
## Everything is one mesh: one draw call however many towers there are.

const U := Vector2(0.894, 0.447)      # the two street directions, as drawn
const V := Vector2(-0.894, 0.447)
const BLOCK := 0.046                  # a dock cell, in map heights
const SHADER := preload("res://ui/city_plate.gdshader")
const GROUND := preload("res://ui/city_ground.gdshader")
## District lights, in the order districts are listed.
const LAMPS: Array[Color] = [Color("3fd8ff"), Color("ff9a3c"), Color("ff3fa4"),
	Color("8dff6a"), Color("a77bff"), Color("ffe066"), Color("4dffd2"), Color("ff6b5a")]
## THREE KINDS OF CITY, and they differ in how they are BUILT: a brown megacity is
## not a steam city. `cut`, `high` and `pitched` run shanty, middling, rich.
const STYLE := {
	"cyber": {"night": true, "scale": 1.0, "cut": [3, 2, 1], "high": [14.0, 40.0, 104.0], "gaps": [0.24, 0.10, 0.10],
		"pitched": [false, false, false], "lamps": LAMPS},
	"steam": {"night": false, "scale": 1.4, "cut": [2, 2, 1], "high": [15.0, 25.0, 46.0], "gaps": [0.14, 0.12, 0.10],
		"pitched": [true, true, true], "stacks": 0.30, "glow": 0.14,
		"wall_a": "9a6a50", "wall_b": "6f5c4d", "street": "6a5b4b", "yard": "7a6a56", "water": "35494b",
		"lamps": [Color("a86f45"), Color("5b7d76"), Color("6d6675"), Color("93845a"), Color("7c4f46"), Color("5d6b52"), Color("8a7a88"), Color("a28b6b")]},
	"everyday": {"night": false, "scale": 1.5, "cut": [2, 2, 2], "high": [13.0, 18.0, 46.0], "gaps": [0.26, 0.18, 0.12],
		"pitched": [true, true, false], "stacks": 0.0, "glow": 0.05, "trees": true,
		"wall_a": "f4ecda", "wall_b": "dcc0a0", "street": "cfcabd", "yard": "a7bd7c", "water": "86b7cc",
		"lamps": [Color("8497a8"), Color("c4704e"), Color("6f9a86"), Color("b99a5a"), Color("9a6f88"), Color("7f8f5c"), Color("c08a78"), Color("6c86b0")]},
}
## What a district's name says about its height. Anything else is middling.
const HIGH := ["corp", "tier", "spire", "upper", "uplink", "central", "data", "crown", "heights", "tower",
	"downtown", "centre", "center", "works", "exchange"]
const LOW := ["under", "waste", "scrap", "outer", "shatter", "rim", "slum", "depth", "drown", "hollow",
	"warren", "neighbo", "suburb", "riverside", "tenement"]

var _mesh := ArrayMesh.new()
var _vx := PackedVector2Array()
var _uv := PackedVector2Array()
var _cl := PackedColorArray()
var _ix := PackedInt32Array()
var _blocked := {}                 # Vector2i of 8 px cells a building may not cover


func _draw() -> void:
	if _mesh.get_surface_count() > 0:
		draw_mesh(_mesh, null)


static func tier_of(rname: String) -> int:
	var n := rname.to_lower()
	if LOW.any(func(w): return n.contains(w)):
		return 0
	return 2 if HIGH.any(func(w): return n.contains(w)) else 1


## `hearts` are the places in pixels and `owner_of` the district each belongs to.
## Nothing may stand on or in front of `pins` and `ways`, the known places and
## the roads between them. `heroes` are [place, district, kind]: each known place
## has a building of its own behind its pin.
func build(size: Vector2, ground: WorldTerrain, hearts: PackedVector2Array, owner_of: Array[int],
		names: Array[String], pins: Array, ways: Array, heroes: Array) -> void:
	_vx.clear(); _uv.clear(); _cl.clear(); _ix.clear(); _blocked.clear()
	var s := size.x / 1600.0
	var st: Dictionary = STYLE[ground.family]
	var parks: Array = []
	for t in heroes:
		if t[2] == "wilds" and st.has("trees"):
			parks.append(t[0])
	for w in ways:
		for i in range(1, w.size()):
			var n := int(w[i - 1].distance_to(w[i]) / 6.0) + 1
			for k in n:
				_block_out(w[i - 1].lerp(w[i], float(k) / n), 9.0 * s)
	for p in pins:
		_block_out(p, 17.0 * s)
	for t in heroes:
		_block_out(t[0] + Vector2(0, -34.0 * s), 30.0 * s)
	var rng := RandomNumberGenerator.new()
	rng.seed = ground.seed_used + 77
	var patch := FastNoiseLite.new()
	patch.seed = ground.seed_used
	patch.frequency = 0.006 / s
	# Street lines along both axes: narrow streets, and a wide avenue every fifth.
	var lines: Array[float] = []
	var at := -size.x
	var k := 0
	while at < size.x * 1.5:
		lines.append(at)
		at += (rng.randf_range(30.0, 46.0) * float(st["scale"]) + (12.0 if k % 5 == 0 else 5.0)) * s
		k += 1
	var yards: Array = []
	var lots: Array = []               # [depth, origin, u-len, v-len, height, district, seed]
	for i in lines.size() - 1:
		for j in lines.size() - 1:
			var gu := (12.0 if i % 5 == 0 else 5.0) * s
			var gv := (12.0 if j % 5 == 0 else 5.0) * s
			var o: Vector2 = U * (lines[i] + gu) + V * (lines[j] + gv)
			var lu := lines[i + 1] - lines[i] - gu
			var lv := lines[j + 1] - lines[j] - gv
			var mid := o + U * lu * 0.5 + V * lv * 0.5
			if mid.x < -60.0 * s or mid.y < -40.0 * s or mid.x > size.x + 60.0 * s or mid.y > size.y + 200.0 * s:
				continue
			if _wet(ground, mid, size) or _wet(ground, o, size) or _wet(ground, o + U * lu + V * lv, size) \
					or _wet(ground, o + U * lu, size) or _wet(ground, o + V * lv, size):
				continue
			var best := 0
			for h in hearts.size():
				if mid.distance_squared_to(hearts[h]) < mid.distance_squared_to(hearts[best]):
					best = h
			var district: int = owner_of[best] if best < owner_of.size() else 0
			var tier: int = tier_of(names[district]) if district < names.size() else 1
			var near := 1.0 - clampf(mid.distance_to(hearts[best]) / (size.x * 0.30), 0.0, 1.0) if hearts.size() > 0 else 0.4
			var dens := patch.get_noise_2d(mid.x, mid.y) * 0.5 + 0.5
			# FABRIC BEFORE TINT: a shanty is many small roofs with gaps, a middling
			# quarter is blocks, a rich one is a few slabs. That still reads with
			# the colour taken away.
			var cut: int = st["cut"][tier]
			if tier == 1 and dens > 0.60:
				cut = 1
			elif tier == 2 and st["night"] and rng.randf() < 0.35:
				cut = 2
			var park := parks.any(func(q): return mid.distance_to(q) < 120.0 * s)
			if not st["night"]:
				yards.append([o, lu, lv, 0.62 if tier < 2 or park else 0.40, park or tier < 2])
			if park:
				for n in 9:
					var tp := o + U * lu * rng.randf() + V * lv * rng.randf()
					if not _blocked.has(Vector2i(tp / 8.0)) and not _blocked.has(Vector2i((tp - Vector2(0, 9.0 * s)) / 8.0)):
						lots.append([tp.y, tp, 0.0, 0.0, rng.randf_range(5.0, 8.5) * s, -1, rng.randf()])
				continue
			for a in cut:
				for b in cut:
					var gap := 2.0 * s
					var bu := lu / cut - gap
					var bv := lv / cut - gap
					var bo := o + U * (lu / cut) * a + V * (lv / cut) * b
					var roll := rng.randf()
					if roll < st["gaps"][tier]:
						var tp := bo + U * bu * 0.5 + V * bv * 0.5
						if st.has("trees") and _headroom(tp, 10.0 * s, 14.0 * s) > 12.0 * s:
							lots.append([tp.y, tp, 0.0, 0.0, rng.randf_range(5.0, 7.5) * s, -1, roll])
						continue                  # a yard, a park, a hole
					var top: float = st["high"][tier] * s
					var ht: float = lerpf(5.0, top * (0.35 + 0.9 * near), pow(rng.randf(), 2.2 - 0.5 * near)) + 4.0 * s
					var c := bo + U * bu * 0.5 + V * bv * 0.5
					ht = _headroom(c, maxf(bu, bv), ht)
					if ht <= 0.0:
						continue
					if st["pitched"][tier]:       # a row of houses, not a skyline
						ht = minf(ht, st["high"][tier] * s * rng.randf_range(0.62, 1.0)) if ht < 9.0 * s else minf(ht, st["high"][tier] * s)
						ht = maxf(minf(ht, _headroom(c, maxf(bu, bv), ht + minf(bu, bv) * 0.4) - minf(bu, bv) * 0.4), 0.0)
						if ht < 4.0 * s:
							continue
					lots.append([c.y, bo, bu, bv, ht, district, rng.randf(), st["pitched"][tier]])
	# A PLACE HAS A BUILDING OF ITS OWN behind its pin, brighter than its
	# neighbours; a landmark's is a tower seen from anywhere.
	for t in heroes:
		_hero(lots, t, s, st, tier_of(names[t[1]]) if t[1] < names.size() else 1, pins)
	for y in yards:
		var g0: Vector2 = y[0]
		_quad(g0, g0 + U * y[1], g0 + U * y[1] + V * y[2], g0 + V * y[2],
			Color(y[3], 0.0, 0.0, 0.5 if y[4] else 0.25), Vector2(-2, -2), Vector2(-2, -2))   # -2: flat ground
	lots.sort_custom(func(x, y): return x[0] < y[0])
	for l in lots:
		if l[5] < 0:
			_shrub(l[1], l[4], l[6])
			continue
		if l.size() > 7 and l[7]:
			_gable(l[1], l[2], l[3], l[4], l[5], l[6], s)
		else:
			_box(l[1], l[2], l[3], 0.0, l[4], l[5], l[6], s)
		# Tall ones step back near the top, which is what makes a tower a tower.
		if l[4] > 46.0 * s and st["night"]:
			var up: float = l[4] * 0.32
			_box(l[1] + (U * l[2] + V * l[3]) * 0.2, l[2] * 0.6, l[3] * 0.6, l[4], up, l[5], l[6], s)
		if l[6] < float(st.get("stacks", 0.0)):
			_stack(l, s)
	_mesh.clear_surfaces()
	if _vx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _vx
	arr[Mesh.ARRAY_TEX_UV] = _uv
	arr[Mesh.ARRAY_COLOR] = _cl
	arr[Mesh.ARRAY_INDEX] = _ix
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if material == null:
		material = ShaderMaterial.new()
		(material as ShaderMaterial).shader = SHADER
	paint(material as ShaderMaterial, st)
	queue_redraw()


## The style's colours, for the buildings and for the ground under them.
static func paint(m: ShaderMaterial, st: Dictionary) -> void:
	m.set_shader_parameter("night", 1.0 if st["night"] else 0.0)
	m.set_shader_parameter("lamp", PackedColorArray(st["lamps"]))
	if not st["night"]:
		m.set_shader_parameter("lamp_rate", float(st["glow"]))
		for k in ["wall_a", "wall_b", "street", "yard", "water"]:
			m.set_shader_parameter(k, Color(str(st[k])))


func _hero(lots: Array, t: Array, s: float, st: Dictionary, tier: int, pins: Array) -> void:
	var p: Vector2 = t[0]
	var add := func(off: Vector2, w: float, h: float, roll: float, pitched: bool) -> void:
		var mid := p + off * s
		var top: float = h * s
		for q: Vector2 in pins:           # never in front of somebody else's pin
			if q.y < p.y - 1.0 and absf(q.x - mid.x) < (w + 14.0) * s:
				top = minf(top, mid.y - q.y - (w + 16.0) * s)
		if top > 3.0 * s:
			lots.append([mid.y + w * 0.4 * s, mid - (U + V) * w * 0.5 * s, w * s, w * s, top, t[1], roll, pitched])
	var gable: bool = not st["night"]
	match t[2]:
		"landmark":
			var h: float = minf([54.0, 92.0, 150.0][tier] * (1.0 if st["night"] else 0.62), p.y / s / 1.4 - 34.0)
			add.call(Vector2(0, -30), 27.0 if st["night"] else 24.0, maxf(h, 20.0), 0.97, false)
			if not st["night"]:
				add.call(Vector2(-19, -21), 16.0, 14.0, 0.97, true)
		"settlement":                     # a market: little roofs, all lit
			for i in 9:
				add.call(Vector2(float(i % 3 - 1) * 15.0, -34.0 + float(i / 3) * 8.0), 9.0, 7.0, 0.965 + 0.003 * i, gable)
		"home":
			add.call(Vector2(0, -24), 19.0, 15.0, 0.97, gable)
		"ruin":
			for i in 4:
				add.call(Vector2([-13, 0, 13, 4][i], [-26, -32, -25, -20][i]), 10.0, [22.0, 9.0, 15.0, 5.0][i], 0.0, false)
		"wilds":
			pass
		_:
			add.call(Vector2(7, -28), 19.0, 26.0, 0.975, false if st["night"] else true)
			add.call(Vector2(-13, -22), 15.0, 13.0, 0.97, gable)


## A pitched roof, ridge along the longer side.
func _gable(o: Vector2, lu: float, lv: float, ht: float, d: int, seed_v: float, s: float) -> void:
	var up := Vector2(0, -ht)
	var b := o + up
	var r := o + U * lu + up
	var f := o + U * lu + V * lv + up
	var l := o + V * lv + up
	var win := 4.6 * s
	var g := float(d) / 8.0
	var rise := Vector2(0, -minf(lu, lv) * 0.42)
	var no := Vector2(-1, -1)
	_quad(l - up, f - up, f, l, Color(0.42, g, seed_v), Vector2.ZERO, Vector2(lu / win, ht / win))
	_quad(f - up, r - up, r, f, Color(0.16, g, seed_v), Vector2.ZERO, Vector2(lv / win, ht / win))
	if lu >= lv:
		var m0 := (b + l) * 0.5 + rise
		var m1 := (r + f) * 0.5 + rise
		_quad(b, r, m1, m0, Color(0.44, g, seed_v), no, no)
		_quad(f, r, m1, m1, Color(0.16, g, seed_v), Vector2.ZERO, Vector2(0.01, 0.01))
		_quad(l, f, m1, m0, Color(0.66, g, seed_v), no, no)
	else:
		var m0 := (b + r) * 0.5 + rise
		var m1 := (l + f) * 0.5 + rise
		_quad(b, l, m1, m0, Color(0.72, g, seed_v), no, no)
		_quad(l, f, m1, m1, Color(0.42, g, seed_v), Vector2.ZERO, Vector2(0.01, 0.01))
		_quad(f, r, m0, m1, Color(0.30, g, seed_v), no, no)


## A chimney and what comes out of it, drifting off to the right.
func _stack(l: Array, s: float) -> void:
	var big: bool = l[4] > 24.0 * s
	var w: float = (6.5 if big else 3.6) * s
	var o: Vector2 = l[1] + U * l[2] * 0.62 + V * l[3] * 0.22
	var h: float = l[4] + (30.0 if big else 11.0) * s
	for y in range(int(o.y - h - 20.0 * s), int(o.y), 8):
		if _blocked.has(Vector2i(int(o.x / 8.0), int(y / 8.0))):
			return
	_box(o, w, w, l[4] * 0.8, h - l[4] * 0.8, l[5], 0.31, s)
	if not big:
		return
	for i in 7:
		var c := o + Vector2(3.0 + 4.0 * i + 0.7 * i * i, -5.0 - 3.6 * i) * s - Vector2(0, h)
		if _blocked.has(Vector2i(c / 8.0)):
			return
		_hex(c, (3.6 + 1.3 * i) * s, Color(0.86 - 0.06 * i, 0.0, 0.0, 0.0))


func _shrub(p: Vector2, r: float, roll: float) -> void:
	_hex(p + Vector2(r * 0.5, r * 0.1), r * 0.9, Color(0.02, 0.0, 0.0, 0.5))
	_hex(p + Vector2(0, -r * 0.7), r, Color(0.14 + 0.10 * roll, 0.0, 0.0, 0.5))
	_hex(p + Vector2(-r * 0.24, -r * 0.98), r * 0.56, Color(0.36 + 0.12 * roll, 0.0, 0.0, 0.5))


func _hex(c: Vector2, r: float, col: Color) -> void:
	var p := PackedVector2Array()
	for i in 6:
		p.append(c + Vector2(cos(TAU * i / 6.0), sin(TAU * i / 6.0) * 0.86) * r)
	_quad(p[0], p[1], p[2], p[3], col, Vector2(-1, -1), Vector2(-1, -1))
	_quad(p[3], p[4], p[5], p[0], col, Vector2(-1, -1), Vector2(-1, -1))


## The same reading of the field the ground shader takes, dock cell by dock cell.
func _wet(ground: WorldTerrain, p: Vector2, size: Vector2) -> bool:
	var q := p / size.y
	var cell := (Vector2(q.x / U.x + q.y / U.y, q.y / U.y - q.x / U.x) * 0.5 / BLOCK).floor()
	var mid := (cell + Vector2(0.5, 0.5)) * BLOCK
	var at := Vector2((mid.x - mid.y) * U.x, (mid.x + mid.y) * U.y)
	return ground.height_at_pct(at / Vector2(size.x / size.y, 1.0) * 100.0) <= ground.sea


func _block_out(p: Vector2, r: float) -> void:
	var n := int(ceil(r / 8.0))
	var c := Vector2i(p / 8.0)
	for y in range(-n, n + 1):
		for x in range(-n, n + 1):
			if Vector2(x, y).length() * 8.0 <= r:
				_blocked[c + Vector2i(x, y)] = true


## How tall a building here may be before it stands in front of a road or a pin.
func _headroom(c: Vector2, wide: float, want: float) -> float:
	var half := int(wide * 0.8 / 8.0)
	var cx := int(c.x / 8.0)
	var cy := int((c.y + wide * 0.35) / 8.0)
	for up in range(0, int((want + wide * 0.7) / 8.0) + 1):
		for x in range(-half, half + 1):
			if _blocked.has(Vector2i(cx + x, cy - up)):
				return minf(want, float(up) * 8.0 - wide * 0.8)
	return want


func _box(o: Vector2, lu: float, lv: float, base: float, ht: float, d: int, seed_v: float, s: float) -> void:
	var lift := Vector2(0, -base)
	var up := Vector2(0, -ht)
	var r := o + U * lu + lift           # right corner
	var f := o + U * lu + V * lv + lift  # nearest corner
	var l := o + V * lv + lift           # left corner
	var b := o + lift
	var win := 4.6 * s                   # a window bay, and a floor
	var g := float(d) / 8.0
	var y0 := base / win
	var y1 := (base + ht) / win
	_quad(l, f, f + up, l + up, Color(0.42, g, seed_v), Vector2(0, y0), Vector2(lu / win, y1))
	_quad(f, r, r + up, f + up, Color(0.16, g, seed_v), Vector2(0, y0), Vector2(lv / win, y1))
	_quad(b + up, r + up, f + up, l + up, Color(0.62, g, seed_v), Vector2(-1, -1), Vector2(-1, -1))


func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color, t0: Vector2, t1: Vector2) -> void:
	var n := _vx.size()
	_vx.append_array([a, b, c, d])
	_uv.append_array([t0, Vector2(t1.x, t0.y), t1, Vector2(t0.x, t1.y)])
	for i in 4:
		_cl.append(col)
	_ix.append_array([n, n + 1, n + 2, n, n + 2, n + 3])


## The road grammar of a city: out along the level, one diagonal, in again. A
## country lane wanders because the land makes it; an expressway does not.
static func expressway(a: Vector2, b: Vector2) -> PackedVector2Array:
	var d := b - a
	var run: float = absf(d.y) / U.y * U.x       # how far the diagonal carries sideways
	var pts := PackedVector2Array([a])
	if run <= absf(d.x):
		var flat := (absf(d.x) - run) * 0.5 * signf(d.x)
		pts.append(a + Vector2(flat, 0))
		pts.append(b - Vector2(flat, 0))
	else:
		var tall := (absf(d.y) - absf(d.x) / U.x * U.y) * 0.5 * signf(d.y)
		pts.append(a + Vector2(0, tall))
		pts.append(b - Vector2(0, tall))
	pts.append(b)
	var out := PackedVector2Array([a])            # round the two corners
	for i in range(1, pts.size() - 1):
		var r: float = minf(26.0, minf(pts[i].distance_to(pts[i - 1]), pts[i].distance_to(pts[i + 1])) * 0.5)
		var p0 := pts[i].move_toward(pts[i - 1], r)
		var p1 := pts[i].move_toward(pts[i + 1], r)
		for t in 7:
			var q := float(t) / 6.0
			out.append(p0.lerp(pts[i], q).lerp(pts[i].lerp(p1, q), q))
	out.append(b)
	return out
