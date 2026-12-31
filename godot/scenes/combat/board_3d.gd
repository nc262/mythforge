extends SubViewport
## The battlefield as a tabletop: real ground, real objects, light and shadow, and
## the miniatures standing on it. `battle_grid.gd` shows this picture and draws the
## words, bars and lines over it; the rules never look in here.
##
## The field stands on a map on a table in a room (`table_room.gd`). The camera leans over
## it and walks round it: `on_page` and `under` are the two ways between a place on the table
## and a place on the page, and everything drawn or clicked goes through them. They are
## plain arithmetic, so they work where there is no picture.

const Hero := preload("res://scenes/combat/hero_figure.gd")
const Props := preload("res://scenes/combat/board_props.gd")
const Room := preload("res://scenes/combat/table_room.gd")
const GROUND := preload("res://scenes/combat/board_ground.gdshader")
const SOLID := preload("res://scenes/combat/board_solid.gdshader")
const GROUND_ART := preload("res://assets3d/battlefield/ground.webp")
const FOV := deg_to_rad(34.0)
const NEAR := deg_to_rad(45.0)      # how steeply it looks down, close by: any steeper and a figure is the top of a head
const FAR := deg_to_rad(29.0)       # ...and from the end of the table, where the room is in the picture
const RISE := 0.42                  # how high one step of ground stands, in squares
const WET := {"deep_water": 1.0, "shallows": 0.6, "bog": 0.45, "ice": 0.35, "shore_edge": 0.15}
const MADE_OF := {"grass": "grass", "grass_wild": "scrub", "dirt": "dirt", "sand": "sand", "snow": "snow", "ice": "snow", "stone_floor": "flagstone",
	"wood_floor": "planks", "cobble": "cobble", "leaf_litter": "leaves", "mud": "mud", "scree": "gravel", "snowdrift": "snow", "undergrowth": "scrub",
	"shallows": "gravel", "rubble": "gravel", "reeds": "scrub", "bog": "mud", "outcrop": "rock", "chasm": "rock", "deep_water": "mud", "thicket": "scrub",
	"stairs": "flagstone", "bridge": "planks", "shore_edge": "sand", "solid": "crypt", "building": "crypt"}      # role -> Props.MATS
## Roles that are a thing in the square, not what the square is made of.
const OBJECTS := ["boulder", "outcrop", "wreck", "crates", "pillar", "statue", "table", "brazier", "firepit", "debris", "chasm"]
const SCULPT := "res://assets3d/sculpts/%s.res"   # named as its painting is: goblin, goblin-cyber
const LEAN := deg_to_rad(-14.0)     # figures lean back a little, to be looked in the face
const FIGURES := 2                  # the light layer only the miniatures are on
const ROCK := {"outcrop": 2, "thicket": 3}   # how far in from the open the rock, or the wood, is still drawn

var cols := 0
var rows := 0

var things := {}                    # "x,y" -> what stands there, in words
var sharp_room := false            # the room is what is being looked at
const ROOM_FOV := deg_to_rad(60)
var fresh := true                  # a new floor, with nothing marked on it yet
var _cam := Camera3D.new()
var _field := Node3D.new()
var _minis := {}                    # id -> Node3D
var _built_for := ""
var _alight: Array = []             # [a light, how bright it is, where it is in its flicker]
var _since := 0.0
var _ground: ShaderMaterial = null
var _solid := ShaderMaterial.new()
var _wood := ShaderMaterial.new()   # the room and the table: photographed stuff
var _glow := StandardMaterial3D.new()


func _init() -> void:
	own_world_3d = true
	msaa_3d = Viewport.MSAA_4X
	# It is drawn once and then looked at, so it can afford the good shadows.
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH, false, 0.5, 2, 50, 300)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_cam.fov = rad_to_deg(FOV)
	_cam.near = 0.5
	_cam.far = 900.0
	_cam.attributes = CameraAttributesPractical.new()
	_cam.attributes.dof_blur_far_enabled = true
	_cam.attributes.dof_blur_amount = 0.06
	add_child(_cam)
	add_child(_field)
	_solid.shader = SOLID
	_solid.set_shader_parameter("mats", GROUND_ART)
	_wood.shader = preload("res://scenes/combat/room_solid.gdshader")
	_wood.set_shader_parameter("mats", GROUND_ART)
	for m in ["diff", "nor", "arm"]:
		_wood.set_shader_parameter(m, load("res://assets3d/room/mats_%s.webp" % m))
	_glow.vertex_color_use_as_albedo = true
	_glow.vertex_color_is_srgb = true
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.albedo_color = Color(1.7, 1.7, 1.7)


# ── The camera ──────────────────────────────────────────────────────────────
var _page := Vector2(1280, 720)
var _eye := Vector3.ZERO            # the place in the middle of the page
var _px := 24.0                     # how many pixels wide a square is there
var _down := NEAR
var _turn := 0.0                    # how far round the table you have walked
var _room: Room = null

func look(page: Vector2, eye: Vector2, px: float, down: float, turn := 0.0, up := 0.0) -> void:
	_page = page
	_eye = Vector3(eye.x, up, eye.y)
	_px = px
	_down = down
	_turn = turn


## How far off something is that is one pixel wide a unit. In the room itself you see more at
## once than over the shoulder of the one who fights.
func focal(page: Vector2) -> float:
	return page.y * 0.5 / tan((ROOM_FOV if sharp_room else FOV) * 0.5)


func _focal() -> float:
	return focal(_page)


## Where a place on the table is on the page.
func on_page(p: Vector3) -> Vector2:
	var v := (p - _eye).rotated(Vector3.UP, -_turn)
	return _page * 0.5 + Vector2(v.x, v.z * sin(_down) - v.y * cos(_down)) * wide(p)


## How many pixels wide a square is there: more, the nearer.
func wide(p: Vector3) -> float:
	var v := (p - _eye).rotated(Vector3.UP, -_turn)
	return _focal() / maxf(1.0, _focal() / _px - v.y * sin(_down) - v.z * cos(_down))


