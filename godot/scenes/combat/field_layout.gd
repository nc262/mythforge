extends RefCounted
## Where a fight happens: a place with its own size and shape, never the same twice.
##
## `lay(stencil, ground, rng)` returns {size, cells, edges, high}. Six kinds of
## place, each grown its own way:
##   hall      a building: a great hall, a hallway, side rooms, an uneven outline
##   dungeon   rooms of several shapes cut into stone, joined by corridors
##   cave      winding chambers, no straight wall anywhere
##   street    city blocks: streets, alleys, dead ends, courtyards, a shop to enter
##   clearing  glades and trails through a wood      ridge   ledges and gullies
##   shore     a ragged coast with a jetty and islets
##
## Two promises every one of them keeps, and `self_check` holds them to it: you can
## walk to every open square, and nothing solid is put where it would cut a way off.

const AROUND: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]
const SIDES: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var rng: RandomNumberGenerator
var crowd := 0.5
var g: Dictionary                 # the world's ground: open, rough, floor
var w := 0
var h := 0
var cells := {}                   # Vector2i -> role
var edges := {}                   # "x,y,N" / "x,y,W" -> kind
var high := {}                    # "x,y" -> how many 5 ft steps up; only squares above the floor
var room := {}                    # Vector2i -> which room it is in; a wall stands between two rooms
var keep := {}                    # squares nothing may be put on: doorways


## `crowd` runs 0 (a pair of bodies) to 1 (a horde): more of them get more ground.
static func lay(stencil: String, ground: Dictionary, random: RandomNumberGenerator, crowd := 0.5) -> Dictionary:
	var me := new()
	me.rng = random
	me.g = ground
	me.crowd = crowd
	match stencil:
		"hall": me._building()
		"dungeon": me._dungeon()
		"cave": me._cave()
		"shore": me._shore()
		"ridge": me._ridge()
		"street": me._city()
		_: me._wood()
	me._shut_in()
	var out := {}
	for p in me.cells:
		out["%d,%d" % [p.x, p.y]] = me.cells[p]
	return {"size": [me.w, me.h], "cells": out, "edges": me.edges, "high": me.high}


func _size(w0: int, w1: int, h0: int, h1: int, fill: String) -> void:
	var k := lerpf(0.85, 1.2, clampf(rng.randf() * 0.6 + crowd * 0.4, 0.0, 1.0))
	w = roundi(rng.randi_range(w0, w1) * k)
	h = roundi(rng.randi_range(h0, h1) * k)
	cells.clear()
	for x in w:
		for y in h:
			cells[Vector2i(x, y)] = fill


func _open(p: Vector2i) -> bool:
	return cells.has(p) and int(Combat.ROLES[cells[p]]["move"]) > 0


func _fill(r: Rect2i, role: String, id := 0) -> void:
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			var p := Vector2i(x, y)
			if cells.has(p):
				cells[p] = role
				if id > 0:
					room[p] = id


# ── Borders ─────────────────────────────────────────────────────────────────

func _edge(a: Vector2i, b: Vector2i, kind: String) -> void:
	var k := "%d,%d,N" % [a.x, maxi(a.y, b.y)] if a.x == b.x else "%d,%d,W" % [maxi(a.x, b.x), a.y]
	if kind == "":
		edges.erase(k)
	else:
		edges[k] = kind


func _has_wall(a: Vector2i, b: Vector2i) -> bool:
	var k := "%d,%d,N" % [a.x, maxi(a.y, b.y)] if a.x == b.x else "%d,%d,W" % [maxi(a.x, b.x), a.y]
	return edges.has(k)


## A wall wherever one room ends and another (or the outside) begins.
func _wall_rooms() -> void:
	for p in room:
		for d in SIDES:
			var q: Vector2i = p + d
			if int(room.get(q, 0)) == int(room[p]):
				continue
			var outside: bool = not room.has(q)
			_edge(p, q, "window" if outside and (p.x * 3 + p.y * 5) % 7 == 0 else "wall")


