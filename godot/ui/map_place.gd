extends RefCounted
## EVERY PLACE IS A SMALL PICTURE, in its own world's way of building. A chart
## has five to twelve of them, so there is room for that; one ink symbol for a
## mead-hall, a lighthouse and a coaching inn was the flattest thing on it.
##
## `paint` false draws the same picture in bare ink: that is a place you have
## heard of and not seen. Shape says it, not colour. The key draws these too, at
## a smaller size, so it still describes the map.

const PAINT := {
	"fantasy": {"wall": "efe2c2", "roof": "a8553a", "stone": "bdb39c", "leaf": "6f8450"},
	"norse": {"wall": "9c7a58", "roof": "5f6f5a", "stone": "9aa3ab", "leaf": "4d6660"},
	"pirate": {"wall": "e6d3a8", "roof": "b98a4a", "stone": "d9d2c0", "leaf": "67894f"},
	"horror": {"wall": "6b655c", "roof": "3a3436", "stone": "8a857b", "leaf": "56604f"},
	"space": {"wall": "b8c6d8", "roof": "6f86a8", "stone": "8894a4", "leaf": "7f8a9a"},
}


## `r` is half the picture's width. `at` is the place itself: the picture stands
## on it.
static func draw(ci: CanvasItem, at: Vector2, kind: String, family: String, r: float,
		ink: Color, paper: Color, paint := true, seed_v := 0) -> void:
	var pal := {}
	for k in PAINT[family]:
		pal[k] = Color(str(PAINT[family][k])) if paint else paper
	pal["ink"] = ink if paint else Color(ink, 0.62)
	pal["lit"] = Color("ffcf6e") if paint else paper
	pal["paper"] = paper
	if family == "space":
		_space(ci, at, kind, r, pal, seed_v)
		return
	if paint:      # one shadow, to the lower right like everything else's
		ci.draw_colored_polygon(_oval(at + Vector2(r * 0.18, r * 0.42), r * 1.05, r * 0.26), Color(ink, 0.22))
	var foot := at + Vector2(0, r * 0.42)
	match kind:
		"tavern":
			if family == "norse":
				_hall(ci, foot, r * 0.95, pal)
			else:
				_house(ci, foot + Vector2(r * 0.42, 0), r * 0.42, r * 0.42, pal)
				_house(ci, foot + Vector2(-r * 0.26, r * 0.04), r * 0.56, r * (0.92 if family == "horror" else 0.62), pal)
				_smoke(ci, foot + Vector2(-r * 0.56, -r * (1.62 if family == "horror" else 1.34)), r, pal, paint)
		"home":
			_house(ci, foot, r * 0.52, r * (0.62 if family == "horror" else 0.44), pal)
			_tree(ci, foot + Vector2(r * 0.80, 0), r * 0.30, family, pal)
		"shop":
			_stall(ci, foot, r, pal, paint)
		"settlement":
			for h in [[-0.62, -0.26, 0.24], [0.02, -0.34, 0.26], [0.62, -0.24, 0.24]]:
				_house(ci, foot + Vector2(h[0], h[1]) * r, r * h[2], r * 0.30, pal)
			_tower(ci, foot + Vector2(r * 0.30, -r * 0.10), r * 0.17, r * 1.10, pal, true)
			for h in [[-0.80, 0.0, 0.25], [-0.20, 0.04, 0.30], [0.74, 0.02, 0.27]]:
				_house(ci, foot + Vector2(h[0], h[1]) * r, r * h[2], r * 0.32, pal)
		"ruin":
			_ruin(ci, foot, r, pal)
		"wilds":
			for t in [[-0.62, -0.10, 0.40], [0.58, -0.12, 0.44], [0.0, -0.20, 0.52], [-0.26, 0.08, 0.40], [0.34, 0.08, 0.36]]:
				_tree(ci, foot + Vector2(t[0], t[1]) * r, r * t[2], family, pal)
		_:
			match family:
				"norse":
					for x in [[-0.66, 0.62], [0.62, 0.70], [-0.30, 1.05], [0.26, 1.36]]:
						_stone(ci, foot + Vector2(x[0] * r, 0), r * 0.17, r * x[1], pal)
				"pirate":
					_tower(ci, foot, r * 0.26, r * 1.34, pal, false)
					for y in [0.35, 0.80]:
						ci.draw_line(foot + Vector2(-r * 0.22, -r * y), foot + Vector2(r * 0.22, -r * (y + 0.12)), Color(pal["roof"], 1.0), r * 0.13)
					ci.draw_circle(foot + Vector2(0, -r * 1.46), r * 0.17, pal["lit"])
					ci.draw_arc(foot + Vector2(0, -r * 1.46), r * 0.17, 0, TAU, 12, pal["ink"], _w(r), true)
				"horror":
					_house(ci, foot + Vector2(r * 0.30, 0), r * 0.50, r * 0.56, pal)
					_tower(ci, foot + Vector2(-r * 0.34, 0), r * 0.22, r * 1.05, pal, true)
				_:
					_tower(ci, foot + Vector2(-r * 0.46, 0), r * 0.20, r * 0.80, pal, true)
					_tower(ci, foot + Vector2(r * 0.46, 0), r * 0.20, r * 0.72, pal, true)
					_tower(ci, foot, r * 0.32, r * 1.10, pal, false)
					ci.draw_line(foot + Vector2(0, -r * 1.2), foot + Vector2(0, -r * 1.72), pal["ink"], _w(r), true)
					_poly(ci, [foot + Vector2(0, -r * 1.72), foot + Vector2(r * 0.42, -r * 1.58), foot + Vector2(0, -r * 1.44)], pal["roof"], pal, r)


