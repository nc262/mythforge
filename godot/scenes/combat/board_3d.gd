extends SubViewport
## The battlefield as a tabletop: real ground, real objects, light and shadow, and
## the miniatures standing on it. `battle_grid.gd` shows this picture and draws the
## words, bars and lines over it; the rules never look in here.
##
## The camera leans over the table without turning, and has no perspective. That is
## what lets a square stay a rectangle on screen (`TILT` flattens it), so clicks,
## paths and previews need no 3D maths at all.

const Props := preload("res://scenes/combat/board_props.gd")
const BoardPaint := preload("res://scenes/combat/board_paint.gd")
const GROUND := preload("res://scenes/combat/board_ground.gdshader")
const PITCH := deg_to_rad(52.0)
const TILT := 0.788                 # sin(PITCH): how tall a square looks beside its width
const HEADROOM := 1.35              # squares of picture kept above the field for tall things
const SKIRT := 3                    # squares of ground drawn past the edge of the field
const WET := {"deep_water": 1.0, "shallows": 0.6, "bog": 0.45, "ice": 0.35, "shore_edge": 0.15}
## Things that lie flat enough to leave the ground's own picture showing.
const COLS := Combat.MAP_COLS
const ROWS := Combat.MAP_ROWS

var things := {}                    # "x,y" -> what stands there, in words
var _cam := Camera3D.new()
var _field := Node3D.new()
var _minis := {}                    # id -> Node3D
var _built_for := ""
var _ground: ShaderMaterial = null
var _solid := StandardMaterial3D.new()
var _glow := StandardMaterial3D.new()


func _init() -> void:
	own_world_3d = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.rotation = Vector3(-PITCH, 0, 0)
	_cam.near = 1.0
	_cam.far = 90.0
	add_child(_cam)
	add_child(_field)
	_solid.vertex_color_use_as_albedo = true
	_solid.vertex_color_is_srgb = true
	_solid.roughness = 0.85
	# A little grain, or a flat facet reads as plastic.
	var grain := NoiseTexture2D.new()
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 4
	grain.noise = fn
	grain.seamless = true
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(0.72, 0.72, 0.72), Color(1.0, 1.0, 1.0)])
	grain.color_ramp = ramp
	_solid.albedo_texture = grain
	_solid.uv1_triplanar = true
	_solid.uv1_world_triplanar = true
	_solid.uv1_scale = Vector3.ONE * 0.6
	_glow.vertex_color_use_as_albedo = true
	_glow.vertex_color_is_srgb = true
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.albedo_color = Color(1.7, 1.7, 1.7)


## Line the camera up so square (0,0) lands on `origin`, `cell` pixels wide.
func aim(px: Vector2, origin: Vector2, cell: float, sharp: float) -> void:
	var want := Vector2i((px * sharp).ceil())
	if want.x < 2 or want.y < 2:
		return
	if size != want:
		size = want
	_cam.size = px.y / cell
	var mid := Vector3((px.x * 0.5 - origin.x) / cell, 0, (px.y * 0.5 - origin.y) / (cell * TILT))
	_cam.position = mid + _cam.basis.z * 40.0
	repaint()


## One new picture. Nothing here moves by itself, so a fight costs the card nothing
## while the player thinks and the narrator talks.
func repaint() -> void:
	render_target_update_mode = SubViewport.UPDATE_ONCE


# ── The field ───────────────────────────────────────────────────────────────

func build(cells: Dictionary, edges: Dictionary, stencil: String) -> void:
	var world := GameState.world_id()
	var sig := "%s|%d|%d" % [world, cells.hash(), edges.hash()]
	if sig == _built_for:
		return
	_built_for = sig
	for n in _field.get_children():
		n.queue_free()
	things.clear()
	var fam := WorldSkin.family_for_id(world)
	var metal: bool = fam in ["cyber", "space"]
	var p := Props.new(fam)
	var shut := _sealed(cells)
	var indoors: bool = stencil in ["hall", "cave"]
	_lay_ground(cells, world, p.look)
	_stand_objects(cells, fam, p, shut, indoors)
	_raise_walls(edges, stencil, p, shut, metal)
	if stencil == "hall":
		var hang: Array = Props.HANG.get(fam, [])
		for x in range(3, 21, 2):
			if not hang.is_empty() and str(edges.get("%d,1,N" % x, "")) == "wall":
				p.put(str(hang[(x / 2) % hang.size()]), Vector3(x + 0.5, 0.5, 1.2), 0.8, 0.85)
	_dress_edges(cells, stencil, fam, p)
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
	_light(p, fam, indoors)
	repaint()