## Cut a way between two rooms (0 = outside), `wide` squares across. False when
## they do not touch.
func _door(a: int, b: int, wide := 1) -> bool:
	var spots: Array = []
	for p in room:
		if int(room[p]) != a:
			continue
		for d in SIDES:
			var q: Vector2i = p + d
			if cells.has(q) and int(room.get(q, 0)) == b and _open(q):
				spots.append([p, d])
	if spots.is_empty():
		return false
	# A wide way needs its squares side by side on the same wall.
	for i in 12:
		var s: Array = spots[rng.randi() % spots.size()]
		var along := Vector2i(absi(s[1].y), absi(s[1].x))
		if i < 11 and not range(wide).all(func(n): return spots.has([s[0] + along * n, s[1]])):
			continue
		for n in wide:
			var p: Vector2i = s[0] + along * n
			if spots.has([p, s[1]]):
				_edge(p, p + s[1], "" if wide > 1 else ("door_shut" if rng.randf() < 0.35 else "door_open"))
				for k in [p, p + s[1], p + s[1] * 2, p - s[1]]:
					keep[k] = true
		return true
	return true


# ── Things ──────────────────────────────────────────────────────────────────

## Would putting something solid here cut the place in two? Walk round the square:
## if the open ground about it is one unbroken stretch, everyone can still get by.
func _spare(p: Vector2i) -> bool:
	if keep.has(p) or not _open(p):
		return false
	var changes := 0
	var was := _side_open(p, AROUND[7])
	for d in AROUND:
		var now := _side_open(p, d)
		if now != was:
			changes += 1
		was = now
	return changes <= 2 and (changes > 0 or was)


func _side_open(p: Vector2i, d: Vector2i) -> bool:
	var q := p + d
	return _open(q) and int(room.get(q, 0)) == int(room.get(p, 0)) and ((d.x != 0 and d.y != 0) or not _has_wall(p, q))


func _walks(p: Vector2i, d: Vector2i) -> bool:
	if not _open(p + d):
		return false
	if d.x == 0 or d.y == 0:
		return not _shut(p, p + d)
	var a := p + Vector2i(d.x, 0)
	var b := p + Vector2i(0, d.y)
	return (not _shut(p, a) and not _shut(a, p + d)) or (not _shut(p, b) and not _shut(b, p + d))


func _shut(a: Vector2i, b: Vector2i) -> bool:
	var k := "%d,%d,N" % [a.x, maxi(a.y, b.y)] if a.x == b.x else "%d,%d,W" % [maxi(a.x, b.x), a.y]
	return edges.has(k) and not bool(Combat.EDGE_KINDS[edges[k]]["move"])


## Anything still cut off from the rest is not a place to stand: fill it in.
func _shut_in() -> void:
	var seen := {}
	var parts: Array = []
	for p in cells:
		if seen.has(p) or not _open(p):
			continue
		var part: Array = [p]
		seen[p] = true
		var i := 0
		while i < part.size():
			for d in AROUND:
				if not seen.has(part[i] + d) and _walks(part[i], d):
					seen[part[i] + d] = true
					part.append(part[i] + d)
			i += 1
		parts.append(part)
	parts.sort_custom(func(a, b): return a.size() > b.size())
	for part in parts.slice(1):
		for p in part:
			cells[p] = "building" if room.has(p) else "boulder"


## Put `n` of something on squares that are still `on`, inside an area.
func _scatter(role: String, n: int, area: Rect2i, on: String, id := -1) -> void:
	var solid := int(Combat.ROLES[role]["move"]) == 0
	for i in n * 12:
		if n <= 0:
			return
		var p := Vector2i(rng.randi_range(area.position.x, area.end.x - 1), rng.randi_range(area.position.y, area.end.y - 1))
		# A wreck (a cart, a car, a boat) fills two squares side by side.
		var spots := [p, p + Vector2i.RIGHT] if role == "wreck" else [p]
		if not spots.all(func(s): return str(cells.get(s, "")) == on and not keep.has(s) and (id < 0 or int(room.get(s, 0)) == id)):
			continue
		var was: Array = []
		var fits := true
		for s in spots:
			if solid and not _spare(s):
				fits = false
				break
			was.append(s)
			cells[s] = role
		if not fits:
			for s in was:
				cells[s] = on
			continue
		n -= 1


func _all() -> Rect2i:
	return Rect2i(0, 0, w, h)


# ── Growing a shape ─────────────────────────────────────────────────────────

