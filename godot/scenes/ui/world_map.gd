extends Control
## 🗺 The living map (docs/rituals/WorldMap.md): the world's chart as living
## paper — wheel-zoom into it, drag to pan, cloud shadows drifting. Visited
## places sit lamp-lit and named; the unknown waits under fog. Quest
## destinations pulse gold; hovering a place draws the road from here.
## Draws entirely from data — no state of its own beyond the camera.
##
## NO SCALE BAR, on purpose. A location's x/y are percentages of the chart, not
## distances — the worlds carry no unit of length at all. A scale would be a
## drawn lie, and a map that lies about distance is worse than one that stays
## quiet about it.

signal travel_requested(place: String)
## AT-5 — clicking the place you are ALREADY STANDING IN did nothing at all, so
## the gesture was free. It is the natural way in: travel there, then step inside.
signal enter_requested(place: String)

var locations: Array = []
var here := ""
var seen: Array = []          # visited place names (world.seen + here)
var fog := true               # table rule: false = the whole chart is known
var quest_text := ""          # active quest prose — matched against names
var _hover := -1
var _camera := MythCamera.new()  # the shared MDL pan/zoom (adopted per Backlog §3)
var _phase := 0.0
var _paper: ColorRect = null
var _paper_world := ""
var _paper_regions := PackedVector2Array()
## A built world draws its city here, over the ground and under the pins.
const MapCity := preload("res://ui/map_city.gd")
const MapLand := preload("res://ui/map_land.gd")
var _land_art: Node2D = null
var _city: Node2D = null
var _city_key := ""
var _city_names: Array[String] = []   # district index -> region name
var _city_label_at := {}              # region name -> where its name has room
## ── AT-10: WHAT IS DRAWN ON THE LAND ─────────────────────────────────────────
## On a book map the land is not a colour, it is a SURFACE WITH THINGS ON IT:
## ranges of little peaks, clumps of trees, a scatter of hills. Without them the
## parchment renders a correct coastline round an empty beige field — which is
## what the first parchment pass looked like, and why it read as unfinished
## rather than as a map.
##
## Built once per (world, size) and cached: this is a few hundred glyphs and
## `_draw` runs every frame for the cloud shadows.
var _glyphs: Array = []          # {"p": Vector2, "kind": String, "s": float}
var _glyph_key := ""
## Ornament: the rose, the ships, the thing in the deep. Placed in open water,
## cached with the glyphs, and never allowed near a pin — see _ensure_ornament.
var _ornament: Array = []        # {"p": Vector2, "kind": String, "s": float}
## Where each name was actually placed last frame. A label is laid out ONCE per
## visible set and reused, because the solver is order-dependent: solving it
## fresh every frame with a different iteration order would make the names
## twitch between two equally-good positions.
var _label_at := {}              # name -> Vector2 (screen, pre-camera)
var _label_key := ""

## AT-3 — TWO TIERS: the realm, and one region within it.
##
## The backlog asked for realm → city → street. Two of those three exist in the
## world model and the third does not: a place is a POINT with a region and a
## kind, and there is no such thing as a street, a city interior, or anything
## inside a place at all. Building a street tier would mean inventing the data
## for it and then painting it, which is a content project, not a map feature.
##
## What was genuinely missing is the tier the data already has. Regions were
## invisible on the chart — the GM can charter one with [[region]] and the
## player would never see it appear. Now they are named on the paper, and
## clicking one frames it and dims everything outside, which is what "zoom to a
## region" actually means when the region is an area of the same chart.
var regions: Array = []
var _focus := ""              # region name, or "" for the whole realm
var _region_hover := -1

## ── ROADS THAT FOLLOW THE LAND ───────────────────────────────────────────────
##
## Roads were straight lines between pins, which is a spider-web rather than a
## road network: no road in any world runs dead straight across a bay and over a
## mountain because those were the two ends. So the road is ROUTED — an A* over a
## cost field, cheap on open ground and dear through water and high country. It
## bends around the bay because the bay costs more, not because a wobble was
## added to make it look bent.
##
## THE FIELD IS `WorldTerrain`, NOT THE PAINTING. This used to sample `chart.png`
## and call blue "water" and dark "steep", which is a colour heuristic over
## generated art — the thing [Terrain.md] deleted for the battle map. The comment
## here argued that two of its three objections did not apply. Measured
## 2026-08-26, they did:
##
##   · Neon Spire: 73.2 % of a flat city classified "expensive" (night shadow
##     read as mountain) and 0.2 % water found, in a world whose chart prompt
##     asks for light-filled canals. Roads detoured up to 1.80x around glow.
##   · Brasshaven: 0.0 % water. Its prompt also asks for canals.
##   · Worse, the plates are not maps at all — they are oblique landscape
##     illustrations WITH A HORIZON, so part of every cost grid was sky.
##
## AT-4 had already forbidden exactly this ("the paper stops claiming positions
## it cannot honour", 8a56197). This function landed two hours later and quietly
## undid it. The ground is data now, generated before anything is drawn, and
## nothing here opens an image.
##
## Built ONCE per (world, size) and every route cached — `_draw` runs every frame
## for the cloud shadows, and re-routing there would be a per-frame A*.
var _land: AStarGrid2D = null
var _land_key := ""
var _routes := {}             # "ax,ay|bx,by" → PackedVector2Array

## SEVEN KINDS, TOLD APART BY COLOUR **AND** SHAPE.
##
## This shipped with `tavern` and `settlement` both gold and `landmark` and
## `ruin` both amethyst — pairs the legend listed twice in one colour, which is
## worse than no legend because it looks like information. The check that let it
## through asserted every kind HAD a colour, not that the colours DIFFERED.
##
## Measuring them then showed the palette simply does not hold seven separable
## hues: gold and ember land 0.165 apart, which is yellow beside orange at 8 px.
## Rather than force seven colours nobody can name, each kind carries a MARK as
## well — and a shape survives being printed, dimmed, or seen by the ~8% of men
## who will not agree with us about the orange one.
const KIND_MARK := {
	"tavern":     {"col": "gold",          "shape": "dot"},      # the hearth
	"shop":       {"col": "ember",         "shape": "ring"},     # trade
	"settlement": {"col": "ink",           "shape": "square"},   # walls and numbers
	"landmark":   {"col": "amethyst",      "shape": "diamond"},  # the notable thing
	"ruin":       {"col": "amethyst_deep", "shape": "diamond"},  # what is left of one
	"wilds":      {"col": "danger",        "shape": "dot"},      # the road with teeth
	"home":       {"col": "ink_dim",       "shape": "square"},   # where you are welcome
}


func kind_color(kind: String) -> String:
	var m = KIND_MARK.get(kind)
	return str(m["col"]) if m is Dictionary else "ink_soft"


func kind_shape(kind: String) -> String:
	var m = KIND_MARK.get(kind)
	return str(m["shape"]) if m is Dictionary else "dot"


## One marker, drawn the same on the chart and in the legend — so the key is
## literally a picture of the thing it explains.
##
## AT-10 — THE SYMBOL NOW CARRIES THE KIND ON ITS OWN. This took a `shape` and a
## `col` because the palette does not hold seven separable hues and the pair was
## needed to tell seven kinds apart. On a one-ink chart there is no hue left at
## all, so the silhouette has to do the whole job — which is a stronger version
## of the same accessibility rule, not a relaxation of it. `MapInk` is the single
## home; `place_map` had its own copy of this function before it existed.
func _draw_mark(at: Vector2, kind: String, _col: Color, r: float) -> void:
	MapInk.draw_mark(self, at, kind, _ink(), _paper_tone(), r * _mark_scale())

## AT-1 — WHAT THE COLOURS MEAN.
##
## The chart has always coloured its pins by kind and never once said so: gold,
## soft gold, amethyst and red, with nothing to read them by. A key is the
## cheapest thing that turns a picture of dots into a map.
##
## Labels live beside the colours rather than in a second table, because two
## tables drift and the drift is invisible — the legend would keep naming a
## colour the pins had stopped using.
const KIND_LABEL := {"tavern": "inn", "shop": "trade", "landmark": "landmark",
	"wilds": "wilds", "home": "home", "settlement": "settlement", "ruin": "ruin"}


func _ready() -> void:
	# PY-14 — self-drawn: a theme change does not repaint us, so ask.
	Ui.repaint_on_skin(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true  # the paper must never flood the neighbours
	custom_minimum_size = Vector2(680, 430)
	_paper = ColorRect.new()
	_paper.show_behind_parent = true
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_paper)
	_sync_paper()
	# ALWAYS PROCESS. `set_process(not Ui.reduce_motion)` was right when _process
	# only drove cloud drift and a pulse; it now also keeps the paper aligned to
	# the camera, and a player with reduce_motion on would have panned the pins
	# away from the ground under them.
	set_process(true)


func _process(delta: float) -> void:
	_phase += delta
	_sync_paper()
	queue_redraw()