static func _w(r: float) -> float:
	return maxf(1.0, r * 0.065)


static func _poly(ci: CanvasItem, pts: Array, fill: Color, pal: Dictionary, r: float) -> void:
	var p := PackedVector2Array(pts)
	ci.draw_colored_polygon(p, fill)
	p.append(p[0])
	ci.draw_polyline(p, pal["ink"], _w(r), true)


static func _oval(c: Vector2, a: float, b: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 18:
		out.append(c + Vector2(cos(TAU * i / 18.0) * a, sin(TAU * i / 18.0) * b))
	return out


## A house: lit front gable to the left, shaded long side to the right.
static func _house(ci: CanvasItem, foot: Vector2, w: float, h: float, pal: Dictionary) -> void:
	var g := w * 0.70        # half the split between gable end and long wall
	var a := foot + Vector2(-w, 0)
	var b := foot + Vector2(-w + g, 0)
	var c := foot + Vector2(w, -w * 0.10)
	var up := Vector2(0, -h)
	var peak := (a + b) * 0.5 + up * 1.0 + Vector2(0, -w * 0.62)
	var back := peak + (c - b)
	_poly(ci, [b, c, c + up, b + up], pal["wall"].darkened(0.24), pal, w * 1.6)
	_poly(ci, [a, b, b + up, peak, a + up], pal["wall"], pal, w * 1.6)
	_poly(ci, [peak, back, c + up + Vector2(w * 0.06, w * 0.05), b + up + Vector2(w * 0.05, w * 0.06)], pal["roof"], pal, w * 1.6)
	ci.draw_line(peak, a + up + Vector2(-w * 0.10, w * 0.08), pal["ink"], _w(w * 2.6), true)
	var m := (a + b) * 0.5
	ci.draw_colored_polygon(PackedVector2Array([m + Vector2(-w * 0.12, 0), m + Vector2(w * 0.12, 0),
		m + Vector2(w * 0.12, -h * 0.48), m + Vector2(-w * 0.12, -h * 0.48)]), pal["ink"])
	var win := b.lerp(c, 0.55) + up * 0.52
	ci.draw_colored_polygon(PackedVector2Array([win + Vector2(-w * 0.13, w * 0.13), win + Vector2(w * 0.13, w * 0.10),
		win + Vector2(w * 0.13, -w * 0.13), win + Vector2(-w * 0.13, -w * 0.10)]), pal["lit"])


## A longhouse: one great bowed roof to the ground, crossed beams at the gable.
static func _hall(ci: CanvasItem, foot: Vector2, w: float, pal: Dictionary) -> void:
	var g := foot + Vector2(-w * 0.62, 0)
	var peak := g + Vector2(0, -w * 0.86)
	var end := foot + Vector2(w * 0.86, -w * 0.72)
	_poly(ci, [peak, peak.lerp(end, 0.5) + Vector2(0, -w * 0.08), end, foot + Vector2(w, -w * 0.08), g + Vector2(w * 0.38, 0)],
		pal["roof"], pal, w)
	_poly(ci, [g + Vector2(-w * 0.38, 0), g + Vector2(w * 0.38, 0), peak], pal["wall"], pal, w)
	ci.draw_line(peak + Vector2(w * 0.05, w * 0.11), peak + Vector2(-w * 0.14, -w * 0.24), pal["ink"], _w(w * 1.5), true)
	ci.draw_line(peak + Vector2(-w * 0.05, w * 0.11), peak + Vector2(w * 0.14, -w * 0.24), pal["ink"], _w(w * 1.5), true)
	ci.draw_colored_polygon(PackedVector2Array([g + Vector2(-w * 0.10, 0), g + Vector2(w * 0.10, 0),
		g + Vector2(w * 0.08, -w * 0.34), g + Vector2(-w * 0.08, -w * 0.34)]), pal["lit"])


static func _smoke(ci: CanvasItem, at: Vector2, r: float, pal: Dictionary, paint: bool) -> void:
	for i in 3:
		var c := at + Vector2(r * 0.14 * i * i * 0.6, -r * 0.20 * i)
		ci.draw_circle(c, r * (0.09 + 0.045 * i), Color(pal["paper"], 0.85 if paint else 1.0))
		ci.draw_arc(c, r * (0.09 + 0.045 * i), PI * 0.8, PI * 2.1, 10, Color(pal["ink"], 0.5), 1.0, true)


static func _tower(ci: CanvasItem, foot: Vector2, w: float, h: float, pal: Dictionary, spire: bool) -> void:
	var up := Vector2(0, -h)
	_poly(ci, [foot + Vector2(-w, 0), foot + Vector2(w, 0), foot + Vector2(w * 0.86, 0) + up, foot + Vector2(-w * 0.86, 0) + up], pal["stone"], pal, w * 3.4)
	ci.draw_colored_polygon(PackedVector2Array([foot + Vector2(w * 0.24, 0), foot + Vector2(w, 0),
		foot + Vector2(w * 0.86, 0) + up, foot + Vector2(w * 0.24, 0) + up]), Color(pal["ink"], 0.24))
	ci.draw_line(foot + up * 0.52, foot + up * 0.68, pal["ink"], maxf(1.2, w * 0.28), true)
	if spire:
		_poly(ci, [foot + Vector2(-w * 1.22, 0) + up, foot + Vector2(w * 1.22, 0) + up, foot + up + Vector2(0, -w * 2.5)], pal["roof"], pal, w * 3.4)
	else:
		_poly(ci, [foot + Vector2(-w * 1.16, 0) + up, foot + Vector2(w * 1.16, 0) + up,
			foot + Vector2(w * 1.16, -w * 0.62) + up, foot + Vector2(-w * 1.16, -w * 0.62) + up], pal["stone"].lightened(0.12), pal, w * 3.4)


static func _stone(ci: CanvasItem, foot: Vector2, w: float, h: float, pal: Dictionary) -> void:
	_poly(ci, [foot + Vector2(-w, 0), foot + Vector2(w, 0), foot + Vector2(w * 0.72, -h * 0.82),
		foot + Vector2(w * 0.10, -h), foot + Vector2(-w * 0.76, -h * 0.86)], pal["stone"], pal, w * 3.6)
	ci.draw_line(foot + Vector2(-w * 0.1, -h * 0.30), foot + Vector2(-w * 0.1, -h * 0.68), pal["ink"], maxf(1.0, w * 0.2), true)
	ci.draw_line(foot + Vector2(-w * 0.1, -h * 0.66), foot + Vector2(w * 0.32, -h * 0.52), pal["ink"], maxf(1.0, w * 0.2), true)


static func _stall(ci: CanvasItem, foot: Vector2, r: float, pal: Dictionary, paint: bool) -> void:
	for x in [-0.70, 0.70]:
		ci.draw_line(foot + Vector2(x * r, 0), foot + Vector2(x * r, -r * 0.78), pal["ink"], _w(r) * 1.4, true)
	_poly(ci, [foot + Vector2(-r * 0.78, 0), foot + Vector2(r * 0.78, 0), foot + Vector2(r * 0.78, -r * 0.34), foot + Vector2(-r * 0.78, -r * 0.34)], pal["wall"], pal, r)
	for i in 6:        # a striped awning is what a market looks like from anywhere
		var a := lerpf(-0.92, 0.92, i / 6.0)
		var b := lerpf(-0.92, 0.92, (i + 1) / 6.0)
		ci.draw_colored_polygon(PackedVector2Array([foot + Vector2(a * r, -r * 0.66), foot + Vector2(b * r, -r * 0.66),
			foot + Vector2(b * r * 0.72, -r * 1.12), foot + Vector2(a * r * 0.72, -r * 1.12)]),
			(pal["roof"] if i % 2 == 0 else pal["wall"]) if paint else pal["paper"])
	ci.draw_polyline(PackedVector2Array([foot + Vector2(-0.92, -0.66) * r, foot + Vector2(0.92, -0.66) * r,
		foot + Vector2(0.66, -1.12) * r, foot + Vector2(-0.66, -1.12) * r, foot + Vector2(-0.92, -0.66) * r]), pal["ink"], _w(r), true)
	for x in [-0.44, 0.0, 0.42]:
		ci.draw_circle(foot + Vector2(x, -0.40) * r, r * 0.12, pal["lit"])
		ci.draw_arc(foot + Vector2(x, -0.40) * r, r * 0.12, 0, TAU, 10, pal["ink"], 1.0, true)


static func _ruin(ci: CanvasItem, foot: Vector2, r: float, pal: Dictionary) -> void:
	_poly(ci, [foot + Vector2(-0.86, 0) * r, foot + Vector2(-0.44, 0) * r, foot + Vector2(-0.46, -0.92) * r,
		foot + Vector2(-0.58, -0.80) * r, foot + Vector2(-0.70, -1.14) * r, foot + Vector2(-0.82, -0.96) * r], pal["stone"], pal, r)
	_poly(ci, [foot + Vector2(0.42, 0) * r, foot + Vector2(0.80, 0) * r, foot + Vector2(0.76, -0.52) * r,
		foot + Vector2(0.60, -0.72) * r, foot + Vector2(0.46, -0.58) * r], pal["stone"].darkened(0.14), pal, r)
	# The arch that used to join them, snapped short.
	_poly(ci, [foot + Vector2(-0.48, -0.60) * r, foot + Vector2(-0.46, -0.90) * r, foot + Vector2(-0.14, -0.98) * r,
		foot + Vector2(-0.10, -0.80) * r], pal["stone"], pal, r)
	for b in [[-0.16, 0.12], [0.10, 0.16], [0.24, 0.10]]:
		_poly(ci, [foot + Vector2(b[0] - b[1], 0) * r, foot + Vector2(b[0] + b[1], 0) * r, foot + Vector2(b[0], -b[1] * 1.3) * r], pal["stone"].darkened(0.08), pal, r)


static func _tree(ci: CanvasItem, foot: Vector2, r: float, family: String, pal: Dictionary) -> void:
	var leaf: Color = pal["leaf"]
	match family:
		"norse":
			_poly(ci, [foot + Vector2(-r * 0.70, -r * 0.2), foot + Vector2(r * 0.70, -r * 0.2), foot + Vector2(0, -r * 2.6)], leaf, pal, r * 2.0)
			ci.draw_line(foot, foot + Vector2(0, -r * 0.2), pal["ink"], _w(r * 3.0), true)
		"horror":       # nothing on them, and they lean
			var t := foot + Vector2(r * 0.16, -r * 1.3)
			ci.draw_line(foot, t, pal["ink"], maxf(1.4, r * 0.24), true)
			for b in [[-0.8, -0.8, 0.45], [0.8, -0.9, 0.6], [-0.4, -1.0, 0.85], [0.35, -0.9, 1.0]]:
				var s := foot.lerp(t, b[2])
				ci.draw_line(s, s + Vector2(b[0], b[1]) * r * 0.9, pal["ink"], maxf(1.0, r * 0.12), true)
		"pirate":
			var top := foot + Vector2(r * 0.3, -r * 1.7)
			ci.draw_line(foot, top, pal["ink"], maxf(1.4, r * 0.2), true)
			for a in [-2.9, -2.2, -1.4, -0.6, 0.1]:
				var e := top + Vector2(cos(a), sin(a) * 0.6 + 0.25) * r * 1.0
				_poly(ci, [top, top.lerp(e, 0.5) + Vector2(0, -r * 0.22), e, top.lerp(e, 0.5) + Vector2(0, r * 0.06)], leaf, pal, r * 1.4)
		_:
			ci.draw_line(foot, foot + Vector2(0, -r * 0.7), pal["ink"], _w(r * 4.0), true)
			var c := foot + Vector2(0, -r * 1.3)
			ci.draw_circle(c, r * 0.92, pal["ink"])
			ci.draw_circle(c, r * 0.92 - _w(r * 2.0), leaf.darkened(0.10))
			ci.draw_circle(c + Vector2(-r * 0.22, -r * 0.24), r * 0.50, leaf.lightened(0.18))


## Out here a place is a body in the dark, each kind its own outline.
static func _space(ci: CanvasItem, at: Vector2, kind: String, r: float, pal: Dictionary, seed_v: int) -> void:
	var hue := float(absi(seed_v) % 997) / 997.0
	var bare: bool = pal["wall"] == pal["paper"]
	var body: Color = pal["paper"] if bare else Color.from_hsv(hue, 0.42, 0.74)
	match kind:
		"landmark", "settlement":
			var pr := r * (0.74 if kind == "landmark" else 0.66)
			if kind == "landmark":        # the ring's far side goes behind
				ci.draw_polyline(_ring(at, r * 1.32, r * 0.34, PI, TAU), pal["wall"] if not bare else pal["ink"], r * 0.13, true)
			ci.draw_circle(at, pr, body)
			if not bare:
				for i in 3:
					var y := (-0.45 + 0.42 * i) * pr
					var half := sqrt(maxf(pr * pr - y * y, 0.0)) * 0.96
					ci.draw_line(at + Vector2(-half, y), at + Vector2(half, y), Color(body.lightened(0.22), 0.55), pr * 0.16)
				for i in 5:               # night side, falling to the lower right
					ci.draw_arc(at, pr * (0.95 - 0.15 * i), -PI * 0.22, PI * 0.72, 22, Color(0, 0, 0.03, 0.46 - 0.07 * i), pr * 0.17, true)
			ci.draw_arc(at, pr, 0, TAU, 32, pal["ink"], _w(r), true)
			if kind == "landmark":
				ci.draw_polyline(_ring(at, r * 1.32, r * 0.34, 0, PI), pal["wall"] if not bare else pal["ink"], r * 0.13, true)
			else:
				for i in 7:
					var a := 0.2 + i * 0.36
					ci.draw_circle(at + Vector2(cos(a), sin(a)) * pr * (0.45 + 0.35 * fposmod(i * 0.618, 1.0)), maxf(1.0, r * 0.055), pal["lit"])
		"tavern":                         # a wheel station, lights round the rim
			ci.draw_arc(at, r * 0.72, 0, TAU, 32, pal["ink"], r * 0.30, true)
			ci.draw_arc(at, r * 0.72, 0, TAU, 32, pal["wall"], r * 0.19, true)
			for i in 3:
				var d := Vector2.from_angle(i * PI / 3.0 + 0.3) * r * 0.62
				ci.draw_line(at - d, at + d, pal["wall"], r * 0.09, true)
			ci.draw_circle(at, r * 0.22, pal["lit"])
			ci.draw_arc(at, r * 0.22, 0, TAU, 14, pal["ink"], _w(r), true)
			for i in 12:
				ci.draw_circle(at + Vector2.from_angle(i * TAU / 12.0) * r * 0.72, maxf(0.9, r * 0.04), pal["lit"])
		"shop":                           # a depot: a hull between two solar wings
			for x in [-1.0, 1.0]:
				_poly(ci, [at + Vector2(x * 0.34, -0.36) * r, at + Vector2(x * 1.04, -0.36) * r, at + Vector2(x * 1.04, 0.36) * r, at + Vector2(x * 0.34, 0.36) * r], pal["roof"], pal, r)
				ci.draw_line(at + Vector2(x * 0.69, -0.36) * r, at + Vector2(x * 0.69, 0.36) * r, pal["ink"], 1.0, true)
				ci.draw_line(at + Vector2(x * 0.34, 0) * r, at + Vector2(x * 1.04, 0) * r, pal["ink"], 1.0, true)
			_poly(ci, [at + Vector2(-0.26, -0.56) * r, at + Vector2(0.26, -0.56) * r, at + Vector2(0.26, 0.56) * r, at + Vector2(-0.26, 0.56) * r], pal["wall"], pal, r)
			ci.draw_circle(at, r * 0.13, pal["lit"])
		"home":                           # your ship, nose up
			_poly(ci, [at + Vector2(-0.74, 0.62) * r, at + Vector2(0, 0.18) * r, at + Vector2(0.74, 0.62) * r, at + Vector2(0, -0.40) * r], pal["roof"], pal, r)
			_poly(ci, [at + Vector2(0, -0.92) * r, at + Vector2(0.24, -0.20) * r, at + Vector2(0.18, 0.56) * r, at + Vector2(-0.18, 0.56) * r, at + Vector2(-0.24, -0.20) * r], pal["wall"], pal, r)
			ci.draw_circle(at + Vector2(0, -0.32) * r, r * 0.11, pal["lit"])
		"ruin":                           # a hulk, broken across the middle
			_poly(ci, [at + Vector2(-0.98, -0.10) * r, at + Vector2(-0.22, -0.34) * r, at + Vector2(-0.34, -0.06) * r, at + Vector2(-0.16, 0.12) * r, at + Vector2(-0.84, 0.30) * r], pal["stone"], pal, r)
			_poly(ci, [at + Vector2(0.10, -0.12) * r, at + Vector2(0.92, -0.42) * r, at + Vector2(0.98, -0.02) * r, at + Vector2(0.22, 0.34) * r, at + Vector2(0.04, 0.14) * r], pal["stone"].darkened(0.2), pal, r)
			for b in [[-0.08, -0.30], [0.02, 0.40], [-0.12, 0.56]]:
				ci.draw_circle(at + Vector2(b[0], b[1]) * r, r * 0.07, pal["stone"])
		_:                                # open space with rocks in it
			for b in [[-0.62, 0.10, 0.34], [0.10, -0.34, 0.26], [0.58, 0.18, 0.40], [-0.06, 0.44, 0.18], [0.70, -0.46, 0.14]]:
				var pts := []
				for i in 7:
					pts.append(at + Vector2(b[0], b[1]) * r + Vector2.from_angle(TAU * i / 7.0) * r * b[2] * (0.78 + 0.3 * fposmod(i * 0.618 + b[2] * 3.0, 1.0)))
				_poly(ci, pts, pal["stone"], pal, r)


static func _ring(c: Vector2, a: float, b: float, from: float, to: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 25:
		var t := lerpf(from, to, i / 24.0)
		out.append(c + Vector2(cos(t) * a, sin(t) * b).rotated(-0.32))
	return out