## Organic open ground inside `rock`: scatter, then let every square become like its
## neighbours. `full` is how much starts solid.
func _grow(rock: String, open: String, full: float) -> void:
	for p in cells:
		var rim: bool = p.x < 1 or p.y < 1 or p.x > w - 2 or p.y > h - 2
		cells[p] = rock if rim or rng.randf() < full else open
	for pass_no in 5:
		var next := {}
		for p in cells:
			var solid := 0
			for d in AROUND:
				if str(cells.get(p + d, rock)) == rock:
					solid += 1
			next[p] = rock if solid > 4 or (solid == 4 and str(cells[p]) == rock) else open
		cells = next


## Join every separate pocket to the biggest one with a path `wide` across, and fill
## the pockets too small to bother with.
func _join(rock: String, open: String, wide := 2) -> void:
	var seen := {}
	var parts: Array = []
	for p in cells:
		if seen.has(p) or not _open(p):
			continue
		var part: Array = [p]
		seen[p] = true
		var i := 0
		while i < part.size():
			for d in SIDES:
				var q: Vector2i = part[i] + d
				if not seen.has(q) and _open(q):
					seen[q] = true
					part.append(q)
			i += 1
		parts.append(part)
	parts.sort_custom(func(a, b): return a.size() > b.size())
	for i in range(1, parts.size()):
		if parts[i].size() < 14:
			for p in parts[i]:
				cells[p] = rock
			continue
		var a: Vector2i = parts[i][rng.randi() % parts[i].size()]
		var b: Vector2i = parts[0][0]
		for k in 40:       # a near one, not any one
			var c: Vector2i = parts[0][rng.randi() % parts[0].size()]
			if (c - a).length_squared() < (b - a).length_squared():
				b = c
		_dig(a, b, open, wide)


## A path that wanders on its way.
func _dig(a: Vector2i, b: Vector2i, open: String, wide: int) -> void:
	var p := a
	for i in 400:
		for x in wide:
			for y in wide:
				var q := p + Vector2i(x, y)
				if q.x > 0 and q.y > 0 and q.x < w - 1 and q.y < h - 1 and not _open(q):
					cells[q] = open
		if p == b:
			return
		var d := b - p
		if rng.randf() < 0.2:
			var step: Vector2i = SIDES[rng.randi() % 4]
			var q := p + step
			if q.x > 0 and q.y > 0 and q.x < w - 2 and q.y < h - 2:
				p = q
		elif absi(d.x) > absi(d.y) or (absi(d.x) == absi(d.y) and rng.randf() < 0.5):
			p.x += signi(d.x)
		else:
			p.y += signi(d.y)


## Two or three gaps in the rim, three squares wide, each dug through to the open
## ground: a place you cannot leave is a trap, for you and for whoever runs from you.
func _ways_out(on: String) -> void:
	var first := rng.randi() % 4
	for turn in [0, 2, 1].slice(0, 2 + rng.randi() % 2):
		var d: Vector2i = SIDES[(first + turn) % 4]
		var along := Vector2i(absi(d.y), absi(d.x))
		var p := Vector2i(rng.randi_range(w / 5, w * 4 / 5 - 3), rng.randi_range(h / 5, h * 4 / 5 - 3)) * along \
			+ Vector2i(w - 1 if d.x > 0 else 0, h - 1 if d.y > 0 else 0)
		var near := Vector2i(-1, -1)
		for q in cells:
			if _open(q) and (near.x < 0 or (q - p).length_squared() < (near - p).length_squared()):
				near = q
		_dig(p.clamp(Vector2i.ONE, Vector2i(w - 4, h - 4)), near, on, 3)
		for n in 3:
			for deep in 3:
				var q := p + along * n - d * deep
				if not _open(q):
					cells[q] = on
				keep[q] = true