## THE PAPER IS A CHILD, DRAWN BEHIND THIS NODE.
##
## A ShaderMaterial set on this Control would apply to everything it draws — the
## pins, the roads, the names, the legend — so the chart lives on its own
## ColorRect with `show_behind_parent`, which is exactly what that flag is for.
## Godot draws behind-parent children, then the parent, then normal children, so
## the scrim and every pin still land on top.
##
## It carries the camera itself rather than riding `draw_set_transform`, which
## only moves the parent's OWN draws. Keep these two in step: if the paper and
## the pins ever disagree about pan or zoom, the map is lying about position
## again, which is the whole defect this work exists to end.
func _sync_paper() -> void:
	if _paper == null:
		return
	var wid := GameState.world_id()
	if _paper_world != wid:
		_paper_world = wid
		_paper.material = WorldTerrain.for_world(wid).paper_material()
		if _is_city():
			var gm := ShaderMaterial.new()
			gm.shader = MapCity.GROUND
			for k in ["height_tex", "sea_level"]:
				gm.set_shader_parameter(k, _paper.material.get_shader_parameter(k))
			_paper.material = gm
		elif _is_land():
			_paper.material = MapLand.ground_material(WorldTerrain.for_world(wid))
	_paper.position = _camera.cam
	_paper.size = size
	_paper.scale = Vector2(_camera.zoom, _camera.zoom)
	_sync_city()
	_sync_land()
	if _is_city() or _is_land():
		return
	# AT-8 — the regions the player has actually reached, in the shader's own UV
	# space. Rebuilt only when the set changes: this runs every frame.
	var uvs := _region_uvs()
	if uvs != _paper_regions:
		_paper_regions = uvs
		var mat := _paper.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("region_n", uvs.size())
			# The uniform is a fixed-size array; a short one leaves stale hearts
			# behind it, and `region_n` would be the only thing hiding them.
			var padded := PackedVector2Array(uvs)
			while padded.size() < 8:
				padded.append(Vector2.ZERO)
			mat.set_shader_parameter("region_at", padded)


func _is_city() -> bool:
	return WorldSkin.family_for_id(GameState.world_id()) == "cyber"


## On painted country a place is a small picture, bigger than any tree or hill
## round it. The key is drawn at the old size: it is a list, not a landscape.
func _mark_scale() -> float:
	return 2.7 if _is_land() else 1.5


func _is_land() -> bool:
	return MapLand.LOOK.has(WorldSkin.family_for_id(GameState.world_id()))


## Country is replanted when a place becomes known, because its name, its pin and
## its road need the room.
func _sync_land() -> void:
	if not _is_land():
		if _land_art != null:
			_land_art.visible = false
		return
	if _land_art == null:
		_land_art = MapLand.new()
		_land_art.show_behind_parent = true
		add_child(_land_art)
	_land_art.visible = true
	_land_art.position = _camera.cam
	_land_art.scale = Vector2(_camera.zoom, _camera.zoom)
	if size.x < 8.0:
		return
	var key := _known_key()
	if key == _city_key:
		return
	_city_key = key
	# Region names first, then place names, then trees round both.
	var hearts := PackedVector2Array()
	var owner_of: Array[int] = []
	_city_names.clear()
	for r in regions:
		if r is Dictionary and str(r.get("name", "")) != "":
			_city_names.append(str(r["name"]))
	var ways := _known_ways()
	var pins: Array = []
	var groves: Array = []
	for l in locations:
		if l is Dictionary and _known(str(l.get("name", ""))):
			pins.append(_pos_of(l))
			# THE PLACES SAY WHERE A REGION IS. Its stored centre did, and drew
			# "The Mournwood" across the sheet from the Mournwood.
			# One chartered in play may have no region: it claims no ground.
			if _city_names.has(str(l.get("region", ""))):
				hearts.append(_pos_of(l))
				owner_of.append(_city_names.find(str(l["region"])))
			# A PLACE CALLED A WOOD STANDS IN ONE.
			for w in ["wood", "forest", "grove", "thicket"]:
				if str(l["name"]).to_lower().contains(w):
					groves.append(_pos_of(l))
	_city_label_at = _district_labels(hearts, owner_of, pins, ways)
	_label_key = ""
	var font: Font = Ui.display
	_solve_labels(font)
	var keep: Array = []
	for l in locations:
		if l is Dictionary and _known(str(l.get("name", ""))):
			var nm := str(l["name"])
			keep.append(Rect2(_pos_of(l) - Vector2(20, 20), Vector2(40, 40)))
			if _label_at.has(nm):
				var sz := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
				keep.append(Rect2(_label_at[nm] - Vector2(3, sz.y * 0.8), sz + Vector2(6, 2)))
	for rg in _visible_regions():
		keep.append(_region_rect(font, str(rg["name"]), rg["at"]))
	var at_all := PackedVector2Array()
	var of_all := PackedInt32Array()
	for i in 32:
		at_all.append(hearts[i] / size if i < hearts.size() else Vector2.ZERO)
		of_all.append(owner_of[i] if i < hearts.size() else 0)
	var gm := _paper.material as ShaderMaterial
	gm.set_shader_parameter("aspect", size.x / size.y)
	gm.set_shader_parameter("region_n", mini(hearts.size(), 32) if _city_names.size() > 1 else 0)
	gm.set_shader_parameter("region_at", at_all)
	gm.set_shader_parameter("region_of", of_all)
	_land_art.build(size, WorldTerrain.for_world(GameState.world_id()), keep, ways, groves)


## What the drawn ground depends on: the world, the size and which places are known.
func _known_key() -> String:
	var known := ""
	for l in locations:
		if l is Dictionary and _known(str(l.get("name", ""))):
			known += str(l["name"]) + "|"
	return "%s@%dx%d|%d|%s" % [GameState.world_id(), int(size.x), int(size.y), locations.size(), known]


## Every road the player can see, as drawn.
func _known_ways() -> Array:
	var ways: Array = []
	for pair in _web():
		ways.append(_route(pair[0], pair[1]))
	for r in GameState.roads():
		var a := str(r.get("from", ""))
		var b := str(r.get("to", ""))
		if _known(a) and _known(b) and _pos_of_named(a) != Vector2.INF and _pos_of_named(b) != Vector2.INF:
			ways.append(_route(_pos_of_named(a), _pos_of_named(b)))
	return ways


## The city is rebuilt only when what it must keep clear of changes: the size,
## or which places are known.
func _sync_city() -> void:
	if not _is_city():
		if _city != null:
			_city.visible = false
		return
	if _city == null:
		_city = MapCity.new()
		_city.show_behind_parent = true
		add_child(_city)
	_city.visible = true
	_city.position = _camera.cam
	_city.scale = Vector2(_camera.zoom, _camera.zoom)
	var key := _known_key()
	if key == _city_key or size.x < 8.0:
		return
	_city_key = key
	_city_names.clear()
	for r in regions:
		if r is Dictionary and str(r.get("name", "")) != "" and _city_names.size() < 8:
			_city_names.append(str(r["name"]))
	# EVERY PLACE OWNS THE BLOCKS NEAREST IT, so a district always contains the
	# places that belong to it, whatever shape the region's own centre implies.
	var seeds := PackedVector2Array()
	var owner_of: Array[int] = []
	for l in locations:
		if l is Dictionary and _city_names.has(str(l.get("region", ""))):
			seeds.append(_pos_of(l))
			owner_of.append(_city_names.find(str(l["region"])))
	var ways := _known_ways()
	var pins: Array = []
	for l in locations:
		if l is Dictionary and _known(str(l.get("name", ""))):
			pins.append(_pos_of(l))
	var towers: Array = []
	for i in locations.size():
		if locations[i] is Dictionary and str(locations[i].get("kind", "")) == "landmark" \
				and _known(str(locations[i].get("name", ""))):
			towers.append([_pos_of(locations[i]),
				maxi(_city_names.find(str(locations[i].get("region", ""))), 0)])
	_city.build(size, WorldTerrain.for_world(GameState.world_id()), seeds, owner_of, _city_names, pins, ways, towers)
	_city_label_at = _district_labels(seeds, owner_of, pins, ways)
	_label_key = ""
	var lit := PackedFloat32Array()
	for i in 8:
		lit.append(1.0 if seeds.is_empty() or (i < _city_names.size()
			and _region_anchor(_city_names[i]) != Vector2.INF) else 0.0)
	var hearts := PackedVector2Array()
	var owners := PackedInt32Array()
	for i in 32:
		hearts.append(seeds[i] / size if i < seeds.size() else Vector2.ZERO)
		owners.append(owner_of[i] if i < seeds.size() else 0)
	for m in [_paper.material as ShaderMaterial, _city.material as ShaderMaterial]:
		if m == null:
			continue
		m.set_shader_parameter("lamp", PackedColorArray(MapCity.LAMPS))
		m.set_shader_parameter("lit", lit)
	var gm := _paper.material as ShaderMaterial
	gm.set_shader_parameter("aspect", size.x / size.y)
	gm.set_shader_parameter("hearts", mini(seeds.size(), 32))
	gm.set_shader_parameter("heart", hearts)
	gm.set_shader_parameter("owner", owners)


## A DISTRICT'S NAME GOES WHERE THE DISTRICT HAS ROOM: the point inside it
## furthest from every road, pin and border. The mean of its places put "THE
## UNDERCITY" in the middle of another district, because it has two halves.
func _district_labels(seeds: PackedVector2Array, owner_of: Array[int], pins: Array, ways: Array) -> Dictionary:
	var keep := PackedVector2Array(pins)
	for w in ways:
		for i in range(0, w.size(), 2):
			keep.append(w[i])
		for i in range(1, w.size()):
			keep.append(w[i - 1].lerp(w[i], 0.5))
	var best := {}
	var out := {}
	if seeds.is_empty() or _city_names.is_empty():
		return out
	var ground := WorldTerrain.for_world(GameState.world_id())
	for gy in range(2, 23):
		for gx in range(3, 38):
			var p := Vector2(gx / 40.0, gy / 24.0) * size
			var near := 0
			for i in seeds.size():
				if p.distance_squared_to(seeds[i]) < p.distance_squared_to(seeds[near]):
					near = i
			var room: float = minf(minf(p.x, size.x - p.x) * 0.7, minf(p.y, size.y - p.y) * 1.4)
			for i in seeds.size():
				if owner_of[i] != owner_of[near]:
					room = minf(room, (p.distance_to(seeds[i]) - p.distance_to(seeds[near])) * 0.5)
			for k in keep:
				room = minf(room, ((p - k) * Vector2(0.3, 1.0)).length())   # a name is wide
			var nm := _city_names[owner_of[near]]
			# On dry land for its whole length, if there is any such spot.
			var half := nm.length() * 0.45 * _region_px()
			for k in range(-2, 3):
				if _wet(ground, p + Vector2(half * k * 0.5, 0)):
					room *= 0.6
			if room > float(best.get(nm, 0.0)):
				best[nm] = room
				out[nm] = p
	return out


