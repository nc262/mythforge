extends RefCounted
## The hero on the battle map: a sculpt for the kind of armour worn, their own skin and
## hair, and the very weapon and shield they have equipped put into its fists.
const SCULPT := "res://assets3d/sculpts/%s.res"
const SKIN := preload("res://scenes/combat/hero_skin.gdshader")
const Doll := preload("res://scenes/char3d/modular_doll.gd")
const FLESH := Color(0.88, 0.70, 0.60)      # what the palette's tints are laid over

## Weapon words → [what to hold, length against the hero's height, where the fist is along
## it, how much narrower than it was painted, how it is carried]. First match wins, so the
## narrower word goes first. Carried: "down" and "up" are which way it was painted, and both
## end up point down and ahead; "planted" stands beside them; "bow" does too, strung.
const HELD := [
	["crossbow", "prop-crossbow", 0.42, 0.35, 0.8, "up"],
	["bow|sling", "prop-bow", 0.80, 0.48, 1.0, "bow"],
	["dagger|knife|dirk|stiletto|dart", "prop-dagger", 0.26, 0.86, 0.75, "down"],
	["\\bwand\\b|\\brod\\b|scepter|sceptre", "prop-staff", 0.34, 0.85, 0.8, "down"],
	["spear|pike|\\blance|halberd|trident|glaive|scythe|javelin", "prop-spear", 1.2, 0.36, 0.45, "planted"],
	["staff|stave", "prop-staff", 1.02, 0.44, 0.5, "planted"],
	["greatsword|claymore|zweihander", "prop-greatsword", 0.82, 0.14, 0.6, "up"],
	["axe|hatchet", "prop-axe", 0.46, 0.25, 0.8, "up"],
	["mace|hammer|maul|club|cudgel|morningstar|flail", "prop-mace", 0.44, 0.18, 1.9, "up"],
	["", "prop-sword", 0.62, 0.84, 0.55, "down"],
]


## Name of the sculpt for this hero, or "" when nobody has made it: then the doll stands in.
static func body_of(sheet: Dictionary, inv: Dictionary) -> String:
	var look: Dictionary = sheet.get("look") if sheet.get("look") is Dictionary else {}
	# ponytail: horns and tails only fit the doll, so whoever has them keeps it.
	if WorldSkin.family_for_id(GameState.world_id()) != "fantasy" or str(look.get("horns", "")) + str(look.get("tail", "")) != "":
		return ""
	var wear := _worn(inv, "armor")
	var kind := "cloth"
	if wear != "":
		var guard := Rules.armor_ac_bonus(wear)
		kind = "plate" if guard >= 5 else "mail" if guard >= 3 else "leather" if guard == 2 else "cloth"
	var nm := "hero-%s-%s" % [kind, "female" if str(sheet.get("sex", "")) == "female" else "male"]
	return nm if ResourceLoader.exists(SCULPT % nm) else ""


static func _worn(inv: Dictionary, slot: String) -> String:
	var eq: Dictionary = inv.get("equipped", {}) if inv.get("equipped") is Dictionary else {}
	for it in inv.get("items", []):
		if it is Dictionary and str(it.get("id", "")) == str(eq.get(slot, "")) and str(eq.get(slot, "")) != "":
			return str(it.get("name", ""))
	return ""


static func held(nm: String) -> Array:
	for row in HELD:
		if row[0] == "" or RegEx.create_from_string("(?i)" + row[0]).search(nm):
			return row
	return []


static func build(nm: String, sheet: Dictionary, inv: Dictionary) -> Node3D:
	var hero := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = load(SCULPT % nm)
	var was: StandardMaterial3D = body.mesh.surface_get_material(0)
	var look: Dictionary = sheet.get("look") if sheet.get("look") is Dictionary else {}
	var m := ShaderMaterial.new()
	m.shader = SKIN
	m.set_shader_parameter("skin_tex", was.albedo_texture)
	m.set_shader_parameter("orm_tex", was.metallic_texture)
	m.set_shader_parameter("skin", FLESH * Doll.SKIN_TONES.get(str(look.get("skin", "")), Doll.SKIN_TONES[Doll.DEFAULT_SKIN]))
	m.set_shader_parameter("hair", Doll.HAIR_COLORS.get(str(look.get("hair_color", "")), Doll.HAIR_COLORS[Doll.DEFAULT_HAIR]))
	if "mail" in nm:
		m.set_shader_parameter("sleeve", 0.70)
	body.material_override = m
	hero.add_child(body)
	var right: Vector3 = body.mesh.get_meta("right")
	var left: Vector3 = body.mesh.get_meta("left")
	var weapon := _worn(inv, "weapon")
	if weapon != "":
		_give(hero, held(weapon), right, 1.0)
	var second := _worn(inv, "offhand")
	if _worn(inv, "shield") != "":
		var shield := _prop("prop-shield", 0.40, 0.5, 1.0)
		if shield != null:
			shield.position = left + Vector3(0.045, 0.05, 0.075)
			shield.rotation = Vector3(0, -0.12, 0)     # ahead, or it is a line whenever they turn
			hero.add_child(shield)
	elif second != "":
		_give(hero, held(second), left, -1.0)
	var shape := Rules.hero_body(sheet)
	hero.scale = Vector3(float(shape["girth"]), 1.0, float(shape["girth"])) * float(shape["height"])
	return hero


static func _give(hero: Node3D, row: Array, fist: Vector3, side: float) -> void:
	var p := _prop(row[1], row[2], row[3], row[4])
	if p == null:
		return
	p.position = fist
	match row[5]:
		"planted": p.rotation = Vector3(0, 0.3 * side, 0)
		"down": p.rotation = Vector3(deg_to_rad(-62), -0.35 * side, 0)
		"up": p.rotation = Vector3(deg_to_rad(118), -0.35 * side, 0)
		"bow": _string(p, row[2])
	hero.add_child(p)


## The sculptor cannot make a thread. Measured on prop-bow, of a length of 1: the grip is
## 0.19 to one side of the middle, the tips 0.21 and 0.12 to the other.
static func _string(bow: Node3D, long: float) -> void:
	(bow.get_child(0) as Node3D).position.x = 0.19 * long
	var a := Vector3(0.40, 0.51, 0.0) * long
	var b := Vector3(0.31, -0.47, 0.0) * long
	var line := MeshInstance3D.new()
	var thread := CylinderMesh.new()
	thread.top_radius = 0.0025
	thread.bottom_radius = 0.0025
	thread.height = a.distance_to(b)
	thread.radial_segments = 5
	var pale := StandardMaterial3D.new()
	pale.albedo_color = Color(0.85, 0.80, 0.68)
	thread.material = pale
	line.mesh = thread
	line.position = (a + b) / 2.0
	line.rotation.z = -atan2(a.x - b.x, a.y - b.y)
	bow.add_child(line)
	bow.rotation.y = PI / 2.0      # string towards them, belly ahead


## A thing with its grip at the origin, running up +Y.
static func _prop(what: String, long: float, grip: float, wide: float) -> Node3D:
	var path := SCULPT % what
	if not ResourceLoader.exists(path):
		return null
	var hold := Node3D.new()
	var it := MeshInstance3D.new()
	it.mesh = load(path)
	var box := it.mesh.get_aabb()
	var k := long / box.size.y
	it.scale = Vector3(wide, 1.0, wide) * k
	it.position.y = -(box.position.y + grip * box.size.y) * k
	hold.add_child(it)
	return hold