## High ground: the land goes up in steps of 5 ft, `up` of them more than it would. There
## is a ledge wherever it steps, but for the stretches where you can simply walk up.
func _rise(up: int) -> void:
	var lie := FastNoiseLite.new()
	lie.seed = rng.randi()
	lie.frequency = 0.05
	lie.fractal_type = FastNoiseLite.FRACTAL_NONE
	for p in cells:
		var n := floori(lie.get_noise_2d(p.x, p.y) * 2.5 + 0.5) + up
		if n > 0 and not str(cells[p]) in ["shallows", "deep_water"]:
			high["%d,%d" % [p.x, p.y]] = n
	for p in cells:
		for d in [Vector2i(0, -1), Vector2i(-1, 0)]:
			var q: Vector2i = p + d
			if _open(p) and _open(q) and _up(p) != _up(q) and absi(hash(Vector3i(p.x / 3, p.y / 3, lie.seed))) % 5 > 0:
				_edge(p, q, "cliff")


func _up(p: Vector2i) -> int:
	return int(high.get("%d,%d" % [p.x, p.y], 0))


## Patches of another ground, never on anything but `on`.
func _patches(role: String, n: int, spread: int, on: String) -> void:
	for i in n:
		var p := Vector2i(rng.randi_range(2, w - 3), rng.randi_range(2, h - 3))
		for k in spread:
			if str(cells.get(p, "")) == on:
				cells[p] = role
			p += SIDES[rng.randi() % 4]


# ── Places ──────────────────────────────────────────────────────────────────

## Chambers with winding ways between them: most of it is rock.
func _cave() -> void:
	_size(40, 56, 26, 36, "outcrop")
	var on := "dirt"
	_grow("outcrop", on, 0.53)
	_join("outcrop", on, 2)
	var mids: Array = []
	for i in 3 + rng.randi() % 3:      # chambers, ragged at the rim
		var c := Vector2i(rng.randi_range(6, w - 7), rng.randi_range(6, h - 7))
		var big := rng.randf_range(3.0, 5.2)
		for x in range(-6, 7):
			for y in range(-5, 6):
				var p := c + Vector2i(x, y)
				if p.x > 0 and p.y > 0 and p.x < w - 1 and p.y < h - 1 and Vector2(x, y * 1.25).length() < big + rng.randf_range(-0.7, 0.5):
					cells[p] = on
		mids.append(c)
	for i in range(1, mids.size()):
		_dig(mids[i - 1], mids[i], on, 2)
	_join("outcrop", on, 2)
	_ways_out(on)
	_patches("shallows", 2, 40, on)
	_patches("scree", 4, 12, on)
	_scatter("rubble", 16, _all(), on)
	_scatter("boulder", 12, _all(), on)
	_scatter("firepit", 1, _all(), on)
	_rise(0)


func _wood() -> void:
	_size(36, 52, 24, 32, "thicket")
	var open := str(g["open"])
	_grow("thicket", open, 0.40)
	_join("thicket", open, 3)
	_ways_out(open)
	_patches(str(g["rough"]), 9, 12, open)
	_scatter("boulder", 13, _all(), open)
	_scatter("thicket", 18, _all(), open)
	_scatter("rubble", 7, _all(), open)
	_scatter("debris", 14, _all(), open)
	_rise(0)


func _ridge() -> void:
	_size(38, 52, 24, 32, "outcrop")
	var open := str(g["open"])
	_grow("outcrop", open, 0.39)
	_join("outcrop", open, 3)
	_ways_out(open)
	_patches("scree", 9, 12, open)
	_scatter("boulder", 16, _all(), open)
	_scatter("rubble", 12, _all(), open)
	_rise(1)


func _shore() -> void:
	var open := str(g["open"])
	_size(38, 54, 24, 32, open)
	var coast := FastNoiseLite.new()
	coast.seed = rng.randi()
	coast.frequency = 0.05
	coast.fractal_octaves = 3
	var line := h * rng.randf_range(0.5, 0.62)
	for p in cells:
		var out: float = p.y - line + coast.get_noise_2d(p.x, p.y * 0.6) * h * 0.55
		if out > 3.0:
			cells[p] = "deep_water"
		elif out > 0.8:
			cells[p] = "shallows"
		elif out > -0.4:
			cells[p] = "shore_edge"
	var jx := rng.randi_range(8, w - 12)
	var jy := 0
	while jy < h - 1 and str(cells[Vector2i(jx, jy)]) != "shallows":
		jy += 1
	var long := mini(h - jy, rng.randi_range(6, 10))
	_fill(Rect2i(jx, jy - 1, 3, long + 1), "bridge")
	_fill(Rect2i(jx - 2, jy + long - 2, 7, 2), "bridge")     # the head of the jetty
	_join("deep_water", "shallows", 2)
	_patches(str(g["rough"]), 6, 12, open)
	_scatter("thicket", 24, Rect2i(0, 0, w, maxi(3, int(line * 0.45))), open)
	_scatter("boulder", 13, _all(), open)
	_scatter("wreck", 4, _all(), open)
	_scatter("crates", 9, Rect2i(maxi(0, jx - 7), 0, 16, h), open)
	_scatter("rubble", 12, _all(), open)


