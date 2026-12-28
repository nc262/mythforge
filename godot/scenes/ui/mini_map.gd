extends Control
## The minimap — a corner whisper of the chart during exploration: the Atlas's
## own ground under a scrim, lamp-dots for known places, the you-are-here ring
## breathing. Click it to open the Atlas. Draw-only; all
## truth lives in GameState/Rules.

signal open_atlas

var _phase := 0.0
var _ground: Control = null
var _view: SubViewport = null
var _painted := ""


func _ready() -> void:
	# PY-14 — self-drawn: a theme change does not repaint us, so ask.
	Ui.repaint_on_skin(self)
	# The chart is drawn COVER-FIT, so it is always larger than this box on one
	# axis and spilled outside the frame — a slab of map floating over the scene
	# with a border round part of it. That is the "random rectangle on the
	# minimap"; it was never a panel, it was this map escaping its box.
	clip_contents = true
	custom_minimum_size = Vector2(190, 124)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "The chart — click to open the Atlas (Ctrl+M)"
	# THE ATLAS ITSELF, with nothing written on it, shrunk into the corner. The
	# corner map used to be a different picture from the big one; this cannot be.
	_ground = preload("res://scenes/ui/world_map.gd").new()
	_ground.bare = true
	# Painted once into a picture at twice the size, smoothed, and only again when
	# what it shows changes. Drawn live at this size a city is pixel noise.
	_view = SubViewport.new()
	_view.size = Vector2i(GROUND_SIZE)
	_view.msaa_2d = Viewport.MSAA_8X
	_view.gui_disable_input = true
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_view)
	_view.add_child(_ground)
	_ground.custom_minimum_size = Vector2.ZERO    # the Atlas has one; it would crop the land under the dots
	var pic := TextureRect.new()
	pic.texture = _view.get_texture()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	pic.show_behind_parent = true
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pic)
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sync_ground()


const GROUND_SIZE := Vector2(380, 248)

func _sync_ground() -> void:
	_ground.locations = GameState.places()
	_ground.regions = GameState.regions()
	var world = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
	_ground.here = str(world.get("here", ""))
	_ground.fog = bool(GameState.rule("fog", true))
	_ground.size = GROUND_SIZE
	var shows: String = GameState.world_id() + _ground._city_key
	if shows != _painted:
		_painted = shows
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE


## With nowhere on it this is an empty box over the story text, so it waits for
## a place. It no longer waits for painted art: the ground is drawn, not painted.
func _has_chart() -> bool:
	return not GameState.places().is_empty()


## R11-03, properly this time. game.gd set `_mini_map.visible = false` when a
## fight began — and this line put it straight back, every frame, because
## `visible` is reassigned here unconditionally. A caller cannot win an argument
## with a _process that runs sixty times a second, so the rule belongs where the
## assignment is: the chart hides itself during combat.
func _process(delta: float) -> void:
	visible = _has_chart() and not Combat.active()
	if not visible:
		return
	_sync_ground()
	_phase += delta
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		open_atlas.emit()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Ui.c("night"), 0.22))
	var world = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
	var here := str(world.get("here", ""))
	var seen: Array = world.get("seen") if world.get("seen") is Array else []
	var fog := bool(GameState.rule("fog", true))
	# R12-05 — the chart had no dots and no you-are-here ring because it read the
	# wrong list. `Rules.world_locations()` is the world package's STATIC gazetteer;
	# the places the tale actually visits are recorded in `state.world.places`,
	# with their own x/y. A save proves it: here = "Moonwhisper's Cottage", eight
	# places recorded, and not one of them in the package list — so every entry
	# failed the `nm == here` test and the map drew empty.
	#
	# `seen` is also never written (0 entries across every save on this machine),
	# which under fog hid everything the `here` test did not already catch. The
	# recorded places ARE the discovered ones — that is why they were recorded —
	# so they count as seen.
	var places: Array = GameState.places()
	for l in places:
		if not (l is Dictionary):
			continue
		var nm := str(l.get("name", ""))
		var known: bool = seen.has(nm)
		if fog and nm != here and not known:
			continue
		var p := Vector2(float(l.get("x", 50)) / 100.0 * size.x, float(l.get("y", 50)) / 100.0 * size.y)
		if nm == here:
			var breathe := (1.5 * sin(_phase * 1.6)) if not Ui.reduce_motion else 0.0
			draw_circle(p, 3.0, Ui.c("gold"))
			draw_arc(p, 6.0 + breathe, 0, TAU, 20, Color(Ui.c("gold_soft"), 0.9), 1.5)
		else:
			draw_circle(p, 2.2, Color(Ui.c("ink_soft"), 0.9))
	draw_rect(Rect2(Vector2.ZERO, size), Color(Ui.c("border"), 0.9), false, 1.5)
	draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), Color(Ui.c("gold"), 0.3), false, 1.0)
