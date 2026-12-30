class_name FigureView extends SubViewportContainer
## A sculpted figure on a turntable. Drag to turn it yourself.

var _vp: SubViewport
var _table := Node3D.new()        # what turns: the figure, and the gold mark at its front
var _body := MeshInstance3D.new()
var _drag := false


func _init(px := Vector2(420, 420)) -> void:
	custom_minimum_size = px
	stretch = true
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tooltip_text = "Drag to turn it"
	_vp = SubViewport.new()
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_vp)
	_vp.add_child(_table)
	_table.add_child(_body)
	var mark := MeshInstance3D.new()
	mark.mesh = PrismMesh.new()
	mark.mesh.size = Vector3(0.14, 0.12, 0.015)
	mark.rotation_degrees.x = 90.0             # flat on the table, pointing the way it faces
	mark.position = Vector3(0, -0.09, 0.62)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Ui.c("gold")
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mark.material_override = gold
	_table.add_child(mark)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.8, 0.95)
	env.environment.ambient_light_energy = 0.5
	env.environment.tonemap_mode = Environment.TONE_MAPPER_ACES      # as on the board (board_3d.gd)
	env.environment.tonemap_exposure = 1.05
	env.environment.tonemap_white = 4.0
	_vp.add_child(env)
	for l in [[Vector3(-38, 34, 0), 1.35], [Vector3(-10, -130, 0), 0.5]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_energy = l[1]
		_vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 0.85, 2.7)
	cam.rotation_degrees = Vector3(-9, 0, 0)
	_vp.add_child(cam)


## Figures stand one unit tall on the ground; a wide one is shrunk until it can turn in view.
func show_figure(path: String) -> void:
	var m := load(path) as Mesh
	_body.mesh = m
	if m == null:
		return
	var size := m.get_aabb().size
	_body.scale = Vector3.ONE / maxf(1.0, Vector2(size.x, size.z).length() / 1.15)
	_body.position.y = -0.08
	_table.rotation.y = 0.0


func _process(delta: float) -> void:
	if not _drag and not Ui.reduce_motion and is_visible_in_tree():
		_table.rotate_y(delta * 0.5)


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_drag = ev.pressed
	elif ev is InputEventMouseMotion and _drag:
		_table.rotate_y(ev.relative.x * 0.012)