## Rooms cut in stone, joined by corridors.
func _dungeon() -> void:
	_size(40, 56, 26, 36, "solid")
	var floor_role := "stone_floor"
	var mids: Array = []
	for i in 400:
		if mids.size() >= w * h / 120:
			break
		var r := Rect2i(0, 0, rng.randi_range(5, 12), rng.randi_range(5, 9))
		r.position = Vector2i(rng.randi_range(2, w - r.size.x - 2), rng.randi_range(2, h - r.size.y - 2))
		if _any_open(r.grow(1)):
			continue
		var shape := rng.randi() % 4
		var c := Vector2(r.position) + Vector2(r.size) * 0.5 - Vector2(0.5, 0.5)
		for x in range(r.position.x, r.end.x):
			for y in range(r.position.y, r.end.y):
				var at := Vector2(x, y) - c
				var inside := true
				match shape:
					1: inside = pow(at.x / (r.size.x * 0.5), 2) + pow(at.y / (r.size.y * 0.5), 2) <= 1.05     # round
					2: inside = not (at.x > r.size.x * 0.12 and at.y < -r.size.y * 0.1)                       # an L
					3: inside = absf(at.x) < r.size.x * 0.28 or absf(at.y) < r.size.y * 0.28                  # a cross
				if inside:
					cells[Vector2i(x, y)] = floor_role
		mids.append(Vector2i(c.round()))
		_furnish(r, floor_role, rng.randi() % 5)
	# Each room to the nearest one already joined, then a loop or two so there is
	# more than one way round.
	var joined: Array = [mids[0]]
	var rest: Array = mids.slice(1)
	while not rest.is_empty():
		var best: Array = []
		for a in joined:
			for b in rest:
				if best.is_empty() or (a - b).length_squared() < (best[0] - best[1]).length_squared():
					best = [a, b]
		_corridor(best[0], best[1], floor_role)
		joined.append(best[1])
		rest.erase(best[1])
	for i in 2:
		_corridor(mids[rng.randi() % mids.size()], mids[rng.randi() % mids.size()], floor_role)
	_join("solid", floor_role, 2)
	_ways_out(floor_role)
	_scatter("rubble", 14, _all(), floor_role)


func _any_open(r: Rect2i) -> bool:
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			if _open(Vector2i(x, y)):
				return true
	return false


## Straight, one turn, two squares wide.
func _corridor(a: Vector2i, b: Vector2i, role: String) -> void:
	var turn := Vector2i(b.x, a.y) if rng.randf() < 0.5 else Vector2i(a.x, b.y)
	for leg in [[a, turn], [turn, b]]:
		var lo := Vector2i(mini(leg[0].x, leg[1].x), mini(leg[0].y, leg[1].y))
		var hi := Vector2i(maxi(leg[0].x, leg[1].x), maxi(leg[0].y, leg[1].y))
		for x in range(lo.x, hi.x + 2):
			for y in range(lo.y, hi.y + 2):
				var p := Vector2i(x, y)
				# Clears whatever stands in the way: a corridor is never blocked.
				if p.x > 0 and p.y > 0 and p.x < w - 1 and p.y < h - 1 and not _open(p):
					cells[p] = role