## Floor nobody can walk to is the inside of a building with no way in.
func _sealed(cells: Dictionary) -> Dictionary:
	var out := {}
	if Combat.combatant("pc").is_empty():
		return out
	var ways: Dictionary = Combat._flood(Combat.cell_of("pc"), 999, "pc")["cost"]
	var bodies: Dictionary = Combat._taken()
	for k in cells:
		var c := Vector2i(int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1)))
		if c.y < 2 and str(cells[k]) in ["wood_floor", "stone_floor"] and not ways.has(c) and not bodies.has(c):
			out[c] = true
	return out


func _lay_ground(cells: Dictionary, world: String, look: Dictionary) -> void:
	# The painted ground, carried on past the edge so the field is part of somewhere.
	var wide := {}
	for x in range(-1, COLS + 1):
		for y in range(-SKIRT, ROWS + 1):
			wide["%d,%d" % [x + 1, y + SKIRT]] = _under(cells, clampi(x, 0, COLS - 1), clampi(y, 0, ROWS - 1))
	var w := COLS + 2
	var h := ROWS + SKIRT + 1
	# One painted variant each: four of them side by side read as a chequerboard, and
	# the shader already breaks up the repeats.
	var tex: Texture2D = BoardPaint.compose(world if Compiler.tile_art(world, "dirt", 1) != null else Combat.kin(world), wide, w, h, 1)
	var wet := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var flat := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for x in w:
		for y in h:
			var role := str(wide["%d,%d" % [x, y]])
			wet.set_pixel(x, y, Color(float(WET.get(role, 0.0)), 1.0 if role == "chasm" else 0.0, 0.0))
			flat.set_pixel(x, y, Combat.ROLES.get(role, {}).get("tint", Color(0.4, 0.4, 0.4)))
	_ground = ShaderMaterial.new()
	_ground.shader = GROUND
	_ground.set_shader_parameter("paint", tex if tex != null else ImageTexture.create_from_image(flat))
	_ground.set_shader_parameter("tint_map", ImageTexture.create_from_image(flat))
	_ground.set_shader_parameter("wet_map", ImageTexture.create_from_image(wet))
	_ground.set_shader_parameter("area", Vector4(-1, -SKIRT, w, h))
	_ground.set_shader_parameter("field", Vector2(COLS, ROWS))
	_ground.set_shader_parameter("line", Ui.c("gold"))
	_ground.set_shader_parameter("lamp", look["glow"])
	var m := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(w, h)
	plane.material = _ground
	m.mesh = plane
	m.position = Vector3(w * 0.5 - 1.0, 0, h * 0.5 - SKIRT)
	_field.add_child(m)


## The ground beneath whatever stands here: a barrel is a model now, so the painted
## top-down barrel must not lie under it.
func _under(cells: Dictionary, x: int, y: int) -> String:
	var plain := func(role: String) -> bool:
		return role != "" and role != "thicket" and (role == "chasm" or not role in BoardPaint.OBJECTS)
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


func _stand_objects(cells: Dictionary, fam: String, p: Props, shut: Dictionary, indoors: bool) -> void:
	var done := {}
	for y in ROWS:
		for x in COLS:
			var k := "%d,%d" % [x, y]
			var role := str(cells.get(k, ""))
			if done.has(k) or shut.has(Vector2i(x, y)):
				continue
			if role in ["grass", "grass_wild"] and hash(k) % 3 == 0:
				p.at = Transform3D(Basis(), Vector3(x + 0.5, 0, y + 0.5))
				p.rng.seed = hash(k)
				for i in 5:
					p.blade(Vector3(p.rng.randf_range(-0.45, 0.45), 0, p.rng.randf_range(-0.45, 0.45)), p.rng.randf_range(0.1, 0.22), 0.03, p.look["leaf"].lightened(0.1))
				p.at = Transform3D.IDENTITY
			var what := Props.pick(fam, role, x, y, indoors)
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
			p.place(what, x, y, wide)


func _raise_walls(edges: Dictionary, stencil: String, p: Props, shut: Dictionary, metal: bool) -> void:
	var seen := {}
	for c in shut:
		if seen.has(c.x) or c.y != 0:
			continue
		var wide := 0
		while shut.has(Vector2i(c.x + wide, 0)) and not edges.get("%d,0,W" % (c.x + wide), "") == ("wall" if wide > 0 else "none"):
			seen[c.x + wide] = true
			wide += 1
		if wide > 0:
			p.building(c.x, 2.0, wide, metal)
	for key in edges:
		var s := str(key).split(",")
		var x := int(s[0])
		var y := int(s[1])
		var along: bool = s[2] == "N"
		if along and (shut.has(Vector2i(x, y)) or shut.has(Vector2i(x, y - 1))):
			continue
		if not along and (shut.has(Vector2i(x, y)) or shut.has(Vector2i(x - 1, y))):
			continue
		# The far wall stands; the near one is cut down so you can see over it.
		var h := 1.5 if along and y < 2 and stencil == "hall" else (0.9 if not along else 0.34)
		p.wall(str(edges[key]), x, y, along, h, metal)


