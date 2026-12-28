extends RefCounted
## The hero on the battle map: a sculpt for the kind of armour worn, their own skin and
## hair, and the very weapon and shield they have equipped put into its fists.
const SCULPT := "res://assets3d/sculpts/%s.res"
const SKIN := preload("res://scenes/combat/hero_skin.gdshader")
const Doll := preload("res://scenes/char3d/modular_doll.gd")
const FLESH := Color(0.88, 0.70, 0.60)      # what the palette's tints are laid over

## Weapon words → [sculpt, length against the hero's height, where the fist is along it,
## how much narrower than it was painted, carried upright]. First match wins, so the
## narrower word goes first. Blades are sculpted point down.
const HELD := [
	["dagger|knife|dirk|stiletto", "prop-dagger", 0.26, 0.86, 0.75, false],
	["staff|stave|rod|wand", "prop-staff", 1.02, 0.44, 0.5, true],
	["", "prop-sword", 0.62, 0.84, 0.55, false],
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
	# Point down and ahead, a little outwards; a staff is planted.
	p.rotation = Vector3(0, 0.3 * side, 0) if row[5] else Vector3(deg_to_rad(-62), -0.35 * side, 0)
	hero.add_child(p)


## A thing with its grip at the origin, running up +Y.
static func _prop(nm: String, long: float, grip: float, wide: float) -> Node3D:
	if not ResourceLoader.exists(SCULPT % nm):
		return null
	var hold := Node3D.new()
	var it := MeshInstance3D.new()
	it.mesh = load(SCULPT % nm)
	it.scale = Vector3(wide, 1.0, wide) * long
	it.position.y = -grip * long
	hold.add_child(it)
	return hold
