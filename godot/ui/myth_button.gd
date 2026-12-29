class_name MythButton extends Button
## MDL: the handcrafted control — never a software widget. A plate of real
## material (carved oak / forged steel / aged leather / polished brass),
## an icon from the Mythforge Icon Library, and typography ENGRAVED into
## the surface (dark glyphs, a light kiss beneath). Hover raises the light
## across the plate; press seats it. No default Godot chrome survives.

const Icon := preload("res://ui/myth_icon.gd")

var plate := "oak"
var _light: TextureRect
var _row: HBoxContainer


func _init(label := "", icon_name := "", mat := "oak", subtitle := "") -> void:
	plate = mat
	custom_minimum_size = Vector2(430, 62)
	Ui.plate_button(self, mat)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", Ui.SPACE["m"])
	if icon_name != "":
		var ic := Icon.new(icon_name, 30, "gold")
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ic)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 0)
	var lab := Label.new()
	lab.name = "Engraving"
	lab.text = label
	lab.add_theme_font_override("font", Ui.display)
	lab.add_theme_font_size_override("font_size", 19)
	# Raised metal lettering: warm cream glyphs, a hard dark outline so they stay
	# crisp on ANY plate (the old dark-on-dark engraving was hard to read), and a
	# soft drop-shadow for depth.
	lab.add_theme_color_override("font_color", Color(0.97, 0.92, 0.80))
	lab.add_theme_color_override("font_outline_color", Color(Ui.c("night"), 0.92))
	lab.add_theme_constant_override("outline_size", 5)
	lab.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	lab.add_theme_constant_override("shadow_offset_y", 2)
	col.add_child(lab)
	if subtitle != "":
		var sub := Label.new()
		sub.name = "Sub"
		sub.text = subtitle
		sub.add_theme_font_size_override("font_size", 12)
		sub.add_theme_color_override("font_color", Color(0.88, 0.84, 0.74, 0.9))
		sub.add_theme_color_override("font_outline_color", Color(Ui.c("night"), 0.85))
		sub.add_theme_constant_override("outline_size", 3)
		col.add_child(sub)
	row.add_child(col)
	add_child(row)
	_row = row
	draw.connect(func(): _row.modulate.a = 0.45 if disabled else 1.0)      # the words go out with the plate
	# A Button never asks its children how wide they are, so a long name ran off the
	# plate ("LEAVE THE TABLE"). The plate grows to hold its words.
	ready.connect(_hold_the_words)
	# The hover light: a warm sheen that wakes across the plate.
	_light = TextureRect.new()
	_light.texture = Ui.glow_tex()
	_light.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_light.set_anchors_preset(Control.PRESET_FULL_RECT)
	_light.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_light.modulate = Color(Ui.c("gold_soft"), 0.0)
	add_child(_light)
	mouse_entered.connect(func(): _sheen(0.22))
	mouse_exited.connect(func(): _sheen(0.0))
	button_down.connect(func(): _sheen(0.05))
	button_up.connect(func(): _sheen(0.22))


## A painting beside the words. They move to the left to make room.
func set_picture(tex: Texture2D) -> void:
	Ui.set_picture(self, tex)
	_row.alignment = BoxContainer.ALIGNMENT_BEGIN if tex != null else BoxContainer.ALIGNMENT_CENTER
	_row.offset_left = Ui.SPACE["l"] if tex != null else 0


func _hold_the_words() -> void:
	custom_minimum_size.x = maxf(custom_minimum_size.x, _row.get_combined_minimum_size().x + 2.0 * Ui.SPACE["m"])


func set_engraving(text2: String) -> void:
	var lab := find_child("Engraving", true, false)
	if lab != null:
		lab.text = text2
		_hold_the_words()


func set_subtitle(text2: String) -> void:
	var sub := find_child("Sub", true, false)
	if sub != null:
		sub.text = text2


func _sheen(to: float) -> void:
	if Ui.reduce_motion:
		_light.modulate.a = to
		return
	create_tween().tween_property(_light, "modulate:a", to, Ui.TIME["fast"])