## The place under a point of the page, `high` above the table. Far off when it is the wall.
func under(at: Vector2, high := 0.0) -> Vector3:
	var q := (at - _page * 0.5) / _focal()
	var from := _eye + Vector3(0, sin(_down), cos(_down)).rotated(Vector3.UP, _turn) * _focal() / _px
	var way := Vector3(q.x, -q.y * cos(_down) - sin(_down), q.y * sin(_down) - cos(_down)).rotated(Vector3.UP, _turn)
	return from + way * ((high - from.y) / minf(way.y, -0.01))


func aim(sharp: float) -> void:
	var want := Vector2i((_page * sharp).ceil())
	if want.x < 2 or want.y < 2:
		return
	if size != want:
		size = want
	_cam.rotation = Vector3(-_down, _turn, 0)
	_cam.position = _eye + _cam.basis.z * _focal() / _px
	_cam.force_update_transform()      # or this picture is taken from where it stood before
	if _room != null:
		_room.see(_cam.position)
	# Sharp as far as the field goes; the room behind it is only a room, until you look at it.
	var far := 0.0
	for c in [Vector3.ZERO, Vector3(cols, 0, 0), Vector3(0, 0, rows), Vector3(cols, 0, rows)]:
		far = maxf(far, (c - _cam.position).dot(-_cam.basis.z))
	_cam.attributes.dof_blur_far_enabled = not sharp_room
	_cam.attributes.dof_blur_far_distance = far + 8.0
	_cam.attributes.dof_blur_far_transition = 110.0
	repaint()


## Flames burn and their light shivers, thirty times a second: but never while the
## narrator has the card, or for someone who asked for less movement.
func _process(delta: float) -> void:
	_since += delta
	if _since < 1.0 / 30.0 or _alight.is_empty() or Art.hold or Ui.reduce_motion or not (get_parent() as Control).is_visible_in_tree():
		return
	_since = 0.0
	var t := Time.get_ticks_msec() / 1000.0
	_room.move(t)
	for a in _alight:
		if is_instance_valid(a[0]):
			var s: float = t + a[2]
			a[0].light_energy = a[1] * (1.0 + 0.07 * sin(s * 7.1) + 0.06 * sin(s * 12.7 + 1.0) * sin(s * 2.3) + 0.05 * sin(s * 23.0))
	repaint()


## One new picture.
func repaint() -> void:
	render_target_update_mode = SubViewport.UPDATE_ONCE


# ── The field ───────────────────────────────────────────────────────────────

func build(cells: Dictionary, edges: Dictionary, stencil: String) -> void:
	var world := GameState.world_id()
	var sig := "%s|%d|%d|%d" % [world, cells.hash(), edges.hash(), BattleRoom.sig()]
	if sig == _built_for:
		return
	_built_for = sig
	for n in _field.get_children():
		n.queue_free()
	things.clear()
	fresh = true
	var fam := WorldSkin.family_for_id(world)
	var metal: bool = fam in ["cyber", "space"]
	var p := Props.new(fam)
	var indoors: bool = stencil in ["hall", "cave", "dungeon"]
	cols = Combat.field_size().x
	rows = Combat.field_size().y
	p.lift = func(x: float, y: float) -> float: return top([floori(x), floori(y)])
	_far_in(cells)
	_lay_ground(cells, world, p.look)
	_stand_objects(cells, fam, p, indoors, stencil == "street")
	_fill_solid(cells, fam, p, metal)
	_raise_walls(cells, edges, fam, p, metal)
	_face_ledges(p)
	_cut_sides(p)
	var inst := MeshInstance3D.new()
	inst.mesh = p.mesh()
	for i in inst.mesh.get_surface_count():
		inst.set_surface_override_material(i, _glow if inst.mesh.surface_get_name(i) == "glow" else _solid)
	_field.add_child(inst)
	for m in p.placed:      # one draw per kind of thing, however many of it there are
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = m
		many.instance_count = p.placed[m].size()
		for i in p.placed[m].size():
			many.set_instance_transform(i, p.placed[m][i])
		var mm := MultiMeshInstance3D.new()
		mm.multimesh = many
		_field.add_child(mm)
	_room = Room.new(_field, fam, Vector2(cols, rows), _wood, _glow)
	_light(p, fam, indoors)
	repaint()


## The room with nothing on the map: for whoever is only looking at it.
func furnish(n: Vector2) -> void:
	for c in _field.get_children():
		c.queue_free()
	_built_for = ""
	cols = int(n.x)
	rows = int(n.y)
	sharp_room = true
	_cam.fov = rad_to_deg(ROOM_FOV)
	var fam := WorldSkin.family_for_id(GameState.world_id())
	_room = Room.new(_field, fam, n, _wood, _glow)
	_light(Props.new(fam), fam, true)
	repaint()


## How many squares each piece of rock or wood stands from open ground. Past a
## couple of them there is only the dark.
var _depth := {}

func _far_in(cells: Dictionary) -> void:
	_depth.clear()
	var edge: Array[Vector2i] = []
	for x in cols:
		for y in rows:
			if not str(cells.get("%d,%d" % [x, y], "")) in ["outcrop", "thicket", "solid"]:
				edge.append(Vector2i(x, y))
				_depth[Vector2i(x, y)] = 0
	var i := 0
	while i < edge.size():
		for d in Combat.DIRS:
			var q: Vector2i = edge[i] + d
			if not _depth.has(q) and q.x >= -1 and q.y >= -1 and q.x <= cols and q.y <= rows:
				_depth[q] = int(_depth[edge[i]]) + 1
				edge.append(q)
		i += 1


func _dark(cells: Dictionary, x: int, y: int) -> bool:
	var role := str(cells.get("%d,%d" % [clampi(x, 0, cols - 1), clampi(y, 0, rows - 1)], ""))
	return ROCK.has(role) and int(_depth.get(Vector2i(x, y), 9)) > int(ROCK[role])