## Region hearts as UV, fog-gated. `_region_anchor` returns INF for a region with
## nothing known inside it, which is exactly the gate the labels already use — so
## the tint appears the moment the name does, and never before it.
##
## The HEART, not the anchor: `_region_anchor` is where the LABEL sits, dropped
## below the cluster so it does not print through a pin. Dividing the land by
## label positions would put every march a little south of where it belongs.
func _region_uvs() -> PackedVector2Array:
	var out := PackedVector2Array()
	for r in regions:
		if not (r is Dictionary):
			continue
		var nm := str(r.get("name", ""))
		if nm == "" or _region_anchor(nm) == Vector2.INF:
			continue
		out.append(Vector2(float(r.get("x", 50)) / 100.0, float(r.get("y", 50)) / 100.0))
		if out.size() >= 8:
			break     # the shader's array is eight; REGION_PLACE_CAP keeps worlds small
	return out


## ── AT-6: THREE STATES, NOT TWO ──────────────────────────────────────────────
##
## `_known` was `not fog or nm == here or seen.has(nm)` — a place was either fully
## known or a question mark under a cloud. That collapses two different kinds of
## knowing: you can know OF the Sunken Fort without having stood in it.
##
## The precedent is exact. Baldur's Gate II updates the world map from dialogue
## alone; Pillars of Eternity greys the icon of a location learned by being told
## about it; Skyrim draws known-unvisited black against visited white. All three
## ship the middle state this file did not have.
##
## HEARD is clickable, following BG2 rather than Pillars: you know the place is
## out there, and setting off for it is the entire point of a chart.
enum { UNKNOWN, HEARD, VISITED }


func _state_of(nm: String) -> int:
	if not fog:
		return VISITED                  # the table turned fog off; all is known
	if nm == here or seen.has(nm) or GameState.visited(nm):
		return VISITED
	return HEARD if GameState.heard_of(nm) else UNKNOWN


## Kept as the "is this drawn at all" test, which is what every caller wanted it
## for. A place merely heard of IS drawn — that is the point — so this is now
## true one state earlier than it used to be.
func _known(nm: String) -> bool:
	return _state_of(nm) != UNKNOWN


func _questward(nm: String) -> bool:
	return nm != "" and quest_text != "" and quest_text.to_lower().contains(nm.to_lower())


func _pos_of(l: Dictionary) -> Vector2:
	return Vector2(float(l.get("x", 50)) / 100.0 * size.x, float(l.get("y", 50)) / 100.0 * size.y)


## Read the chart into a walkable cost grid. Water is dear, dark high ground is
## dear, open country is cheap. Nothing is marked SOLID — a road must always be
## drawable between two places the engine says you can travel between, so the
## worst land is expensive rather than impossible. An unroutable pair would mean
## a pin with no line to it, which reads as a bug.
func _ensure_land() -> void:
	var key := "%s@%dx%d" % [GameState.world_id(), int(size.x), int(size.y)]
	if _land != null and _land_key == key:
		return
	_land_key = key
	_routes.clear()
	var ground := WorldTerrain.for_world(GameState.world_id())
	_land = AStarGrid2D.new()
	_land.region = Rect2i(0, 0, WorldTerrain.W, WorldTerrain.H)
	# The grid is the TERRAIN's resolution, not one of its own. A second grid size
	# meant a resample between the two, and a resample is where a coordinate
	# mismatch hides — which is the bug this whole change exists to end.
	_land.cell_size = Vector2(size.x / float(WorldTerrain.W), size.y / float(WorldTerrain.H))
	_land.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	_land.update()
	for y in WorldTerrain.H:
		for x in WorldTerrain.W:
			_land.set_point_weight_scale(Vector2i(x, y), ground.route_cost(Vector2i(x, y)))


## Screen pixels to a terrain cell, THROUGH PERCENT — the coordinate space every
## place already uses. Going straight from pixels to cells would work today and
## break the moment the chart is drawn at anything but the full rect; percent is
## the one space the pins, the terrain and the paper all agree on.
## Peaks on the high ground, trees on the low, hills between — sampled off the
## SAME field the pins stand on, so a range drawn here is a range the roads
## actually detour around.
func _ensure_glyphs() -> void:
	var key := "%s@%dx%d" % [GameState.world_id(), int(size.x), int(size.y)]
	if _glyph_key == key:
		return
	_glyph_key = key
	_glyphs.clear()
	var g := WorldTerrain.for_world(GameState.world_id())
	var urban: float = float(WorldTerrain.URBAN.get(g.family, 0.0))
	# COVER COMES IN PATCHES. A per-cell dice roll scatters trees evenly across
	# every plain on the map, which reads as speckle — no real map has woodland
	# spread like static. A low-frequency field gates them instead, so forests
	# are woods with edges and clearings between, and the same field thinned the
	# hill arcs that were carpeting the whole interior.
	var cover := FastNoiseLite.new()
	cover.seed = g.seed_used + 5417
	cover.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	cover.frequency = 0.055
	# A stride, not every cell: 6144 glyphs is a texture, not a drawing. Peaks
	# are sparser than trees because a mountain glyph is bigger and a range of
	# six reads as a range where sixty reads as noise.
	for cy in range(1, WorldTerrain.H - 1, 2):
		for cx in range(1, WorldTerrain.W - 1, 2):
			var c := Vector2i(cx, cy)
			var k := g.klass(c)
			if k == WorldTerrain.DEEP or k == WorldTerrain.SHOAL:
				continue
			var h := absi(hash(Vector2i(cx * 7, cy * 13)))
			var roll := float(h % 1000) / 1000.0
			var jit := Vector2(float((h >> 3) % 100) / 100.0 - 0.5,
				float((h >> 9) % 100) / 100.0 - 0.5) * 1.6
			var at := g.pct_of(c) + jit
			var kind := ""
			var scale := 1.0
			var cv := cover.get_noise_2d(float(cx), float(cy)) * 0.5 + 0.5
			if k == WorldTerrain.PEAK and roll < 0.72:
				kind = "peak"
				scale = 0.85 + float((h >> 5) % 60) / 100.0
			elif k == WorldTerrain.HILL and cv > 0.60 and roll < 0.45:
				kind = "hill"
				scale = 0.8 + float((h >> 7) % 40) / 100.0
			elif k == WorldTerrain.PLAIN and cv > 0.56 and roll < 0.72:
				# A CITY HAS NO FORESTS. On an urban world the low ground carries
				# built blocks instead — the same rule `Art.CHART_GROUND` states
				# and the shader's `urban` term already follows.
				kind = "block" if roll < 0.72 * urban else "tree"
				scale = 0.75 + float((h >> 11) % 50) / 100.0
			if kind != "":
				_glyphs.append({"p": at, "kind": kind, "s": scale})


## ── AT-13: NAMES THAT DO NOT SIT ON TOP OF EACH OTHER ────────────────────────
##
## Every label was drawn at a fixed offset above its pin, so two places close
## together printed through one another and a name over a mountain range became
## unreadable. A chart engraver moves the word — above, below, out to one side —
## until it is clear, and that is a solvable problem rather than a matter of
## taste.
##
## Greedy, in draw order, over eight candidate positions at two distances. Not
## optimal, and it does not need to be: with a dozen names the first fit is
## almost always the one a person would pick, and the failure mode of a greedy
## pass (one name pushed further out than strictly necessary) is invisible where
## the failure mode of no pass at all is two words on top of each other.
##
## SOLVED ONCE PER VISIBLE SET, not per frame. The result depends on the order
## labels are placed, so re-solving every frame with the hover changing would let
## a name flick between two equally good spots.
const LABEL_TRIES: Array[Vector2] = [
	Vector2(0, -1), Vector2(0, 1), Vector2(1, -0.35), Vector2(-1, -0.35),
	Vector2(1, 0.7), Vector2(-1, 0.7), Vector2(1, -1), Vector2(-1, -1)]


