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
## What a district's name says about its height. Anything else is middling.
const HIGH := ["corp", "tier", "spire", "upper", "uplink", "central", "data", "crown", "heights", "tower"]
const LOW := ["under", "waste", "scrap", "outer", "shatter", "rim", "slum", "depth", "drown", "hollow"]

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
## the roads between them.
func build(size: Vector2, ground: WorldTerrain, hearts: PackedVector2Array, owner_of: Array[int],
		names: Array[String], pins: Array, ways: Array, towers: Array) -> void:
	_vx.clear(); _uv.clear(); _cl.clear(); _ix.clear(); _blocked.clear()
	var s := size.x / 1600.0
	for w in ways:
		for i in range(1, w.size()):
			var n := int(w[i - 1].distance_to(w[i]) / 6.0) + 1
			for k in n:
				_block_out(w[i - 1].lerp(w[i], float(k) / n), 9.0 * s)
	for p in pins:
		_block_out(p, 17.0 * s)
	for t in towers:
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
		at += (rng.randf_range(30.0, 46.0) + (12.0 if k % 5 == 0 else 5.0)) * s
		k += 1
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
			var cut: int = [3, 2, 1][tier]
			if tier == 1 and dens > 0.60:
				cut = 1
			elif tier == 2 and rng.randf() < 0.35:
				cut = 2
			for a in cut:
				for b in cut:
					var gap := 2.0 * s
					var bu := lu / cut - gap
					var bv := lv / cut - gap
					var bo := o + U * (lu / cut) * a + V * (lv / cut) * b
					var roll := rng.randf()
					if roll < [0.24, 0.10, 0.10][tier]:
						continue                  # a yard, a park, a hole
					var top: float = [14.0, 40.0, 104.0][tier] * s
					var ht: float = lerpf(5.0, top * (0.35 + 0.9 * near), pow(rng.randf(), 2.2 - 0.5 * near)) + 4.0 * s
					var c := bo + U * bu * 0.5 + V * bv * 0.5
					ht = _headroom(c, maxf(bu, bv), ht)
					if ht <= 0.0:
						continue
					lots.append([c.y, bo, bu, bv, ht, district, rng.randf()])
	# A LANDMARK IS SEEN FROM ANYWHERE. Known ones get a tower behind the pin, far
	# taller than its district; everything around it stays low enough to show it.
	for t in towers:
		var w := 26.0 * s
		var o2: Vector2 = t[0] + Vector2(0, -20.0 * s) - (U + V) * w
		lots.append([t[0].y - 12.0 * s, o2, w, w, minf([54.0, 92.0, 150.0][tier_of(names[t[1]]) if t[1] < names.size() else 1] * s,
			maxf(t[0].y / 1.4 - 34.0 * s, 20.0 * s)), t[1], 0.97])
	lots.sort_custom(func(x, y): return x[0] < y[0])
	for l in lots:
		_box(l[1], l[2], l[3], 0.0, l[4], l[5], l[6], s)
		# Tall ones step back near the top, which is what makes a tower a tower.
		if l[4] > 46.0 * s:
			var up: float = l[4] * 0.32
			_box(l[1] + (U * l[2] + V * l[3]) * 0.2, l[2] * 0.6, l[3] * 0.6, l[4], up, l[5], l[6], s)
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
	queue_redraw()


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