func _lay_ground(cells: Dictionary, world: String, look: Dictionary) -> void:
	var w := cols
	var h := rows
	var wet := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var flat := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var fam := WorldSkin.family_for_id(world)
	var steel: bool = fam in ["space", "cyber"]     # decks, not flagstones
	var made := MADE_OF.duplicate()
	if steel:
		made["stone_floor"] = "deck"
	elif str(Combat.data().get("stencil", "")) in ["cave", "dungeon"]:
		made["stone_floor"] = "crypt"
	if fam in ["cyber", "everyday"]:
		made["cobble"] = "asphalt"
	var kinds := Image.create(w, h, false, Image.FORMAT_R8)
	for x in w:
		for y in h:
			var role := "solid" if _dark(cells, x, y) else _under(cells, x, y)
			kinds.set_pixel(x, y, Color8(Props.MATS.find(str(made.get(role, "dirt"))), 0, 0))
			wet.set_pixel(x, y, Color(float(WET.get(role, 0.0)), 1.0 if role == "chasm" else 0.0, 0.0))
			flat.set_pixel(x, y, Color(0.60, 0.66, 0.74) if steel and role == "stone_floor" else Combat.ROLES.get(role, {}).get("tint", Color(0.4, 0.4, 0.4)))
	_ground = ShaderMaterial.new()
	_ground.shader = GROUND
	_ground.set_shader_parameter("mats", GROUND_ART)
	_ground.set_shader_parameter("kinds", ImageTexture.create_from_image(kinds))
	_ground.set_shader_parameter("tint_map", ImageTexture.create_from_image(flat))
	_ground.set_shader_parameter("wet_map", ImageTexture.create_from_image(wet))
	_ground.set_shader_parameter("area", Vector4(0, 0, w, h))
	_ground.set_shader_parameter("field", Vector2(cols, rows))
	_ground.set_shader_parameter("low", 1.0 if Combat._field("high").is_empty() else 0.8)
	_ground.set_shader_parameter("line", Ui.c("gold"))
	_ground.set_shader_parameter("lamp", look["glow"])
	var m := MeshInstance3D.new()
	if Combat._field("high").is_empty():
		var plane := PlaneMesh.new()
		plane.size = Vector2(w, h)
		m.mesh = plane
		m.position = Vector3(w * 0.5, 0, h * 0.5)
	else:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		for x in cols:
			for y in rows:
				var c := corners(x, y)
				for i in [0, 1, 3, 0, 3, 2]:
					st.add_vertex(Vector3(x + i % 2, c[i], y + i / 2))
		m.mesh = st.commit()
	m.mesh.surface_set_material(0, _ground)
	_field.add_child(m)


# ── High ground ─────────────────────────────────────────────────────────────
var _tops := {}                     # Vector2i -> how high the middle of a square stands
var _tops_for: Array = []


## How high the middle of this square stands: half way up, on a slope.
func top(cell: Array) -> float:
	if Combat._field("high").is_empty():
		return 0.0
	var sig: Array = Combat._grid()["sig"]
	if sig != _tops_for:
		_tops_for = sig
		_tops.clear()
	var k := Vector2i(int(cell[0]), int(cell[1]))
	if not _tops.has(k):
		var c := corners(k.x, k.y)
		_tops[k] = (c[0] + c[1] + c[2] + c[3]) * 0.25
	return _tops[k]


func _step(x: int, y: int) -> float:
	var n := Combat.field_size()
	return Combat.level([[clampi(x, 0, n.x - 1), clampi(y, 0, n.y - 1)]]) * RISE