func _solve_labels(font: Font) -> void:
	# FOCUS IS IN THE KEY: focusing a region changes which names are drawn, and a
	# layout cached for the whole realm left the focused view's names where the
	# realm's neighbours had pushed them.
	var key := "%s@%dx%d|%d|%s|%s" % [GameState.world_id(), int(size.x), int(size.y),
		locations.size(), ",".join(PackedStringArray(seen)), _focus]
	if _label_key == key:
		return
	_label_key = key
	_label_at.clear()
	var taken: Array[Rect2] = []
	for furniture in [_legend_rect(font), _cartouche_rect(font)]:
		if furniture.size.x > 0.0:
			taken.append(furniture.grow(4.0))
	# REGION BANNERS ARE RESERVED BEFORE ANY PLACE NAME IS SET. They were drawn by
	# a separate pass the solver never saw, so a place name could be placed
	# squarely on top of one. On Saltmarsh the region is named after its chief
	# town — normal, and the banner is not redundant, since Gallows Quay the
	# region also holds The Leaning Lantern — and "Gallows Quay" the place sat
	# across "GALLOWS QUAY" the region, reading as a typo.
	for rg in _visible_regions():
		taken.append(_region_rect(font, str(rg["name"]), rg["at"]).grow(3.0))
	for l0 in locations:
		if l0 is Dictionary and _state_of(str(l0.get("name", ""))) != UNKNOWN and _in_focus(l0):
			var room := 5.3 * _mark_scale()
			taken.append(Rect2(_pos_of(l0) - Vector2(room, room), Vector2(room, room) * 2.0))
	for l in locations:
		if not (l is Dictionary):
			continue
		var nm := str(l.get("name", ""))
		if nm == "" or _state_of(nm) == UNKNOWN or not _in_focus(l):
			continue
		var p := _pos_of(l)
		var sz := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_CENTER, -1, 14)
		var best := p + Vector2(-sz.x / 2.0, -14.0)
		# LEAST-BAD, NOT FIRST-CLEAR-OR-DEFAULT. Same fix the town tier needed:
		# score every candidate by the area it actually overlaps plus a small
		# pull toward the pin, and keep the cheapest. A crowded chart degrades
		# instead of stacking a name on whatever sat at the default.
		var best_cost := INF
		for dist in ([24.0, 32.0, 44.0] if _is_land() else [16.0, 26.0, 38.0]):
			for dir in LABEL_TRIES:
				var c := p + Vector2(dir.x * (sz.x * 0.5 + 8.0), dir.y * dist)
				var r := Rect2(c - Vector2(sz.x / 2.0, sz.y * 0.8), sz + Vector2(6, 4))
				var cost: float = float(dist) * 0.4
				for t in taken:
					var hit := r.intersection(t)
					cost += hit.size.x * hit.size.y
				if cost < best_cost:
					best_cost = cost
					best = c + Vector2(-sz.x / 2.0, 0)
			if best_cost <= dist * 0.4 + 0.01:
				break
		taken.append(Rect2(best - Vector2(0, sz.y * 0.8), sz + Vector2(6, 4)))
		_label_at[nm] = best


## Lettering set INTO the sheet — a halo in the paper's own colour, the way an
## engraver leaves a gap round a word so the hatching does not run through it.
func _label(font: Font, nm: String, fallback: Vector2, sz: int, strength: float) -> void:
	if nm == "":
		return
	var at: Vector2 = _label_at.get(nm, fallback)
	if _is_city():
		# A SIGN, not lettering on paper: dark plate, light text.
		var sz2 := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, sz)
		var box := Rect2(at - Vector2(6, sz2.y * 0.78), sz2 + Vector2(12, 1))
		draw_rect(box, Color(0.02, 0.03, 0.06, 0.88))
		draw_rect(Rect2(box.position, Vector2(2.5, box.size.y)), Color(_ink(), strength))
		draw_string(font, at, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(0.90, 0.97, 1.0, strength))
		return
	MapInk.draw_label(self, font, at, nm, sz, _ink(), _paper_tone(), strength)


## Ink glyphs, drawn the way a pen would: an outline and one shaded face. Every
## one is built from lines rather than a texture, so they stay crisp at any zoom
## — the same reason the coastline is a shader stroke.
## THE CHART IS PAPER NOW, so everything drawn on it is ink. The pins, names and
## legend were coloured for a dark panel — pale ink on a dark ground — and on
## parchment that is a light-on-light map nobody can read. One place to ask, so
## the glyphs, the lettering and the key cannot drift apart.
func _ink() -> Color:
	return WorldTerrain.for_world(GameState.world_id()).ink_colour()


func _draw_glyphs() -> void:
	var ink := _ink()
	for gl in _glyphs:
		var p: Vector2 = Vector2(gl["p"].x / 100.0 * size.x, gl["p"].y / 100.0 * size.y)
		var sc: float = float(gl["s"])
		match str(gl["kind"]):
			"peak":
				var w := 7.0 * sc
				var hgt := 8.5 * sc
				var a := p + Vector2(-w, 0)
				var b := p + Vector2(0, -hgt)
				var c2 := p + Vector2(w, 0)
				# The shaded face first, then the outline over it — which is how
				# an engraver builds a mountain and why it reads as solid.
				draw_colored_polygon(PackedVector2Array([a, b, p + Vector2(0, 0)]),
					Color(ink, 0.28))
				draw_polyline(PackedVector2Array([a, b, c2]), Color(ink, 0.9), 1.6, true)
			"hill":
				var w2 := 5.0 * sc
				draw_arc(p + Vector2(0, w2 * 0.4), w2, PI, TAU, 12, Color(ink, 0.7), 1.4, true)
			"tree":
				# A CROWN AND A TRUNK, not a bubble. At 3 px with a ring round it
				# a tree reads as a dot, and a plain covered in dots reads as
				# speckle rather than woodland — the shape has to say "tree" at
				# the size it is actually drawn.
				var r := 4.6 * sc
				var crown := p + Vector2(0, -r * 0.55)
				draw_line(p + Vector2(0, r * 0.75), crown, Color(ink, 0.72), 1.3, true)
				var lobes := PackedVector2Array()
				for li in 9:
					var a2 := float(li) / 9.0 * TAU
					var rr := r * (0.78 + 0.30 * float((li % 3)) / 2.0)
					lobes.append(crown + Vector2(cos(a2), sin(a2) * 0.86) * rr)
				draw_colored_polygon(lobes, Color(ink, 0.22))
				lobes.append(lobes[0])
				draw_polyline(lobes, Color(ink, 0.80), 1.25, true)
			"block":
				var bw := 4.4 * sc
				var bh := 3.0 * sc
				draw_rect(Rect2(p - Vector2(bw, bh) * 0.5, Vector2(bw, bh)), Color(ink, 0.22))
				draw_rect(Rect2(p - Vector2(bw, bh) * 0.5, Vector2(bw, bh)), Color(ink, 0.75), false, 1.2)


## Furniture goes in the OPEN WATER, and only where the water is genuinely open:
## a ship drawn in a bay two cells from shore reads as a wreck, and a rose over a
## coastline is a mistake. Scored by how far each candidate is from any land, so
## the deep gets the ornament and the shallows are left alone.
func _ensure_ornament() -> void:
	if not _ornament.is_empty() and _glyph_key == "%s@%dx%d" % [
			GameState.world_id(), int(size.x), int(size.y)]:
		return
	_ornament.clear()
	var g := WorldTerrain.for_world(GameState.world_id())
	var open: Array = []
	for cy in range(3, WorldTerrain.H - 3, 3):
		for cx in range(3, WorldTerrain.W - 3, 3):
			var c := Vector2i(cx, cy)
			if not g.is_water(c):
				continue
			# NINE, NOT 99. This was a sentinel, and the sentinel leaked: when a
			# cell is clear of land all the way out to the loop's limit the value
			# survives untouched, and it is then used as a SCALE — 1.0 + 99*0.06
			# gave a compass rose of radius 208 px instead of 44, a pale disc a
			# third of the sheet wide sitting on top of the legend. A sentinel and
			# a measurement must never share a variable; the loop bound is a real
			# answer ("clear at least this far"), so there is nothing to leak.
			var clear := 9
			for rr in range(1, 9):
				var hit := false
				for a in 8:
					var ang := float(a) / 8.0 * TAU
					var n := c + Vector2i(int(round(cos(ang) * float(rr))), int(round(sin(ang) * float(rr))))
					if not g.in_bounds(n) or not g.is_water(n):
						hit = true
						break
				if hit:
					clear = rr
					break
			if clear >= 3:
				open.append({"c": c, "room": clear})
	if open.is_empty():
		return
	open.sort_custom(func(a, b): return int(a["room"]) > int(b["room"]))
	# Spread them: the three best cells are usually neighbours in one basin, and
	# a rose with two ships stacked on it is worse than no ornament at all.
	var want := ["rose", "ship", "beast", "ship"]
	var placed: Array[Vector2] = []
	for cand in open:
		if _ornament.size() >= want.size():
			break
		var at: Vector2 = g.pct_of(cand["c"])
		var far := true
		for q in placed:
			if q.distance_to(at) < 26.0:
				far = false
				break
		if not far:
			continue
		placed.append(at)
		_ornament.append({"p": at, "kind": want[_ornament.size()],
			"s": 1.0 + float(int(cand["room"])) * 0.06})


func _draw_ornament() -> void:
	var ink := _ink()
	var paper := _paper_tone()
	for o in _ornament:
		var p: Vector2 = Vector2(o["p"].x / 100.0 * size.x, o["p"].y / 100.0 * size.y)
		var sc: float = float(o["s"])
		match str(o["kind"]):
			"rose":
				MapInk.draw_rose(self, p, 30.0 * sc, ink, paper)
			"ship":
				MapInk.draw_ship(self, p, 12.0 * sc, ink, paper)
			"beast":
				MapInk.draw_beast(self, p, 14.0 * sc, ink)


func _cell_of(p: Vector2) -> Vector2i:
	return WorldTerrain.for_world(GameState.world_id()).cell_of(Vector2(
		p.x / maxf(size.x, 1.0) * 100.0, p.y / maxf(size.y, 1.0) * 100.0))