## What a room is for: a pillared hall, a store, a meeting room, a pool, or bare.
func _furnish(r: Rect2i, on: String, kind: int, id := -1) -> void:
	match kind:
		0:
			for x in range(r.position.x + 1, r.end.x - 1, 3):
				for y in [r.position.y + 1, r.end.y - 2]:
					var p := Vector2i(x, y)
					if str(cells.get(p, "")) == on and _spare(p):
						cells[p] = "pillar"
			_scatter("brazier", 1, r.grow(-1), on, id)
		1: _scatter("crates", 3 + r.get_area() / 14, r, on, id)
		2:
			_scatter("table", 2 + r.get_area() / 16, r.grow(-1), on, id)
			_scatter("crates", 1, r, on, id)
		3:
			_scatter("statue", 1, r.grow(-1), on, id)
			_scatter("rubble", 3, r, on, id)
		_:
			_scatter("table", 1, r, on, id)
			_scatter("crates", 1, r, on, id)


## A building: rooms of different depths hung on a hallway, so its outline steps in
## and out, with a great hall at one end and a yard around it.
func _building() -> void:
	var tall := rng.randf() < 0.35                     # the hallway may run up instead of across
	_size(34, 48, 24, 30, str(g["open"]))
	if tall:
		_size(26, 34, 32, 40, str(g["open"]))
	var long := (h if tall else w) - 6
	var deep := (w if tall else h) - 6
	var floor_role := str(g["floor"])
	var flip := rng.randf() < 0.5                      # which end the great hall is at
	var place := func(a0: int, d0: int, a_len: int, d_len: int) -> Rect2i:
		var a := (long - a0 - a_len) if flip else a0
		return Rect2i(3 + d0, 3 + a, d_len, a_len) if tall else Rect2i(3 + a, 3 + d0, a_len, d_len)
	var hall_len := rng.randi_range(9, 13)
	var way := int(deep * rng.randf_range(0.42, 0.55))      # where the hallway runs
	var top := rng.randi_range(0, 2)
	var great: Rect2i = place.call(0, top, hall_len, rng.randi_range(maxi(way + 4 - top, 10), deep - top))
	_fill(great, floor_role, 1)
	_fill(place.call(hall_len, way, long - hall_len, 2), floor_role, 2)
	var rooms: Array = []
	var id := 3
	for side in 2:
		var at := hall_len
		while at < long - 2:
			var a_len := mini(rng.randi_range(4, 8), long - at)
			if long - at - a_len < 4:
				a_len = long - at
			var room_for := way if side == 0 else deep - way - 2
			var d_len := rng.randi_range(4, maxi(4, mini(9, room_for)))
			# Now and then a gap: the yard comes right up to the hallway.
			if rng.randf() < 0.86 or rooms.is_empty():
				var r: Rect2i = place.call(at, way - d_len if side == 0 else way + 2, a_len, d_len)
				_fill(r, floor_role, id)
				rooms.append([id, r])
				id += 1
			at += a_len
	_wall_rooms()
	_door(1, 2, 2)
	_door(1, 0, 2)
	_door(2, 0, 1)
	for r in rooms:
		_door(r[0], 2, 1 if rng.randf() < 0.6 else 2)
		if rng.randf() < 0.3:
			_door(r[0], 0, 1)
		if rng.randf() < 0.35:
			_door(r[0], int(r[0]) + 1, 1)
	# The great hall: pillars, a fire, a counter to duck behind, tables.
	for x in range(great.position.x + 2, great.end.x - 1, 4):
		for y in range(great.position.y + 2, great.end.y - 1, 5):
			if _spare(Vector2i(x, y)):
				cells[Vector2i(x, y)] = "pillar"
	var mid := great.get_center()
	if _spare(mid):
		cells[mid] = "firepit"
	for x in range(great.position.x + 2, great.position.x + 6):
		_edge(Vector2i(x, great.end.y - 3), Vector2i(x, great.end.y - 2), "low_wall")
	_scatter("table", 4 + great.get_area() / 16, great.grow(-1), floor_role, 1)
	_scatter("crates", 4, great, floor_role, 1)
	for r in rooms:
		_furnish(r[1], floor_role, [1, 2, 2, 4, 0][rng.randi() % 5], r[0])
	_scatter("crates", 6, _all(), str(g["open"]))
	_scatter("wreck", 1, _all(), str(g["open"]))
	_scatter("thicket" if str(g["open"]) != "cobble" else "crates", 9, _all(), str(g["open"]))