## The height of a square's corners: north-west, north-east, south-west, south-east.
## Squares that meet there meet at one height, unless a ledge parts them.
func corners(x: int, y: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var edg := Combat.edges()
	for at in [[0, 0], [1, 0], [0, 1], [1, 1]]:
		var cx: int = x + at[0]
		var cy: int = y + at[1]
		# The four squares round the corner, clockwise from the north-west, and whether a
		# ledge stands between each and the next.
		var ring := [[cx - 1, cy - 1], [cx, cy - 1], [cx, cy], [cx - 1, cy]]
		var cut := ["%d,%d,W" % [cx, cy - 1], "%d,%d,N" % [cx, cy], "%d,%d,W" % [cx, cy], "%d,%d,N" % [cx - 1, cy]].map(func(k): return str(edg.get(k, "")) == "cliff")
		var me: int = ring.find([x, y])
		var sum := _step(x, y)
		var n := 1
		var i := me
		while n < 4 and not cut[i]:
			i = (i + 1) % 4
			sum += _step(ring[i][0], ring[i][1])
			n += 1
		var j := me
		while n < 4 and not cut[(j + 3) % 4]:
			j = (j + 3) % 4
			sum += _step(ring[j][0], ring[j][1])
			n += 1
		out.append(sum / n)
	return out


## The bare rock of a ledge, wherever two squares do not meet.
func _face_ledges(p: Props) -> void:
	if Combat._field("high").is_empty():
		return
	for key in Combat.edges():
		if str(Combat.edges()[key]) != "cliff":
			continue
		var s := str(key).split(",")
		var x := int(s[0])
		var y := int(s[1])
		var along: bool = s[2] == "N"
		var mine := corners(x, y)
		var other := corners(x, y - 1) if along else corners(x - 1, y)
		var a := Vector3(x, 0, y)
		var b := Vector3(x + 1, 0, y) if along else Vector3(x, 0, y + 1)
		var ups := [mine[0], mine[1], other[2], other[3]] if along else [mine[0], mine[2], other[1], other[3]]
		p.ledge(a, b, ups[0], ups[1], ups[2], ups[3], Vector3(0, 0, 1) if along else Vector3(1, 0, 0))


## The ground beneath whatever stands here: a barrel is a model now, so the painted
## top-down barrel must not lie under it.
func _under(cells: Dictionary, x: int, y: int) -> String:
	var plain := func(role: String) -> bool:
		return role != "" and not role in ["thicket", "rubble"] and (role == "chasm" or not role in OBJECTS)
	var own := str(cells.get("%d,%d" % [x, y], ""))
	if plain.call(own):
		return own
	var votes := {}      # what most of its neighbours are, not the first one found
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			var role := str(cells.get("%d,%d" % [x + dx, y + dy], ""))
			if plain.call(role):
				votes[role] = int(votes.get(role, 0)) + (3 if absi(dx) + absi(dy) == 1 else 1)
	var best := "stone_floor" if own == "outcrop" else "dirt"
	for role in votes:
		if int(votes[role]) > int(votes.get(best, 0)):
			best = role
	return best


func _stand_objects(cells: Dictionary, fam: String, p: Props, indoors: bool, homely: bool) -> void:
	var done := {}
	for y in rows:
		for x in cols:
			var k := "%d,%d" % [x, y]
			var role := str(cells.get(k, ""))
			if done.has(k) or _dark(cells, x, y):
				continue
			if role in ["grass", "grass_wild"] and hash(k) % 3 == 0:
				p.at = Transform3D(Basis(), Vector3(x + 0.5, top([x, y]), y + 0.5))
				p.rng.seed = hash(k)
				for i in 5:
					p.blade(Vector3(p.rng.randf_range(-0.45, 0.45), 0, p.rng.randf_range(-0.45, 0.45)), p.rng.randf_range(0.1, 0.22), 0.03, p.look["leaf"].lightened(0.1))
				p.at = Transform3D.IDENTITY
			var what := Props.pick(fam, role, x, y, indoors or (homely and _under(cells, x, y) in ["wood_floor", "stone_floor"]))
			if what == "":
				continue
			# A car or a boat fills the pair of squares the field laid for it.
			var wide := 1
			var next := "%d,%d" % [x + 1, y]
			if role == "wreck" and str(cells.get(next, "")) == "wreck":
				wide = 2
				done[next] = true
				things[next] = Props.WORDS[what]
			things[k] = Props.WORDS[what]
			# Trees and rocks grow where they like, or a wood looks like an orchard.
			var off := Vector2.ZERO
			if role in ["thicket", "outcrop", "undergrowth"]:
				var deep := 0.3 if int(_depth.get(Vector2i(x, y), 0)) > 1 else 0.13
				off = Vector2(hash(k + "a") % 200 / 100.0 - 1.0, hash(k + "b") % 200 / 100.0 - 1.0) * deep
			p.place(what, x + off.x, y + off.y, wide)


## What the place is cut out of: rock round the rooms, houses between the streets.
func _fill_solid(cells: Dictionary, fam: String, p: Props, metal: bool) -> void:
	for y in rows:
		var x := 0
		while x < cols:
			var from := x
			var face := false
			while x < cols and str(cells.get("%d,%d" % [x, y], "")) == "solid" and int(_depth.get(Vector2i(x, y), 9)) <= 2:
				things["%d,%d" % [x, y]] = "Bulkhead" if metal else "Solid rock"
				var here := str(cells.get("%d,%d" % [x, y + 1], "solid")) != "solid"
				if x > from and here != face:
					break
				face = here
				x += 1
			if x > from:
				p.mass(from, y, x - from, face, metal)
			else:
				x += 1
	# Houses: the biggest plain rectangles that fit, none wider than a house is.
	var done := {}
	var flat: bool = fam in ["cyber", "space", "everyday"]
	for y in rows:
		for x in cols:
			var free := func(a: int, b: int) -> bool:
				return not done.has(Vector2i(a, b)) and str(cells.get("%d,%d" % [a, b], "")) == "building"
			if not free.call(x, y):
				continue
			var w := 1
			var most := 3 + absi(hash(Vector2i(x, y))) % 4
			while w < most and free.call(x + w, y):
				w += 1
			var h := 1
			while h < 7 and range(w).all(func(i): return free.call(x + i, y + h)):
				h += 1
			for i in w:
				for j in h:
					done[Vector2i(x + i, y + j)] = true
					things["%d,%d" % [x + i, y + j]] = "Building"
			p.house(Rect2i(x, y, w, h), metal, flat)


## A wall with the outside behind it stands and carries things. One between two rooms
## is cut to waist height, and the near one lower still, or it would hide who is there.
func _raise_walls(cells: Dictionary, edges: Dictionary, fam: String, p: Props, metal: bool) -> void:
	var hang: Array = Props.HANG.get(fam, [])
	var inside := func(x: int, y: int) -> bool:
		return cells.has("%d,%d" % [x, y]) and _under(cells, x, y) in ["wood_floor", "stone_floor"]
	for key in edges:
		if str(edges[key]) == "cliff" and not Combat._field("high").is_empty():
			continue      # `_face_ledges` builds those
		var s := str(key).split(",")
		var x := int(s[0])
		var y := int(s[1])
		var along: bool = s[2] == "N"
		var here: bool = inside.call(x, y)
		var past: bool = inside.call(x, y - 1) if along else inside.call(x - 1, y)
		var h := 0.5
		if along and here and not past:
			h = 1.3
			if not hang.is_empty() and str(edges[key]) == "wall" and x % 2 == 0:
				p.put(str(hang[(x / 2) % hang.size()]), Vector3(x + 0.5, 0.42, y + 0.2), 0.8, 0.8)
		elif along and not here:
			h = 0.34
		elif not along and here != past:
			h = 0.8
		p.wall(str(edges[key]), x, y, along, h, metal, Combat.wall_stuff([x, y] if here or not past else ([x, y - 1] if along else [x - 1, y])))


## The field is a slab standing on the map: its cut sides, down to the paper.
func _cut_sides(p: Props) -> void:
	var earth := Props.of(Color("4a3a2c"), "rock")
	for x in cols:
		for y in [0, rows - 1]:
			var c := corners(x, y)
			var s := 0 if y == 0 else 2
			_side(p, Vector3(x, c[s], y + s / 2), Vector3(x + 1, c[s + 1], y + s / 2), earth)
	for y in rows:
		for x in [0, cols - 1]:
			var c := corners(x, y)
			var s := 0 if x == 0 else 1
			_side(p, Vector3(x + s, c[s], y), Vector3(x + s, c[s + 2], y + 1), earth)


func _side(p: Props, a: Vector3, b: Vector3, col: Color) -> void:
	var mid := Vector3(cols * 0.5, 0, rows * 0.5)
	var a0 := Vector3(a.x, -Room.SLAB, a.z)
	var b0 := Vector3(b.x, -Room.SLAB, b.z)
	p.tri(a0, b0, b, col, mid)
	p.tri(a0, b, a, col, mid)


func _light(p: Props, fam: String, indoors: bool) -> void:
	var ti := int(GameState.clock().get("ti", 2))
	var night: bool = ti >= 5 or fam in ["cyber", "horror"]   # neon and dread keep their own hours
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b0a10")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8fa3d6") if night else (Color("c9b49a") if indoors else Color("c3d2e6"))
	env.ambient_light_energy = 0.22 if Ui.rich_light else 0.4      # what the bounced light would have filled
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 2.0
	# Light that comes off one thing and falls on the next: a red rug warms the wall by it.
	env.sdfgi_enabled = Ui.rich_light
	env.sdfgi_use_occlusion = true
	env.sdfgi_min_cell_size = 0.5
	env.sdfgi_cascades = 4
	env.sdfgi_bounce_feedback = 0.45
	env.sdfgi_energy = 2.0
	env.ssil_enabled = Ui.rich_light
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.8
	env.ssr_enabled = Ui.rich_light
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.1
	env.volumetric_fog_enabled = Ui.rich_light      # the haze of a room with a fire in it
	env.volumetric_fog_density = 0.00022
	env.volumetric_fog_albedo = Color("d8c4a4")
	env.volumetric_fog_length = 300.0
	env.volumetric_fog_ambient_inject = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.22
	env.adjustment_saturation = 1.18
	env.ssao_enabled = true
	env.ssao_radius = 0.7
	env.ssao_intensity = 2.4
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_hdr_threshold = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	_field.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -38, 0)
	sun.light_color = Color("a9bcff") if night else (Color("ffd9a8") if indoors or ti in [0, 4] else Color("fff1d8"))
	sun.light_energy = 0.42 if night else (0.5 if indoors else 0.95)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 130.0
	sun.light_cull_mask = ~(Room.ROOM | Room.TABLE)
	sun.shadow_caster_mask = ~Room.ROOM      # the walls are for looking at: they come and go as you walk
	sun.shadow_blur = 1.4
	_field.add_child(sun)
	# The table has the same light, dimmer, so what stands on the field throws its shadow there.
	var over := sun.duplicate() as DirectionalLight3D
	over.light_color = Color("ffc98a")
	over.light_energy = 0.3
	over.light_cull_mask = Room.TABLE
	_field.add_child(over)
	# The miniatures get a lamp of their own, from the reader's side, so a face is
	# never lost to the dark; and a sky to mirror, without which steel is black.
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-28, 24, 0)
	lamp.light_color = Color("ffe9cc")
	lamp.light_energy = 0.34
	lamp.light_cull_mask = FIGURES
	_field.add_child(lamp)
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_alight.clear()
	for l in _room.lights:
		var o := OmniLight3D.new()
		o.position = l[0]
		o.light_color = (l[1] as Color).lerp(Color.WHITE, 0.42)      # what a flame does to a room is less red than it is: eyes get used to it
		o.omni_range = l[3]
		o.omni_attenuation = 1.1
		o.light_energy = l[2]
		o.shadow_enabled = l[4] and Ui.rich_light
		o.shadow_blur = 2.2
		if l[3] > 100.0:      # far off, a shadow this coarse falls on what casts it
			o.shadow_bias = 0.6
			o.shadow_normal_bias = 6.0
		o.light_size = 0.5
		o.light_specular = 0.35
		o.light_volumetric_fog_energy = 1.0
		_field.add_child(o)
		_alight.append([o, l[2], _alight.size() * 7.3])
	for m in _room.moons:
		_field.add_child(m)
	var n := 0
	for l in p.lights:
		if n >= 48:
			break
		var o := OmniLight3D.new()
		o.position = l[0]
		o.light_color = l[1]
		o.omni_range = float(l[2])
		o.light_energy = 1.5 if night or indoors else 0.5
		o.shadow_enabled = n < 2
		_field.add_child(o)
		n += 1