## Chaikin: two passes turn an A* staircase into something drawn by a hand that
## was following a valley. Endpoints are pinned so the road still meets its pins.
func _smooth(pts: PackedVector2Array) -> PackedVector2Array:
	for _pass in 2:
		if pts.size() < 3:
			return pts
		var out := PackedVector2Array([pts[0]])
		for i in range(pts.size() - 1):
			out.append(pts[i].lerp(pts[i + 1], 0.25))
			out.append(pts[i].lerp(pts[i + 1], 0.75))
		out.append(pts[pts.size() - 1])
		pts = out
	return _wander(pts)


## THE HAND, not the ruler. Chaikin rounds a staircase, but it leaves a straight
## run straight — and over flat ground A* returns long straight runs because they
## are genuinely cheapest. Saltmarsh drew a dead horizontal line across half the
## sheet: 65 % of its route points continued in exactly the same direction as the
## one before.
##
## The cost field was the wrong place to fix that and a +/-12 % jitter there did
## nothing measurable (see `WorldTerrain.route_cost`). The route is the
## topological answer — which way the road goes — and this is the drawing of it,
## the same distinction the coastline already makes. Displaced PERPENDICULAR to
## travel by a low-frequency wave, so the line breathes instead of wobbling, and
## pinned at both ends so it still meets its pins.
##
## Amplitude is 2.4 terrain cells. The first attempt used 0.6 and was invisible —
## eight pixels of sway across eight hundred, which is a change that moves no
## pixel and would have been worth deleting rather than keeping behind a comment.
##
## What makes that amplitude safe is an EASED PER-POINT LIMIT.
##
## Two wrong shapes came first and both are worth the four lines it takes to say
## so. Reverting just the offending point left a visible kink — one point back on
## the route between two neighbours that had moved. Halving the amplitude for the
## whole route and retrying then made it worse: the Sunken Fort road runs along a
## shoreline for one stretch of its length, so that stretch vetoed the sway of
## the entire continent crossing and the road came back a ruler, printing
## "WANDER GAVE UP n=264" while the short route swayed happily at amp 16.
##
## So: mark each point 1 where the full displacement stays on its own ground and
## 0 where it does not, BLUR that mark along the route, and scale by it. The road
## leans where it has room and eases back to the surveyed line as the coast comes
## up — which is what a road does, and the blur is what makes it ease rather than
## step.
func _wet(ground: WorldTerrain, p: Vector2) -> bool:
	return ground.is_water(ground.cell_of(Vector2(
		p.x / maxf(size.x, 1.0) * 100.0, p.y / maxf(size.y, 1.0) * 100.0)))


func _wander(pts: PackedVector2Array) -> PackedVector2Array:
	var n := pts.size()
	if n < 8:
		return pts
	var ground := WorldTerrain.for_world(GameState.world_id())
	var amp: float = 2.4 * size.x / float(WorldTerrain.W)
	var ph := float(absi(hash(Vector2i(int(pts[0].x), int(pts[0].y)))) % 1000) * 0.0063
	var off := PackedVector2Array()
	var room := PackedFloat32Array()
	off.resize(n)
	room.resize(n)
	for i in n:
		var t := float(i) / float(n - 1)
		var d := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var w := sin(t * PI * 2.4 + ph) * 0.7 + sin(t * PI * 5.1 + ph * 1.7) * 0.3
		# Zero at both ends, so the pins are untouched.
		off[i] = d.orthogonal() * w * amp * sin(t * PI)
		# AGAINST THE POINT'S OWN GROUND, not against water outright: a coastal
		# route has points sitting ON the boundary and `cell_of` rounds them into
		# the sea, so an absolute test is unsatisfiable and vetoes everything.
		room[i] = 0.0 if (_wet(ground, pts[i] + off[i]) and not _wet(ground, pts[i])) else 1.0
	for _pass in 4:
		var blur := room.duplicate()
		for i in range(1, n - 1):
			blur[i] = (room[i - 1] + room[i] * 2.0 + room[i + 1]) * 0.25
		room = blur
	var out := PackedVector2Array()
	for i in n:
		out.append(pts[i] + off[i] * room[i])
	return out


## The line a road actually takes. Cached, because _draw runs every frame.
func _route(a: Vector2, b: Vector2) -> PackedVector2Array:
	if _is_city():
		return MapCity.expressway(a, b)
	_ensure_land()
	var key := "%d,%d|%d,%d" % [int(a.x), int(a.y), int(b.x), int(b.y)]
	if _routes.has(key):
		return _routes[key]
	var line := PackedVector2Array([a, b])
	if _land != null:
		var path := _land.get_point_path(_cell_of(a), _cell_of(b))
		if path.size() >= 2:
			# The grid gives cell centres; the road must meet the pins exactly.
			path[0] = a
			path[path.size() - 1] = b
			line = _smooth(path)
	_routes[key] = line
	return line


## A ROAD IS DRAWN TWICE: a dark casing, then the road on it.
##
## Roads were a single thin line, which was legible over the old flat colour ramp
## and became nearly invisible the moment the chart grew hillshading, contours and
## texture — the terrain detail simply out-shouted them. This is the standard
## cartographic answer and the reason printed maps have used it for a century: a
## casing separates the line from whatever it crosses, so the road stays readable
## over snow, over forest and over open water alike without having to be brighter
## than everything around it.
## The paper's own tone, for haloes and casings — asked of the terrain so it is
## the same sheet the shader is painting.
func _paper_tone() -> Color:
	var fam := WorldSkin.family_for_id(GameState.world_id())
	var pap: Dictionary = WorldTerrain.PAPER.get(fam, WorldTerrain.PAPER["fantasy"])
	return Color(str(pap["paper"]))


func _draw_path(pts: PackedVector2Array, col: Color, w: float) -> void:
	if pts.size() < 2:
		return
	if _is_city():
		# AN EXPRESSWAY ON STILTS: its shadow on the streets, a dark deck, a lit
		# line, and traffic going both ways.
		draw_set_transform(_camera.cam + Vector2(0, 6) * _camera.zoom, 0.0, Vector2(_camera.zoom, _camera.zoom))
		draw_polyline(pts, Color(0, 0, 0, 0.55), 9.0, true)
		draw_set_transform(_camera.cam, 0.0, Vector2(_camera.zoom, _camera.zoom))
		draw_polyline(pts, Color("1c2740"), 8.0, true)
		draw_polyline(pts, col, w, true)
		if not Ui.reduce_motion:
			for i in 6:
				var t := fposmod(float(i) / 6.0 + _phase * (0.02 if i % 2 == 0 else -0.02), 1.0)
				draw_circle(_along(pts, t), 1.9, Color("fff2d0") if i % 2 == 0 else Color("ff5a4a"))
		return
	# The casing is the PAPER on parchment, not a dark outline: a road is a line
	# scratched through the hatching, and the gap round it is what separates it.
	draw_polyline(pts, Color(_paper_tone(), col.a * 0.9), w + 2.4, true)
	draw_polyline(pts, col, w, true)


## A point a fraction `t` ALONG a road, measured by length rather than by index.
## Indexing would bunch the walking dots wherever Chaikin left dense points —
## which is exactly at the bends, the places the eye is already watching.
func _along(pts: PackedVector2Array, t: float) -> Vector2:
	if pts.size() < 2:
		return pts[0] if pts.size() == 1 else Vector2.ZERO
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	var want := clampf(t, 0.0, 1.0) * total
	var run := 0.0
	for i in range(pts.size() - 1):
		var seg := pts[i].distance_to(pts[i + 1])
		if run + seg >= want:
			return pts[i].lerp(pts[i + 1], 0.0 if seg <= 0.001 else (want - run) / seg)
		run += seg
	return pts[pts.size() - 1]


## Where a region's name sits: the mean of its KNOWN places, so the label lands
## on the land it describes rather than on a stored coordinate that fog may have
## made meaningless. A region with nothing known yet is not drawn at all.
func _region_anchor(rname: String) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for l in locations:
		if not (l is Dictionary) or str(l.get("region", "")).nocasecmp_to(rname) != 0:
			continue
		if not _known(str(l.get("name", ""))):
			continue
		sum += _pos_of(l)
		n += 1
	if n == 0:
		return Vector2.INF
	if _city_label_at.has(rname) and (_is_city() or _is_land()):
		return _city_label_at[rname]
	# Dropped below the cluster: place names draw ABOVE their pins, and a region
	# with a single known place would otherwise print straight through it. The
	# offset lives here rather than in the drawing so hit-testing and painting
	# cannot drift apart — the click must land where the word is.
	return sum / float(n) + Vector2(0, REGION_DROP)


## Regions worth drawing, with where their name goes. Fog-gated like everything
## else: a region you have not set foot in is not announced.
func _visible_regions() -> Array:
	var out: Array = []
	for r in regions:
		if not (r is Dictionary):
			continue
		var nm := str(r.get("name", ""))
		if nm == "":
			continue
		var at := _region_anchor(nm)
		if at != Vector2.INF:
			out.append({"name": nm, "at": at})
	return out


## Is this place inside the focused region? True for everything when the whole
## realm is in view, so callers need no second branch.
func _in_focus(l: Dictionary) -> bool:
	return _focus == "" or str(l.get("region", "")).nocasecmp_to(_focus) == 0