## City blocks. Streets divide it, alleys cut into the blocks, some end nowhere.
func _city() -> void:
	_size(40, 56, 28, 36, "building")
	var road := "cobble"
	var xs := _cuts(w)
	var ys := _cuts(h)
	for c in xs:
		_fill(Rect2i(c[0], 0, c[1], h), road)
	for c in ys:
		_fill(Rect2i(0, c[0], w, c[1]), road)
	# The blocks between them.
	var blocks: Array = []
	var x0 := 0
	for c in xs + [[w, 0]]:
		var y0 := 0
		for d in ys + [[h, 0]]:
			var b := Rect2i(x0, y0, int(c[0]) - x0, int(d[0]) - y0)
			if b.size.x >= 3 and b.size.y >= 3:
				blocks.append(b)
			y0 = int(d[0]) + int(d[1])
		x0 = int(c[0]) + int(c[1])
	var shops := 0
	for b in blocks:
		var roll := rng.randf()
		var inner: bool = b.position.x > 0 and b.position.y > 0 and b.end.x < w and b.end.y < h
		if b.size.x >= 6 and b.size.y >= 5 and (roll < 0.3 or (inner and shops == 0)):
			_shop(b, 10 + shops)
			shops += 1
		elif b.size.x >= 7 and b.size.y >= 7 and roll < 0.6:
			_court(b, road)
		elif maxi(b.size.x, b.size.y) >= 7:
			_alley(b, road)
	_join("building", road, 2)
	_scatter("wreck", 7, _all(), road)
	_scatter("crates", 26, _all(), road)
	_scatter("table", 10, _all(), road)
	_scatter("rubble", 9, _all(), road)


## Where streets cross one side of the city: [start, width], uneven on purpose.
func _cuts(long: int) -> Array:
	var out: Array = []
	var at := rng.randi_range(5, 9)
	while at < long - 5:
		var wide: int = [2, 3, 4, 5][rng.randi() % 4]
		out.append([at, wide])
		at += wide + rng.randi_range(7, 13)
	return out


## A shop or a house with its door open: walls, a counter, two rooms if it is wide.
func _shop(b: Rect2i, id: int) -> void:
	var r := b.grow(-1) if b.size.x > 8 and b.size.y > 7 else b
	if r != b:
		_fill(b, "cobble")
	var floor_role := str(g["floor"])
	_fill(r, floor_role, id * 2)
	if r.size.x >= 8:
		var back := rng.randi_range(3, r.size.x / 2)
		_fill(Rect2i(r.position.x if rng.randf() < 0.5 else r.end.x - back, r.position.y, back, r.size.y), floor_role, id * 2 + 1)
	for p in room:
		if int(room[p]) / 2 != id:
			continue
		for d in SIDES:
			var q: Vector2i = p + d
			if int(room.get(q, 0)) != int(room[p]):
				_edge(p, q, "window" if not room.has(q) and (p.x + p.y * 2) % 4 == 0 else "wall")
	_door(id * 2, 0, 1)
	if not _door(id * 2, 0, 2):
		_fill(r, "building")
		return
	if r.size.x >= 8:
		_door(id * 2 + 1, id * 2, 1)
	_scatter("table", 2, r.grow(-1), floor_role)
	_scatter("crates", 3, r, floor_role)


## A yard in the middle of a block, reached by one passage.
func _court(b: Rect2i, road: String) -> void:
	var yard := b.grow(-2)
	_fill(yard, road)
	var d: Vector2i = SIDES[rng.randi() % 4]
	var p := yard.get_center()
	for i in 40:
		if not b.has_point(p):
			break
		_fill(Rect2i(p, Vector2i(2, 2)).intersection(b), road)
		p += d
	_scatter("crates", 2, yard, road)


## An alley into the block. Half go right through; half are dead ends.
func _alley(b: Rect2i, road: String) -> void:
	var across := b.size.x < b.size.y
	var span := b.size.x if across else b.size.y
	var long := b.size.y if across else b.size.x
	var at := rng.randi_range(2, maxi(2, long - 4))
	var deep := span if rng.randf() < 0.5 else maxi(2, span - 2)
	var from := 0 if rng.randf() < 0.5 else span - deep
	_fill(Rect2i(b.position + Vector2i(from, at), Vector2i(deep, 2)) if across else Rect2i(b.position + Vector2i(at, from), Vector2i(2, deep)), road)