# ── What the player is being asked about ────────────────────────────────────

## Tint the squares the hero can walk to (`cost` from Combat.reachable).
func show_reach(cost: Dictionary, ink: Color, fill: float) -> void:
	if _ground == null:
		return
	var img := Image.create(cols, rows, false, Image.FORMAT_L8)
	for k in cost:
		img.set_pixel(int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1)), Color.WHITE)
	_ground.set_shader_parameter("line", ink)
	_ground.set_shader_parameter("fill", fill)
	_ground.set_shader_parameter("reach", ImageTexture.create_from_image(img))
	repaint()


## Spells that hold their ground: `zones` = [{type, cells}]. Fire burns on its squares,
## spirits stand round in a ring, a swarm hangs in the air.
const SPELL := preload("res://scenes/combat/board_spell.gdshader")
const ZONE_INK := {"fire": Color(0.95, 0.3, 0.06), "radiant": Color(1.0, 0.86, 0.5), "piercing": Color(0.42, 0.5, 0.12)}
var _zones: Node3D = null

func show_zones(zones: Array) -> void:
	if _zones != null:
		_zones.queue_free()
	_zones = Node3D.new()
	add_child(_zones)
	var img := Image.create(cols, rows, false, Image.FORMAT_RGBA8)
	var p := Props.new("fantasy")
	var cards: Array = []      # [foot, wide, tall, spirit]
	for z in zones:
		var squares: Array = z["cells"].keys().map(func(k): return Vector2i(int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1))))
		squares.sort_custom(func(q, r): return q.y < r.y)      # the far ones first, or they show through the near
		var lamps := 0
		for sq in squares:
			img.set_pixel(sq.x, sq.y, ZONE_INK.get(z["type"], Ui.c("gold")))
			p.rng.seed = hash(sq)
			var at := Vector3(sq.x + 0.5, top([sq.x, sq.y]), sq.y + 0.5)
			var rim := not [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN].all(func(d): return squares.has(sq + d))
			match str(z["type"]):
				"fire":
					if rim:
						cards.append([at + Vector3(p.rng.randf_range(-0.2, 0.2), 0, p.rng.randf_range(-0.2, 0.3)), 0.5, p.rng.randf_range(0.35, 0.6), 0])
						continue
					for i in 2:      # at the back of the square, so whoever is in it is still seen
						cards.append([at + Vector3(-0.2 + i * 0.4, 0, -0.35 + i * 0.2), 1.0, p.rng.randf_range(1.3, 1.9), 0])
					lamps += 1
					if lamps % 3 == 1:
						var o := OmniLight3D.new()
						o.position = at + Vector3(0, 0.8, 0)
						o.light_color = Color("ff8a3a")
						o.omni_range = 4.0
						o.light_energy = 0.8
						_zones.add_child(o)
				"radiant":
					if rim:
						cards.append([at, 0.62, 1.15, 1])
				"piercing":
					p.at = Transform3D(Basis(), at)
					for i in 16:
						p.box(Vector3(p.rng.randf_range(-0.5, 0.5), p.rng.randf_range(0.1, 1.3), p.rng.randf_range(-0.5, 0.5)),
							Vector3(0.05, 0.03, 0.08), Color("23260f") if i % 3 else Color("8f9a3c"), p.rng.randf() * TAU)
	if _ground != null:
		_ground.set_shader_parameter("zone", ImageTexture.create_from_image(img))
	var swarm := MeshInstance3D.new()
	swarm.mesh = p.mesh()
	swarm.material_override = _solid
	_zones.add_child(swarm)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	var quad := QuadMesh.new()
	quad.center_offset = Vector3(0, 0.5, 0)
	quad.material = ShaderMaterial.new()
	quad.material.shader = SPELL
	many.mesh = quad
	many.instance_count = cards.size()
	for i in cards.size():
		many.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _turn) * Basis(Vector3.RIGHT, -NEAR * 0.55).scaled_local(Vector3(cards[i][1], cards[i][2], 1.0)), cards[i][0]))
		many.set_instance_custom_data(i, Color(fposmod(i * 0.618, 1.0), cards[i][3], 0))
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = many
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_zones.add_child(mm)
	repaint()