func _gui_input(event: InputEvent) -> void:
	if _camera.handle(event, self):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if _camera.drag_moved:
			return
		# A place wins over a region: the pin is the smaller, more specific
		# target, and travelling is what the player came here to do.
		if _hover >= 0:
			var nm := str(locations[_hover].get("name", ""))
			if nm != here:
				travel_requested.emit(nm)
			else:
				enter_requested.emit(nm)   # AT-5: step inside where you stand
			return
		var vis := _visible_regions()
		if _region_hover >= 0 and _region_hover < vis.size():
			var rn := str(vis[_region_hover]["name"])
			_focus = "" if _focus == rn else rn   # clicking the focused one steps back out
			Sfx.ui("page")
			queue_redraw()
		elif _focus != "":
			_focus = ""                            # empty paper is the way back to the realm
			Sfx.ui("page")
			queue_redraw()
	elif event is InputEventMouseMotion:
		var mp := _camera.to_map(event.position)
		var prev := _hover
		var prev_r := _region_hover
		_hover = -1
		for i in locations.size():
			if _pos_of(locations[i]).distance_to(mp) < 22.0 / _camera.zoom:
				_hover = i
		_region_hover = -1
		if _hover < 0:
			var vis2 := _visible_regions()
			for i in vis2.size():
				if Vector2(vis2[i]["at"]).distance_to(mp) < 46.0 / _camera.zoom:
					_region_hover = i
		if _hover != prev or _region_hover != prev_r:
			queue_redraw()


