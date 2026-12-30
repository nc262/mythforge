extends RefCounted
## A raw sculpt in, what a two-inch figure needs out: one Mesh resource with its skin
## inside, standing on y = 0, one unit tall, facing +Z. The game makes the player's own
## creatures with it (autoload/sculptor.gd); the workshop makes ours (tools/slim_sculpt.gd).
const FACES := 100000     # at 45,000 the skin smears across its seams
const SKIN := 1024


## `degrees` turns it; a `beast` works that out for itself.
static func slim(from: String, to: String, degrees: float, faces := FACES, beast := false) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	if doc.append_from_file(from, state) != OK or state.get_meshes().size() != 1:
		push_error("not one readable mesh: " + from)
		return false
	var raw: ImporterMesh = state.get_meshes()[0].mesh
	var arrays := raw.get_surface_arrays(0)
	var many: int = arrays[Mesh.ARRAY_INDEX].size() / 3
	var pick: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var most := FACES * 2 if to.get_file().begins_with("hero-") else faces
	if many > most:
		raw.generate_lods(60.0, 0.0, [])
	for i in raw.get_surface_lod_count(0):       # each about half the one before
		pick = raw.get_surface_lod_indices(0, i)
		if pick.size() / 3 <= most:
			break
	# Only the corners still in use, moved so it stands on the table.
	var box := AABB(arrays[Mesh.ARRAY_VERTEX][pick[0]], Vector3.ZERO)
	for i in pick:
		box = box.expand(arrays[Mesh.ARRAY_VERTEX][i])
	var was: BaseMaterial3D = raw.get_surface_material(0)
	if beast:
		degrees = straighten(arrays[Mesh.ARRAY_VERTEX])
	var foot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var turn := Basis(Vector3.UP, deg_to_rad(degrees))
	var at := {}
	var idx := PackedInt32Array()
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in pick:
		if not at.has(i):
			at[i] = pos.size()
			pos.append(turn * (arrays[Mesh.ARRAY_VERTEX][i] - foot) / box.size.y)
			nor.append(turn * arrays[Mesh.ARRAY_NORMAL][i])
			uv.append(arrays[Mesh.ARRAY_TEX_UV][i])
		idx.append(at[i])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = pos
	out[Mesh.ARRAY_NORMAL] = nor
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	if to.get_file().begins_with("hero-"):
		_find_fists(mesh, pos, uv, was.albedo_texture.get_image())
	var skin := StandardMaterial3D.new()
	skin.albedo_texture = _pack(was.albedo_texture, 1.28)      # the sculptor bleaches dull colours
	var orm := _pack(was.metallic_texture, 1.0)
	skin.metallic = 1.0
	skin.metallic_texture = orm
	skin.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	skin.roughness_texture = orm
	skin.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mesh.surface_set_material(0, skin)
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	if ResourceSaver.save(mesh, to, ResourceSaver.FLAG_COMPRESS) != OK:
		return false
	if not _has_skin(to):
		return false
	print("SLIM %d -> %d faces, %.1f MB" % [many, idx.size() / 3, FileAccess.get_file_as_bytes(to).size() / 1e6])
	return true


## The figure in `from`, turned a quarter to its left, saved as `to`.
static func quarter(from: String, to: String) -> bool:
	if not ResourceLoader.exists(from):
		return false
	# A loaded picture forgets the bytes it came from, and then saves empty: the first figures
	# turned in the Beast Forge lost their paint.
	PortableCompressedTexture2D.set_keep_all_compressed_buffers(true)
	var old := ResourceLoader.load(from, "", ResourceLoader.CACHE_MODE_IGNORE) as Mesh
	PortableCompressedTexture2D.set_keep_all_compressed_buffers(false)
	if old == null:
		return false
	var a := old.surface_get_arrays(0)
	var by := Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO)
	a[Mesh.ARRAY_VERTEX] = by * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	a[Mesh.ARRAY_NORMAL] = by * (a[Mesh.ARRAY_NORMAL] as PackedVector3Array)
	a[Mesh.ARRAY_TANGENT] = null
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	m.surface_set_material(0, old.surface_get_material(0))
	return ResourceSaver.save(m, to, ResourceSaver.FLAG_COMPRESS) == OK and _has_skin(to)