# ── The miniatures ──────────────────────────────────────────────────────────

## `who` = [{id, name, at: Vector3 (squares), face: radians, span, small, ally, up, now, art}]
func stand(who: Array) -> void:
	var seen := {}
	for w in who:
		var id := str(w["id"])
		seen[id] = true
		var mini: Node3D = _minis.get(id)
		var look := "%s|%s|%s|%s|%s|%s" % [w["art"], w["span"], w["small"], w["ally"], w["up"], w.get("flat", false)] + str(w.get("as", "")) + str(w.has("ghost"))
		if mini == null or str(mini.get_meta("look")) != look:
			if mini != null:
				mini.queue_free()
			mini = _mini(w)
			mini.set_meta("look", look)
			if w.has("ghost"):
				for part in mini.find_children("*", "GeometryInstance3D", true, false):
					part.transparency = 0.6
			_minis[id] = mini
		mini.position = w["at"]
		if mini.has_node("Card"):
			mini.get_node("Card").rotation.y = _turn
		elif bool(w["up"]) and not bool(w.get("flat", false)) and mini.has_node("Figure"):
			mini.get_node("Figure").rotation.x = LEAN * maxf(0.0, cos(_turn))      # only towards whoever it looks at
		mini.get_node("Now").visible = bool(w["now"])
		if mini.has_node("Figure"):
			mini.get_node("Figure/Turn").rotation.y = clampf(float(w["face"]), -0.8, 0.8)   # never a back to the reader
	for id in _minis.keys():
		if not seen.has(id):
			_minis[id].queue_free()
			_minis.erase(id)
	repaint()


func _mini(w: Dictionary) -> Node3D:
	var n := Node3D.new()
	add_child(n)     # first: a doll takes its pose from the tree
	var k := float(w["span"]) * (0.8 if bool(w["small"]) else 1.0)
	var col: Color = Ui.c("gold") if bool(w["ally"]) else Ui.c("danger")
	if not bool(w["up"]):
		col = col.darkened(0.5)
	var base := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.4 * k
	disc.bottom_radius = 0.44 * k
	disc.height = 0.09
	disc.material = _paint(Color("1b1922"), 0.0)
	base.mesh = disc
	base.position.y = 0.045
	n.add_child(base)
	_ring(n, 0.39 * k, 0.45 * k, col, 0.25).position.y = 0.05
	var now := _ring(n, 0.47 * k, 0.54 * k, Ui.c("gold"), 0.8)
	now.position.y = 0.04
	now.name = "Now"
	var figure := _figure(w, n)
	if figure == null:
		_card(w, n, k, col)
		return n
	figure.name = "Figure"
	figure.position.y = 0.09
	figure.rotation.x = LEAN
	if not bool(w["up"]) or bool(w.get("flat", false)):       # knocked over, as a miniature is
		figure.rotation = Vector3(0, 0, PI * 0.5)      # on its side: feet first, it looks as if it sat down
		figure.position = Vector3(0.6, 0.3, 0.1) * k
	for m in figure.find_children("*", "GeometryInstance3D", true, false):
		m.layers = 1 | FIGURES
		if not bool(w["up"]):
			var dim := StandardMaterial3D.new()
			dim.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dim.albedo_color = Color(0.05, 0.03, 0.06, 0.55)
			m.material_overlay = dim
	return n


func _ring(n: Node3D, inner: float, outer: float, ink: Color, own: float) -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = inner
	tor.outer_radius = outer
	tor.material = _paint(ink, own)
	ring.mesh = tor
	n.add_child(ring)
	return ring


## A foe's sculpt, for this world: a neon goblin is not the one from the greenwood.
## Somebody not sculpted yet borrows the figure of the nearest thing to them, before a card.
const LIKE := {"guard-dog": "wolf", "guard-dog-everyday": "wolf", "guard-dog-cyber": "wolf",
	"phase-spider": "giant-spider", "hellhound": "zombie-dog", "demon": "minotaur", "owlbear": "bugbear",
	"werewolf": "gnoll", "wererat": "gnoll", "night-hag": "cultist", "medusa": "cultist", "vampire-spawn": "con-artist",
	"mimic": "slime", "gelatinous-cube": "slime", "frost-giant": "black-ice-cyber", "gutter-drake": "young-dragon",
	"bandit-cyber": "street-thug-cyber", "bandit-everyday": "street-thug-everyday",
	"pickpocket-cyber": "script-kiddie-cyber", "pickpocket-everyday": "stalker-everyday",
	"script-kiddie-everyday": "script-kiddie-cyber", "loan-shark-cyber": "loan-shark-everyday",
	"con-artist-cyber": "con-artist-everyday", "cultist-cyber": "script-kiddie-cyber",
	"soldier-cyber": "corp-assassin-cyber", "soldier-everyday": "street-thug-everyday"}