func _draw() -> void:
	draw_set_transform(_camera.cam, 0.0, Vector2(_camera.zoom, _camera.zoom))
	# The paper: parchment chart preferred, key art as the fallback land.
	# R6 BUG-12 — this asked the art CACHE, which for a shipped world holds the
	# last environment plate painted, so the Atlas drew its location pins over a
	# photograph of a tavern fireplace. The compiler knows where the real
	# overhead plates live.
	# The paper itself is `_paper`, a shader behind this node — see _sync_paper.
	# What is DRAWN on the land goes here, under the roads and pins.
	if not _is_city():
		_ensure_glyphs()
		_ensure_ornament()
		if not _is_land():
			_draw_glyphs()
		_draw_ornament()
	# Cloud shadows drift across the land.
	if not Ui.reduce_motion:
		for spec in [[0.13, 90.0, 0.31, 260.0], [0.61, -60.0, 0.72, 340.0]]:
			var cx := fposmod(size.x * float(spec[0]) + _phase * float(spec[1]), size.x + 400.0) - 200.0
			var cs := float(spec[3])
			draw_texture_rect(Ui.glow_tex(), Rect2(Vector2(cx, size.y * float(spec[2]) - cs / 2.0), Vector2(cs, cs)),
				false, Color(0, 0, 0.02, 0.10))
	# THE SERIF THAT WAS HERE ALL ALONG. `Ui.display` is a FontVariation over
	# `Ui.serif` (Palatino Linotype / Book Antiqua / Georgia) with glyph spacing
	# already set — built for titles, and exactly what a chart wants. I filed a
	# backlog row claiming this project had no serif face; it was wrong, because
	# I grepped for font FILES and the theme uses a SystemFont, which ships
	# nothing and falls back gracefully.
	var font: Font = Ui.display
	# Laid out before anything is lettered: the solver has to see every name that
	# will be drawn before it can place the first one.
	_solve_labels(font)
	var here_p := Vector2.ZERO
	for l in locations:
		if l is Dictionary and str(l.get("name", "")) == here:
			here_p = _pos_of(l)
	# The hovered road: a dashed line walking from here toward the choice.
	if _hover >= 0 and here_p != Vector2.ZERO:
		var target := _pos_of(locations[_hover])
		if target.distance_to(here_p) > 8.0:
			# The walking dots follow the ROAD now. They used to arc over a
			# straight chord, which drew a route no traveller could take and
			# disagreed with the road already painted underneath them.
			var road := _route(here_p, target)
			var steps := int(target.distance_to(here_p) / 14.0) + 2
			var walk := fmod(_phase * 0.8, 1.0)
			for i in steps:
				var t := (float(i) + walk) / float(steps)
				if t > 1.0:
					continue
				var p := _along(road, t)
				draw_circle(p, 1.9, Color(_ink(), 0.8 * (1.0 - t * 0.3)))
	_draw_roads()
	_draw_regions(font)
	for i in locations.size():
		var l: Dictionary = locations[i]
		if not (l is Dictionary):
			continue
		# AT-3 — outside the focused region, a place stays on the paper but
		# steps back. Hiding it would be a different claim ("there is nothing
		# there"); this one is "not what you are looking at".
		if not _in_focus(l):
			var dp := _pos_of(l)
			draw_circle(dp, 2.5, Color(Ui.c("ink_dim"), 0.35))
			continue
		var p := _pos_of(l)
		var nm := str(l.get("name", ""))
		var is_here := nm == here
		var state := _state_of(nm)
		if state == UNKNOWN:
			# NOTHING. This drew a glow and a question mark, and a "?" is a
			# promise — it says "there is a thing here, go and get it", which
			# turns a chart into a checklist.
			#
			# The reason to drop it is stronger than taste. A point-crawl has no
			# surface to sweep: a place either has a pin or it does not, so the
			# reveal-the-whole-map busywork that fog is criticised for CANNOT
			# occur here. Drawing "?" clouds would import a failure mode this
			# design is immune to by construction. An empty edge of paper is a
			# better invitation than a row of question marks — and never add a
			# "map revealed" percentage for the same reason.
			continue
		var kind_s := str(l.get("kind", ""))
		var col: Color = Ui.c(kind_color(kind_s))
		var pulse := (0.5 + 0.5 * sin(_phase * 2.2)) if not Ui.reduce_motion else 0.5
		# Quest pull: the destination beats gold on the paper.
		if _questward(nm) and not is_here:
			draw_texture_rect(Ui.glow_tex(), Rect2(p - Vector2(30, 30), Vector2(60, 60)), false, Color(Ui.c("gold"), 0.16 + 0.14 * pulse))
			var star := "✦"
			var ss := font.get_string_size(star, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
			draw_string(font, p + Vector2(-ss.x / 2.0, -16), star, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(_ink(), 0.75 + 0.25 * pulse))
		# HEARD OF: THE SHAPE, NOT THE SUBSTANCE.
		#
		# Hollow, unlit, and no trade badge — you know the place is out there and
		# roughly where, which is what a rumour gives you. Whether anyone keeps a
		# counter is something you learn by arriving.
		#
		# Hollow-vs-filled and NOT a hue difference, deliberately: the state has
		# to survive colour-blindness and a dimmed screen, which is the same rule
		# KIND_MARK already follows for the seven kinds.
		if state == HEARD:
			_draw_mark(p, kind_s, Color(col, 0.30), 4.0 if i == _hover else 3.0)
			draw_arc(p, 11.0, 0, TAU, 24, Color(_ink(), 0.40 if i == _hover else 0.26), 1.1)
			_label(font, nm, p + Vector2(-font.get_string_size(nm, HORIZONTAL_ALIGNMENT_CENTER, -1, 13).x / 2.0, -13),
				13, 0.72 if i == _hover else 0.52)
			continue
		# The lamp of a visited place.

		_draw_mark(p, kind_s, Color(col, 0.95), 7.0 if i == _hover else 5.0)
		# AT-7 — WHO TRADES. A place carries a `shop` string and the Atlas never
		# once read it: "shop" appeared here only as a KIND, so a settlement or a
		# tavern with a keeper behind a counter looked exactly like one without,
		# and the only way to find out was to walk there. `merchant_window` has
		# matched this field against `here` all along; the map simply never asked.
		#
		# A BADGE, not a colour or a shape. Both of those already carry `kind`,
		# and trade is orthogonal to kind — overloading either would have broken
		# the seven-kinds rule that KIND_MARK exists to keep.
		if str(l.get("shop", "")) != "":
			_draw_trade(p)   # visited only — the HEARD branch returned above

		if is_here:
			var breathe := (2.0 * sin(_phase * 1.6)) if not Ui.reduce_motion else 0.0
			# YOU ARE HERE, in ink. This was `gold_soft`, a colour from the dark
			# panel the chart used to be — measured on parchment at 1.05-1.23:1 on
			# five of six worlds, so the one mark that answers "where am I" was
			# the least visible thing on the sheet.
			draw_arc(p, (21.0 if _is_land() else 13.0) + breathe, 0, TAU, 28, Color(_ink(), 0.9), 2.2, true)
		_label(font, nm, p + Vector2(-font.get_string_size(nm, HORIZONTAL_ALIGNMENT_CENTER, -1, 14).x / 2.0, -14),
			14, 1.0 if (i == _hover or is_here) else 0.85)
	# THE FRAME AND THE KEY SIT ON THE SHEET, NOT ON THE MAP. Outside the camera
	# transform, so they stay put while the country pans underneath them — a
	# border that scrolls away with the land is a rectangle, not a frame.
	#
	# The compass went the other way: it used to be a hand-rolled four-point star
	# pinned to this corner, and a rose belongs IN the open water with the ships.
	# `MapInk.draw_rose` draws it there now, inside the transform, as furniture.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_cartouche(font)
	MapInk.draw_border(self, Rect2(Vector2.ZERO, size), _ink(), _paper_tone())
	_draw_legend(font)
	if _hover >= 0 and _hover < locations.size() and locations[_hover] is Dictionary:
		_draw_place_card(font, locations[_hover])


const CARD_LINES := 7   # a city's nine trades fit; at 4 the list stopped after a comma


## ── AT-9: WHAT A PLACE IS, WHEN YOU POINT AT IT ──────────────────────────────
##
## This printed `lore.left(80)` as bare text — no name, no kind, nothing about
## what the place offers or what is wrong there, cut off mid-word at eighty
## characters. And it printed it in `gold_soft`, a dark-panel UI colour, which on
## parchment measured 1.05-1.23:1 on five of six worlds: the hover was not merely
## thin, it was invisible everywhere but Neon Spire.
##
## A card now, in SCREEN space so it does not shrink when the map is zoomed out:
## the name, what kind of place it is in this world's own words, whether you have
## been, and — only for somewhere you have been — its lore, what it trades, and
## what trouble is running there. The fog rules are the chart's own: a place you
## have only heard of gives its name and kind and nothing it has not earned.
func _draw_place_card(font: Font, l: Dictionary) -> void:
	var nm := str(l.get("name", ""))
	var state := _state_of(nm)
	if nm == "" or state == UNKNOWN:
		return
	var ink := _ink()
	var paper := _paper_tone()
	var wid := GameState.world_id()
	var kind := str(l.get("kind", ""))
	var kind_label := str(WorldSkin.place_kind(wid, kind).get("label", kind.capitalize()))
	var lines: Array = []                 # [text, size, alpha]
	lines.append([nm, 16, 1.0])
	lines.append(["%s · %s" % [kind_label, "visited" if state == VISITED else "heard of"], 12, 0.7])
	if state == VISITED:
		var lore := str(l.get("lore", "")).strip_edges()
		if lore != "":
			lines.append([lore, 13, 0.92])
		if LocalMap.SETTLED_KINDS.has(kind):
			var lm := LocalMap.for_place(wid, nm, kind)
			var names: Array = []
			for t in lm.trades:
				var tn := str(t["name"]).trim_prefix("The ")
				names.append(tn if tn.contains(str(t["word"])) else "%s (%s)" % [tn, t["word"]])
			if not names.is_empty():
				lines.append(["Trades: " + ", ".join(names), 12, 0.85])
		var tr := GameState.trouble_known(nm)   # a secret is not on the card until uncovered
		if not tr.is_empty() and str(tr.get("what", "")) != "":
			lines.append(["Trouble (%d of %d): %s" % [int(tr.get("filled", 0)),
				int(tr.get("size", 6)), str(tr.get("what", ""))], 12, 0.92])
		# SAY WHAT THE CLICK DOES. Clicking the place you stand in opens it
		# (AT-5); clicking anywhere else sets out for it. A card promising "look
		# inside" on a town three days away would be the map lying.
		lines.append(["click to look inside" if nm == here else "click to set out", 11, 0.55])
	else:
		lines.append(["You have heard of it. The road will teach you the rest.", 12, 0.8])
	var note := GameState.place_note(nm).strip_edges()
	if note != "":
		lines.insert(2, ["Your note: " + note, 13, 0.92])

	var w := 300.0
	var pad := 10.0
	var h := pad
	var heights: Array = []
	for ln in lines:
		var sz := font.get_multiline_string_size(str(ln[0]), HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2.0, int(ln[1]))
		var lh: float = minf(sz.y, float(int(ln[1])) * CARD_LINES * 1.3)
		heights.append(lh)
		h += lh + 3.0
	h += pad - 3.0
	# Beside the pin, in screen space, kept on the sheet.
	var pin := _camera.cam + _pos_of(l) * _camera.zoom
	var at := pin + Vector2(18.0, 12.0)
	if at.x + w > size.x - 16.0:
		at.x = pin.x - w - 18.0
	if at.y + h > size.y - 16.0:
		at.y = size.y - 16.0 - h
	at.x = maxf(at.x, 16.0)
	at.y = maxf(at.y, 16.0)
	var box := Rect2(at, Vector2(w, h))
	draw_rect(box, Color(paper, 0.97))
	draw_rect(box, Color(ink, 0.85), false, 1.4)
	draw_rect(box.grow(-3.0), Color(ink, 0.3), false, 0.8)
	var y := at.y + pad
	for i in lines.size():
		var ln: Array = lines[i]
		var fs := int(ln[1])
		draw_multiline_string(font, Vector2(at.x + pad, y + float(fs)), str(ln[0]),
			HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2.0, fs, CARD_LINES, Color(ink, float(ln[2])))
		y += float(heights[i]) + 3.0


## The coin beside a pin: someone here sells things. Fog-gated with everything
## else by its caller — an undiscovered shop is not advertised.
func _draw_trade(at: Vector2) -> void:
	var c := at + Vector2(8.0, -8.0)
	draw_circle(c, 4.0, Color(Ui.c("night"), 0.92))
	draw_circle(c, 2.8, Ui.c("ember"))
	draw_arc(c, 2.8, 0, TAU, 14, Color(Ui.c("night"), 0.85), 0.9, true)


## AT-1 — THE ROADS A TRAVELLER KNOWS.
##
## A dashed line was drawn only to the place under the cursor, so with the mouse
## anywhere else the chart was pins on paper with nothing joining them. Roads are
## what make a map read as a map.
##
## Drawn as a minimum spanning tree over the places the player has actually SEEN.
## That is the honest network: it invents no topology the world never described,
## it always connects (never a stray island), and it changes as the player learns
## the land. A star from `here` to everywhere would be a lie about how they got
## there; nearest-neighbour alone leaves disconnected pairs.
## AT-2 — NAMED ROADS, over the inferred web.
##
## The spanning tree below stays: it is the honest "these places are near each
## other", and it is all most pairs will ever have. But an inferred edge cannot
## be closed for the winter, and cannot be the reason a journey takes three days
## instead of one. A named road can, so it is drawn heavier and in its own
## state's colour, on top.
##
## Both ends must be KNOWN. A road to a place still under fog would otherwise
## draw a line into blank paper and tell the player something they have not
## earned — the same rule the pins already follow.
func _draw_named_roads() -> void:
	for r in GameState.roads():
		var a := str(r.get("from", ""))
		var b := str(r.get("to", ""))
		if not (_known(a) and _known(b)):
			continue
		var pa := _pos_of_named(a)
		var pb := _pos_of_named(b)
		if pa == Vector2.INF or pb == Vector2.INF:
			continue
		var st := str(r.get("state", Rules.ROAD_DEFAULT))
		var col := Ui.c(str(Rules.road_rule(st)["col"]))
		var line := _route(pa, pb)
		if st == "blocked":
			# A closed road is still a road — draw it, then bar it, so the player
			# can see the way they cannot take. Erasing it would read as "there
			# was never a road here", which is a different fact.
			_draw_dashed_path(line, Color(col, 0.55), 2.2)
			# The bar sits at the road's own midpoint along its length, not at
			# the midpoint of the straight line between the ends — on a road that
			# bends around a bay those are nowhere near each other.
			var m := int(line.size() / 2)
			var mid: Vector2 = line[m]
			var tang: Vector2 = (line[mini(m + 1, line.size() - 1)] - line[maxi(m - 1, 0)])
			var n := (tang.normalized().orthogonal() if tang.length() > 0.01 else Vector2.UP) * 5.0
			draw_line(mid - n, mid + n, Color(col, 0.9), 2.2, true)
		else:
			_draw_path(line, Color(col, 0.75 if st == "dangerous" else 0.5), 2.4)


## Where a place sits, by name — Vector2.INF if the chart does not carry it.
func _pos_of_named(nm: String) -> Vector2:
	for l in locations:
		if l is Dictionary and str(l.get("name", "")).nocasecmp_to(nm) == 0:
			return _pos_of(l)
	return Vector2.INF


## Dashes along a ROUTED road, not a straight one — a closed road bends exactly
## as the open one it replaced did, so the eye reads the same line struck out.
func _draw_dashed_path(pts: PackedVector2Array, col: Color, w: float) -> void:
	var on := true
	var carry := 0.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg := a.distance_to(b)
		if seg <= 0.001:
			continue
		var dir := (b - a) / seg
		var t := 0.0
		while t < seg:
			var run: float = minf((4.0 if on else 3.0) - carry, seg - t)
			if on:
				draw_line(a + dir * t, a + dir * (t + run), col, w, true)
			t += run
			carry += run
			if carry >= (4.0 if on else 3.0):
				on = not on
				carry = 0.0


## The inferred roads: every known place joined to its nearest neighbour.
func _web() -> Array:
	var out: Array = []
	var pts: Array[Vector2] = []
	for l in locations:
		if l is Dictionary and _known(str(l.get("name", ""))):
			pts.append(_pos_of(l))
	if pts.size() < 2:
		return out
	var linked := [0]
	var loose := range(1, pts.size())
	while not loose.is_empty():
		var best_a := -1
		var best_b := -1
		var best_d := INF
		for a in linked:
			for b in loose:
				var d: float = pts[a].distance_squared_to(pts[b])
				if d < best_d:
					best_d = d
					best_a = a
					best_b = b
		if best_b < 0:
			break
		out.append([pts[best_a], pts[best_b]])
		linked.append(best_b)
		loose.erase(best_b)
	return out


## Old ink: a road is quieter than the places it joins, and it goes the way the
## land allows, not the way a ruler would. Quieter than a NAMED road too, which
## is the distinction AT-2 draws, but heavier than the glyphs: a road has to be
## findable across a plain of drawn trees.
func _draw_roads() -> void:
	for pair in _web():
		_draw_path(_route(pair[0], pair[1]), Color(_ink(), 0.8), 2.0)
	# Named roads last, so they sit ON the web rather than under it.
	_draw_named_roads()


## AT-3 — THE REGION NAMES, and the tier they open.
##
## Set wide and small in the cartographic convention for an AREA: a region is
## not a point, so it must not read as one. Drawn UNDER the pins (called before
## them) because it labels the ground they stand on.
##
## Letterspacing is done by hand — Godot's draw_string has no tracking — and it
## is what makes the difference between "a place called The Reach" and "this
## whole stretch of country is The Reach".
## Rendering it found both of this function's bugs. A region anchored on the
## mean of its known places lands ON the pin when it has only one — and the
## worst case is a region and its place sharing a name, so "THE MOURNWOOD" was
## printed straight through "The Mournwood". Place names draw ABOVE their pins,
## so the region name goes below the cluster.
##
## The second was the legend eating the label under it, leaving "…ARCHES" on
## screen looking like a truncation bug. The legend is opaque and fixed, so a
## label whose anchor is inside it is simply not drawn — there is no room for it
## and half a word is worse than none.
const REGION_DROP := 26.0

## Where a region's letterspaced banner actually lies — the SAME measurement the
## drawing uses, so the solver reserves exactly what gets inked.
func _region_rect(font: Font, rname: String, at: Vector2) -> Rect2:
	var wide := 0.0
	for ch in rname.to_upper():
		wide += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, _region_px()).x + _region_px() * 0.26
	return Rect2(Vector2(at.x - wide * 0.5, at.y - 0.7 * _region_px()), Vector2(wide, 1.25 * _region_px()))