static func _has_skin(path: String) -> bool:
	var back: Mesh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var skin := (back.surface_get_material(0) as StandardMaterial3D).albedo_texture
	if skin != null and skin.get_width() > 0:
		return true
	push_error("saved without its skin: " + path)
	return false


## Where a weapon goes: the middle of the lowest skin-blue (see paint_foe.py) on each side,
## clear of the legs. A figure faces +Z, so its right hand is at -X.
static func _find_fists(mesh: Mesh, pos: PackedVector3Array, uv: PackedVector2Array, img: Image) -> void:
	if img.is_compressed():
		img.decompress()
	for side in ["right", "left"]:
		var skin: Array[Vector3] = []
		for i in pos.size():
			if pos[i].y > 0.66 or pos[i].y < 0.25 or pos[i].x * (1.0 if side == "left" else -1.0) < 0.09:
				continue
			var c := img.get_pixelv(Vector2i((uv[i] * Vector2(img.get_size())).posmodv(Vector2(img.get_size()))))
			if c.b > c.r * 1.35 and c.b > c.g * 1.15 and c.b > 0.25:
				skin.append(pos[i])
		skin.sort_custom(func(a, b): return a.y < b.y)
		var from := 0          # the lowest hand-high band with a fair share of it: specks have none
		while from < skin.size() and skin.reduce(func(n, v): return n + int(v.y >= skin[from].y and v.y < skin[from].y + 0.075), 0) < skin.size() / 5:
			from += 1
		if skin.size() < 40:
			push_error("no bare %s fist to put a weapon in" % side)
			continue
		var low := skin[from].y
		skin = skin.filter(func(v): return v.y >= low and v.y < low + 0.075)
		mesh.set_meta(side, skin.reduce(func(a, b): return a + b, Vector3.ZERO) / skin.size())
		print("fist ", side, " ", mesh.get_meta(side), " of ", skin.size())


static func _pack(t: Texture2D, rich: float) -> Texture2D:
	var img := t.get_image()
	if img.is_compressed():
		img.decompress()
	if img.get_width() > SKIN:
		img.resize(SKIN, SKIN, Image.INTERPOLATE_LANCZOS)
	if rich != 1.0:      # only what is dull: a vivid colour is copied right, and pushing it turned a brown bugbear red
		var plain := img.duplicate() as Image
		img.adjust_bcs(1.0, 1.1, rich)
		for y in img.get_height():
			for x in img.get_width():
				var c := plain.get_pixel(x, y)
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(c, smoothstep(0.4, 0.65, c.s) * smoothstep(0.05, 0.2, c.v)))
	img.generate_mipmaps()
	var p := PortableCompressedTexture2D.new()
	p.keep_compressed_buffer = true      # or it saves empty, and the figure is bright pink
	p.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSY, false, 0.9)
	return p


## An animal is painted from its front quarter and can come back standing at that angle:
## the degrees that bring the nearer end of its body to the front. 0 for a round one.
## Nothing here checks front from back. The sculptor had it right for 45 of the first 50
## and 4 of 4 after that, and comparing each figure with its painting (outline and colour,
## 72 views) spoiled as many good ones as it saved.
static func straighten(pos: PackedVector3Array) -> float:
	var mid := Vector3.ZERO
	for p in pos:
		mid += p / pos.size()
	var xx := 0.0
	var zz := 0.0
	var xz := 0.0
	for p in pos:
		xx += (p.x - mid.x) ** 2
		zz += (p.z - mid.z) ** 2
		xz += (p.x - mid.x) * (p.z - mid.z)
	var spread := sqrt((xx - zz) ** 2 + 4.0 * xz * xz)
	if xx + zz + spread < 1.7 * (xx + zz - spread):       # hardly longer than wide: a crab
		return 0.0
	return wrapf(rad_to_deg(0.5 * atan2(2.0 * xz, xx - zz)) - 90.0, -90.0, 90.0)