## Scenery past the edge of the field, where nobody can stand.
func _dress_edges(cells: Dictionary, stencil: String, fam: String, p: Props) -> void:
	if stencil == "street":
		for x in COLS:   # a back wall for the shop you can walk into
			if str(cells.get("%d,0" % x, "")) in ["wood_floor", "stone_floor"]:
				p.wall("window" if x % 3 == 1 else "wall", x, 0, true, 1.4, fam in ["cyber", "space"])
		return
	var role := str({"cave": "outcrop", "ridge": "outcrop", "clearing": "thicket", "shore": "thicket", "hall": ""}.get(stencil, "thicket"))
	if role == "":
		return
	for x in range(-1, COLS + 1):
		for y in [-1, -2]:
			if hash("%d|%d" % [x * 31, y]) % 10 < (9 if role == "outcrop" else 6):
				p.place(Props.pick(fam, role, x, y), x, y)


func _light(p: Props, fam: String, indoors: bool) -> void:
	var ti := int(GameState.clock().get("ti", 2))
	var night: bool = ti >= 5 or fam in ["cyber", "horror"]   # neon and dread keep their own hours
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b0a10")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8fa3d6") if night else (Color("c9b49a") if indoors else Color("c3d2e6"))
	env.ambient_light_energy = 0.42 if night else (0.5 if indoors else 0.62)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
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
	sun.light_energy = 0.55 if night else (0.6 if indoors else 1.25)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_blur = 1.4
	_field.add_child(sun)
	var n := 0
	for l in p.lights:
		if n >= 14:      # the renderer's own limit for one mesh is near this
			break
		var o := OmniLight3D.new()
		o.position = l[0]
		o.light_color = l[1]
		o.omni_range = float(l[2])
		o.light_energy = 2.2 if night or indoors else 1.0
		o.shadow_enabled = n < 2
		_field.add_child(o)
		n += 1


# ── What the player is being asked about ────────────────────────────────────

## Tint the squares the hero can walk to (`cost` from Combat.reachable).
func show_reach(cost: Dictionary) -> void:
	if _ground == null:
		return
	var img := Image.create(COLS, ROWS, false, Image.FORMAT_L8)
	for k in cost:
		img.set_pixel(int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1)), Color.WHITE)
	_ground.set_shader_parameter("reach", ImageTexture.create_from_image(img))
	repaint()


# ── The miniatures ──────────────────────────────────────────────────────────

## `who` = [{id, at: Vector2 (squares), span, small, ally, up, now, art}]
func stand(who: Array) -> void:
	var seen := {}
	for w in who:
		var id := str(w["id"])
		seen[id] = true
		var mini: Node3D = _minis.get(id)
		var look := "%s|%s|%s|%s|%s" % [w["art"], w["span"], w["small"], w["ally"], w["up"]]
		if mini == null or str(mini.get_meta("look")) != look:
			if mini != null:
				mini.queue_free()
			mini = _mini(w)
			mini.set_meta("look", look)
			_minis[id] = mini
			add_child(mini)
		mini.position = Vector3(w["at"].x, 0.0, w["at"].y)
		mini.get_node("Now").visible = bool(w["now"])
	for id in _minis.keys():
		if not seen.has(id):
			_minis[id].queue_free()
			_minis.erase(id)
	repaint()


func _mini(w: Dictionary) -> Node3D:
	var n := Node3D.new()
	var k := float(w["span"]) * (0.8 if bool(w["small"]) else 1.0)
	var col: Color = Ui.c("gold") if bool(w["ally"]) else Ui.c("danger")
	if not bool(w["up"]):
		col = col.darkened(0.5)
	var base := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.4 * k
	disc.bottom_radius = 0.44 * k
	disc.height = 0.09
	disc.material = _paint(col.darkened(0.5), 0.08)
	base.mesh = disc
	base.position.y = 0.045
	n.add_child(base)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.47 * k
	tor.outer_radius = 0.54 * k
	tor.material = _paint(Ui.c("gold"), 0.8)
	ring.mesh = tor
	ring.position.y = 0.04
	ring.name = "Now"
	n.add_child(ring)
	var art: Texture2D = w["art"]
	var card := Node3D.new()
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
	return n


func _paint(col: Color, own: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = own
	return m