## On a map with art under it a region's name is bigger and carries a halo, or
## it is the first thing to be lost.
func _region_px() -> int:
	return 18 if _is_city() or _is_land() else 13


func _draw_regions(font: Font) -> void:
	var vis := _visible_regions()
	var keep := _legend_rect(font).grow(6.0)
	for i in vis.size():
		var rn := str(vis[i]["name"]).to_upper()
		var at: Vector2 = vis[i]["at"]
		if keep.has_point(at):
			continue
		var focused := _focus != "" and str(vis[i]["name"]).nocasecmp_to(_focus) == 0
		var lit: float = 0.95 if focused else (0.75 if i == _region_hover else 0.42)
		var col := Color(_ink(), lit * (1.0 if focused else 0.62))
		var px := _region_px()
		var track := px * 0.26
		var wide := 0.0
		for ch in rn:
			wide += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + track
		if _is_city():
			var d := maxi(_city_names.find(str(vis[i]["name"])), 0) % MapCity.LAMPS.size()
			col = MapCity.LAMPS[d].lerp(Color.WHITE, 0.6)
		elif _is_land():
			col = Color(_ink(), 0.95 if focused or i == _region_hover else 0.78)
		var x := at.x - wide * 0.5
		for ch in rn:
			if px > 13:
				MapInk.draw_label(self, font, Vector2(x, at.y + 6.0), ch, px, col, Color(_paper_tone(), 0.34), col.a)
			else:
				draw_string(font, Vector2(x, at.y + 4.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
			x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + track
		# A hairline under a focused region, so "which one am I in" survives a
		# glance without reading the word.
		if focused:
			draw_line(Vector2(at.x - wide * 0.5, at.y + 9.0), Vector2(at.x + wide * 0.5, at.y + 9.0),
				Color(Ui.c("gold"), 0.5), 1.0, true)


## The title panel. A chart names itself, and it does it in a box drawn ON the
## sheet — which is also the honest place to put the world's name, since the
## dialog title bar above this is chrome and disappears in a screenshot.
##
## Top-left, because that is where the eye starts and where the reference puts
## it, and because the legend already owns bottom-left and the two must not
## fight for the same corner.
func _draw_cartouche(font: Font) -> void:
	var title := WorldSkin.world_name(GameState.world_id()).to_upper()
	if title == "":
		return
	var ink := _ink()
	var paper := _paper_tone()
	# Letterspaced by hand: `draw_string` has no tracking, and a title set solid
	# reads as a label where a chart's name is always opened out.
	var track := 4.2
	var wide := 0.0
	for ch in title:
		wide += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + track
	var pad := 14.0
	var box := Rect2(Vector2(26, 22), Vector2(wide + pad * 2.0, 44))
	draw_rect(box, Color(paper, 0.93))
	draw_rect(box, Color(ink, 0.8), false, 2.2)
	draw_rect(box.grow(-4.0), Color(ink, 0.4), false, 1.0)
	var x := box.position.x + pad
	for ch in title:
		draw_string(font, Vector2(x, box.position.y + 30.0), ch,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(ink, 0.95))
		x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + track


## What the key will list: only the kinds and road states actually ON this
## chart, because a legend explaining a mark the player has never seen is
## furniture, not information.
##
## Split out from the drawing so the region labels can ask where the legend will
## be BEFORE it is painted. One geometry, two readers — computing the rect twice
## is exactly how a legend and the thing dodging it drift apart.
const LEGEND_PAD := 8.0
const LEGEND_ROW := 17.0
const LEGEND_W := 122.0

func _legend_entries() -> Dictionary:
	var kinds: Array[String] = []
	for l in locations:
		if not (l is Dictionary):
			continue
		if fog and not _known(str(l.get("name", ""))):
			continue
		var k := str(l.get("kind", ""))
		if k != "" and KIND_LABEL.has(k) and not kinds.has(k):
			kinds.append(k)
	var road_states: Array[String] = []
	for r in GameState.roads():
		if not (_known(str(r.get("from", ""))) and _known(str(r.get("to", "")))):
			continue
		var st := str(r.get("state", Rules.ROAD_DEFAULT))
		if st != "open" and not road_states.has(st):
			road_states.append(st)
	# Does anything the player KNOWS about actually trade? The legend lists only
	# marks that are on this chart — a key explaining something never seen is
	# furniture — so the badge earns its row the same way a kind does.
	var trades := false
	for l in locations:
		if not (l is Dictionary):
			continue
		# VISITED, not merely heard of — the badge cannot appear for a rumour, so
		# the legend must not offer to explain one. The pins and the key have to
		# agree about which places show a coin or the key is furniture.
		if fog and _state_of(str(l.get("name", ""))) != VISITED:
			continue
		if str(l.get("shop", "")) != "":
			trades = true
	kinds.sort()
	road_states.sort()
	return {"kinds": kinds, "roads": road_states, "trade": trades}


## The cartouche's footprint, so the label solver and the region names dodge it
## the same way they already dodge the key. Two things drawn on the sheet, one
## rule for both.
func _cartouche_rect(font: Font) -> Rect2:
	var title := WorldSkin.world_name(GameState.world_id()).to_upper()
	if title == "":
		return Rect2()
	var wide := 0.0
	for ch in title:
		wide += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 4.2
	return Rect2(Vector2(26, 22), Vector2(wide + 28.0, 44))


func _legend_rect(_font: Font) -> Rect2:
	var e := _legend_entries()
	var rows: int = e["kinds"].size() + e["roads"].size() + (1 if e["trade"] else 0)
	if rows == 0:
		return Rect2()
	var h := LEGEND_PAD * 2.0 + LEGEND_ROW * float(rows)
	return Rect2(Vector2(12, size.y - h - 12), Vector2(LEGEND_W, h))


func _draw_legend(font: Font) -> void:
	var e := _legend_entries()
	var kinds: Array = e["kinds"]
	var road_states: Array = e["roads"]
	if kinds.is_empty() and road_states.is_empty() and not e["trade"]:
		return
	var pad := LEGEND_PAD
	var row := LEGEND_ROW
	var w := LEGEND_W
	var rect := _legend_rect(font)
	var h := rect.size.y
	var at := rect.position
	# A KEY IS PRINTED ON THE SHEET, not floated over it in a dark panel.
	draw_rect(Rect2(at, Vector2(w, h)), Color(_paper_tone(), 0.90))
	draw_rect(Rect2(at, Vector2(w, h)), Color(_ink(), 0.55), false, 1.2)
	for i in kinds.size():
		var k: String = kinds[i]
		var cy := at.y + pad + row * float(i) + row * 0.5
		_draw_mark(Vector2(at.x + pad + 4.0, cy), k, Ui.c(kind_color(k)), 3.4 * 1.5 / _mark_scale())
		draw_string(font, Vector2(at.x + pad + 14.0, cy + 4.0), str(KIND_LABEL[k]),
			HORIZONTAL_ALIGNMENT_LEFT, w - 24.0, 11, Color(_ink(), 0.9))
	for j in road_states.size():
		var st2: String = road_states[j]
		var cy2 := at.y + pad + row * float(kinds.size() + j) + row * 0.5
		var col2 := Ui.c(str(Rules.road_rule(st2)["col"]))
		var x0 := at.x + pad
		if st2 == "blocked":
			_draw_dashed_path(PackedVector2Array([Vector2(x0, cy2), Vector2(x0 + 9.0, cy2)]),
				Color(col2, 0.9), 2.0)
		else:
			draw_line(Vector2(x0, cy2), Vector2(x0 + 9.0, cy2), Color(col2, 0.9), 2.2, true)
		draw_string(font, Vector2(at.x + pad + 14.0, cy2 + 4.0), str(Rules.road_rule(st2)["why"]),
			HORIZONTAL_ALIGNMENT_LEFT, w - 24.0, 11, Color(_ink(), 0.9))
	if e["trade"]:
		# LAST ROW, and drawn with `_draw_trade` — the key is literally a picture
		# of the mark it explains, which is the rule the kind marks already
		# follow. Two drawings of one badge is how a legend starts lying.
		var cyt := at.y + pad + row * float(kinds.size() + road_states.size()) + row * 0.5
		_draw_trade(Vector2(at.x + pad - 4.0, cyt + 8.0))
		draw_string(font, Vector2(at.x + pad + 14.0, cyt + 4.0), "trades here",
			HORIZONTAL_ALIGNMENT_LEFT, w - 24.0, 11, Color(_ink(), 0.9))
	draw_rect(Rect2(Vector2.ZERO, size), Color(Ui.c("border"), 0.9), false, 2.0)