## People, and what a story calls them: "Weathered Thug" is in no bestiary. They look at
## home in any older world, and a starship's are the neon city's.
const FOLK := {
	"street-thug": "thug|ruffian|bruiser|brute|goon|brawler|mugger|enforcer|henchman|bouncer|drunk",
	"pickpocket": "pickpocket|thief|cutpurse|burglar|smuggler|urchin",
	"con-artist": "swindler|charlatan|gambler",
	"bandit": "bandit|brigand|raider|outlaw|robber|highwayman|marauder|poacher|assassin|pirate",
	"soldier": "guard|guardsman|watchman|soldier|mercenary|sellsword|knight|sentry|constable|sergeant|captain|officer",
	"cultist": "cultist|acolyte|zealot|fanatic"}
## What a world invents has no sculpt of its own, so it takes the nearest body to what it is
## said to be. The earliest word wins: "a rat with a visor like a machine" is a rat.
## Read against the 79 creatures of the first eleven forged worlds.
const SHAPES := {
	"street-thug": "gang (member|leader)|humanoid|human figure|android|scam|con artist|panhandler|thief|individual|motorcyclist|hacker|witch|vampire|medusa|woman|man",
	"security-mech-cyber": "robots?|robotic|mech|exosuit|exoskeleton|machine(ry)?|clockwork|steam-powered|gears?|automaton",
	"stone-golem": "golem|colossus|construct|gargoyle|animated armou?r|stone giant|statues?",
	"scav-drone-cyber": "drones?|hover\\w*",
	"razor-gull": "pigeons?|parakeets?|birds?|gulls?|crows?|ravens?|hawks?|harp(y|ies)|bats?|moths?|swarm-moths?|wings?|flyers?|feathers?",
	"giant-rat": "rats?|rodents?|weasel\\w*|moles?|cats?|badgers?|vermin|toads?|frogs?|turtles?|tortoises?",
	"wolf": "wolf|wolf-like|wolves|hounds?|dogs?|dog-like|jackals?|fox|fur|pack-hunter|pack predator|lions?|bears?|tigers?|panthers?|boars?|horses?|stags?|goats?|bulls?",
	"serpent": "eels?|eel-\\w+|worms?|wormlike|serpent\\w*|snakes?|fish|fish-like|sharks?|coils",
	"horror": "tentac\\w+|tendril\\w*|kraken|squid|abyssal|gelatinous|horrors?",
	"giant-spider": "spiders?|crabs?|scorpions?|insect\\w*|beetles?|bees|mantis|fleas?|flea-like|centipedes?",
	"young-dragon": "dragons?|drakes?|wyverns?|hydra|hydra-like|lizards?|basilisk|crocodile",
	"twig-blight": "treants?|treantlings?|trees?|tree-sap|branch\\w*|branch-like|bark|thorns?|vines?|roots?|fung\\w+|moss|lea(f|ves)|leaf-shrouded",
	"slime": "slime|ooze|jelly|blob|sludge",
	"skeleton": "skelet\\w+|bones?",
	"zombie": "zombies?|husks?|husk-like|corpses?|undead|draugr|mummified",
	"specter": "wraiths?|spect\\w+|ghost\\w*|spirits?|phantoms?|ethereal|wisps?|wispy|shadow\\w*|otherworld\\w*|illusions?"}
## The same body in a city of chrome.
const NEON := {"giant-rat": "chrome-rat-cyber", "wolf": "cyber-hound-cyber", "giant-spider": "stalker-rig-cyber",
	"stone-golem": "security-mech-cyber", "zombie": "chrome-zombie-cyber", "skeleton": "chrome-zombie-cyber", "specter": "net-phantom-cyber"}
static var _shapes := {}
## A borrowed body takes a colour from the same words, so a frost stalker is not the grey wolf.
const TINTS := {"frost\\w*|ice|icy|frozen|glacial|snow\\w*|winter": Color(0.72, 0.92, 1.25),
	"embers?|fire|fiery|flam\\w+|burning|molten|lava": Color(1.3, 0.8, 0.6), "toxic|poison\\w*|venom\\w*|acid\\w*|fung\\w+|moss\\w*": Color(0.8, 1.12, 0.65),
	"shadow\\w*|dark\\w*|black|night|abyssal": Color(0.6, 0.6, 0.75), "gold\\w*|brass|copper|bronze|rust\\w*": Color(1.2, 0.95, 0.68)}

static func tint_of(e: Dictionary) -> Color:
	for words in TINTS:
		if RegEx.create_from_string("(?i)\\b(%s)\\b" % words).search("%s %s" % [e.get("name", ""), e.get("desc", "")]) != null:
			return TINTS[words]
	return Color.WHITE

## The body for a creature nobody has sculpted, by its words. Never "": a wrong guess is
## still somebody standing there, and a flat card is not.
static func shape_of(e: Dictionary, neon := false) -> String:
	for part in ["desc", "name", "slug", "art"]:
		var words := str(e.get(part, "")).replace("_", " ")
		var first := words.length()
		var got := ""
		for body in SHAPES:
			if not _shapes.has(body):
				_shapes[body] = RegEx.create_from_string("(?i)\\b(%s)\\b" % SHAPES[body])
			var hit := (_shapes[body] as RegEx).search(words)
			if hit != null and hit.get_start() < first:
				first = hit.get_start()
				got = body
		if got != "":
			return str(NEON.get(got, got)) if neon else got
	if not e.has("desc"):
		return "street-thug"      # only a name, made up on the spot: most of those are people
	return "wolf" if str(e.get("tier", "")) == "minor" else "ogre"


static func sculpt_of(nm: String, foe := false) -> String:
	var beast := Combat.bestiary_for(nm)
	var slug := str(beast.get("slug", ""))
	for who in FOLK:
		if slug == "" and RegEx.create_from_string("(?i)\\b(%s)s?\\b" % FOLK[who]).search(nm):
			slug = who
	# The world's own creature, made on this PC, before anybody's.
	# ponytail: a .res can carry a script, so never load one that came from another player.
	var made := Sculptor.figure_path(GameState.world_id(), slug)
	if slug != "" and FileAccess.file_exists(made):
		return made
	var own := Art.beast_key(slug).trim_prefix("beast-")
	if slug in FOLK:
		own = own.replace("-space", "-cyber")
	if ResourceLoader.exists(SCULPT % own):
		return SCULPT % own
	var kin := SCULPT % LIKE.get(own, slug if slug in FOLK else own)
	if ResourceLoader.exists(kin) or (beast.is_empty() and not foe):
		return kin
	if beast.is_empty():
		beast = {"name": nm}
	var shape := shape_of(beast, WorldSkin.family_for_id(GameState.world_id()) in ["cyber", "space"])
	return sculpt_of("Thug") if shape == "street-thug" else SCULPT % shape


## What a beaten foe leaves on your shelf: its kind, and the body it fought in.
static func trophy_of(m: Dictionary) -> Dictionary:
	var beast := Combat.bestiary_for(str(m["name"]))
	var nm := str(beast.get("name", RegEx.create_from_string("\\s+\\d+$").sub(str(m["name"]), "")))
	var path := sculpt_of(str(m["name"]), true)
	var own := beast.has("slug") and path.get_file().begins_with(str(beast["slug"]))
	return {"key": nm.to_lower(), "name": nm, "path": path, "tint": (Color.WHITE if own else tint_of(beast if not beast.is_empty() else {"name": nm})).to_html(false)}


## A shipped figure says so in its name. A made one is named by the world ("gullymaw" is a
## worm), so its description says.
static func flies(path: String, beast: Dictionary) -> bool:
	var shape := shape_of(beast) if path.begins_with("user://") else path.get_file().get_basename()
	return shape.contains("drone") or shape == "razor-gull"


## The body itself, in the round: you as you are dressed, a foe as it was sculpted.
## null when nobody has sculpted this one yet.
func _figure(w: Dictionary, n: Node3D) -> Node3D:
	var path := sculpt_of(str(w.get("as", w["name"])), not bool(w["ally"]))      # a druid is the beast they became
	var pc: bool = str(w["id"]) == "pc" and not w.has("as")
	var you: bool = pc and DisplayServer.get_name() != "headless"
	if not you and (pc or not ResourceLoader.exists(path)):
		return null
	var figure := Node3D.new()
	var turn := Node3D.new()
	turn.name = "Turn"
	figure.add_child(turn)
	n.add_child(figure)
	var mine := Hero.body_of(GameState.sheet(), GameState.inv()) if you else ""
	if mine != "":
		var hero := Hero.build(mine, GameState.sheet(), GameState.inv())
		hero.scale *= 1.55
		turn.add_child(hero)
		return figure
	if you:
		var doll := preload("res://scenes/char3d/modular_doll.gd").new()
		turn.add_child(doll)
		doll.sex = str(GameState.sheet().get("sex", "male"))
		doll.build(load(doll.body_path()))
		doll.apply_build(Rules.hero_body(GameState.sheet()))
		doll.apply_look(Art._look())
		doll.wear_inventory(GameState.inv())
		doll.scale = Vector3.ONE * 0.86
		return figure
	var body := MeshInstance3D.new()       # one unit tall, its feet at the origin (tools/slim_sculpt.gd)
	body.mesh = load(path)
	var wide: Vector3 = body.mesh.get_aabb().size
	# As tall as its kind, unless that would spill it over its neighbours' squares. The
	# big ones are cut down a little, or an ogre hides everyone behind it.
	var tall := 1.15 if bool(w["small"]) else (1.55 if int(w["span"]) == 1 else 1.25 * int(w["span"]))
	body.scale = Vector3.ONE * minf(tall, 1.3 * int(w["span"]) / maxf(wide.x, wide.z))
	if flies(path, Combat.bestiary_for(str(w["name"]))) and bool(w["up"]) and not bool(w.get("flat", false)):       # in the air until it is shot down
		body.position.y = 0.6
	var beast := Combat.bestiary_for(str(w.get("as", w["name"])))
	if beast.is_empty() and not bool(w["ally"]):
		beast = {"name": w["name"], "slug": "?"}
	if beast.has("slug") and not path.get_file().begins_with(str(beast["slug"])):      # somebody else's body
		var skin := body.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		skin.albedo_color = tint_of(beast)
		body.material_override = skin
	turn.add_child(body)
	return figure


## Somebody nobody has sculpted: their painting on a card.
func _card(w: Dictionary, n: Node3D, k: float, col: Color) -> void:
	var art: Texture2D = w["art"]
	var card := Node3D.new()
	card.name = "Card"
	card.position.y = 0.09
	# Leaning back a little: upright, a camera this high would see mostly its top edge.
	card.rotation.x = deg_to_rad(-24.0) if bool(w["up"]) else deg_to_rad(-88.0)
	n.add_child(card)
	var cut: bool = art != null and str(w["id"]) == "pc" and art.get_image() != null and art.get_image().detect_alpha() != Image.ALPHA_NONE
	var tall := (1.7 if cut else 1.06) * k
	var face := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(tall if cut else 0.84 * k, tall)
	face.mesh = quad
	face.position = Vector3(0, tall * 0.5 - (0.22 * k if cut else 0.0), 0.035)
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.8
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if art != null:
		mat.albedo_texture = art
		mat.emission_enabled = true          # its own light, so a painting survives the dark
		mat.emission_texture = art
		mat.emission_energy_multiplier = 0.35
		if cut:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mat.alpha_scissor_threshold = 0.4
		else:
			# A portrait card: the middle of the square painting.
			mat.uv1_scale = Vector3(0.79, 1, 1)
			mat.uv1_offset = Vector3(0.105, 0, 0)
	else:
		mat.albedo_color = col.darkened(0.55)
	if not bool(w["up"]):
		mat.albedo_color = Color(0.45, 0.42, 0.45)
		mat.emission_enabled = false
	quad.material = mat
	card.add_child(face)
	if not cut:
		var back := MeshInstance3D.new()
		var slab := BoxMesh.new()
		slab.size = Vector3(0.92 * k, 1.14 * k, 0.05)
		slab.material = _paint(col.darkened(0.5), 0.08)
		back.mesh = slab
		back.position = Vector3(0, tall * 0.5, 0)
		card.add_child(back)
		if art == null:
			var l := Label3D.new()
			l.text = str(w["name"]).left(1).to_upper()
			l.font_size = 96
			l.pixel_size = 0.0055 * k
			l.modulate = Ui.c("ink")
			l.position = Vector3(0, tall * 0.5, 0.05)
			card.add_child(l)


func _paint(col: Color, own: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = own
	return m
