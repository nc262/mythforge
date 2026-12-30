extends Node
## Sculptor: turns the creatures of a world into figures of their own, on this PC.
##
## One creature at a time: its painting, then trellis.cpp in a process of its own, then
## figure_maker.gd. The result is `figures/<slug>.res` in the world's package, which the
## board looks for before it borrows a body. Why it is built so: docs/Creation.md.
##
## It works only at the menu and only while the storyteller is quiet, because all three
## share one card. A sculpt cannot be paused, so starting to play ends it, and it is
## begun again another time. Nothing is lost but a minute.

signal changed

const Maker := preload("res://scripts/figure_maker.gd")
const Board := preload("res://scenes/combat/board_3d.gd")
const TRIES := 3
const LONGEST := 900.0        # seconds for one sculpt, on a slow card

## The light set (docs/Creation.md). All of them, or it is still arriving.
const MODELS := ["dinov3", "birefnet", "ss_flow", "ss_dec", "shape_flow_512", "shape_dec", "tex_flow_512", "tex_dec"]

var line := ""                # what is happening, for the page to show
var _todo: Array = []         # [world id, creature, make it even if it has one]
var _pid := -1
var _running := false
var _failed := {}             # "world/slug" -> tries that came to nothing


## Where the sculptor is installed, or "" when this PC has none.
func kit() -> String:
	var here := OS.get_executable_path().get_base_dir()
	for dir in [here.path_join("trellis"), here.path_join("../assets-cc0/trellis"),
			ProjectSettings.globalize_path("res://").path_join("../assets-cc0/trellis")]:
		if FileAccess.file_exists(dir.path_join("bin/trellis-cli.exe")) and MODELS.all(func(m): return FileAccess.file_exists(dir.path_join("models/%s.gguf" % m))):
			return dir.simplify_path()
	return ""


func figure_path(world_id: String, slug: String) -> String:
	return "%s/figures/%s.res" % [Compiler.world_dir(world_id), slug.validate_filename()]


func picture_key(world_id: String, slug: String) -> String:
	return "figure-%s-%s" % [world_id.validate_filename(), slug]


## Creatures of this world still wearing a borrowed body.
func left(world_id: String) -> Array:
	return Compiler.creatures_for(world_id).filter(func(e): return e is Dictionary and str(e.get("slug", "")) != "" \
		and not FileAccess.file_exists(figure_path(world_id, str(e["slug"]))) \
		and int(_failed.get("%s/%s" % [world_id, e["slug"]], 0)) < TRIES)


func working(world_id := "") -> bool:
	return _todo.any(func(j): return world_id == "" or j[0] == world_id)


## Is this one being made, or waiting its turn?
func making(world_id: String, slug: String) -> bool:
	return _todo.any(func(j): return j[0] == world_id and str(j[1]["slug"]) == slug)


func finish(world_id: String) -> void:
	for k in _failed.keys():                  # asked again: try the stubborn ones again too
		if str(k).begins_with(world_id + "/"):
			_failed.erase(k)
	for e in left(world_id):
		if not making(world_id, str(e["slug"])):
			_todo.append([world_id, e, false])
	_say("")
	if not _running:
		_run()


## This one next, whether or not it has a figure. The old one stays until the new one is done.
func make(world_id: String, e: Dictionary) -> void:
	_failed.erase("%s/%s" % [world_id, e["slug"]])
	if not making(world_id, str(e["slug"])):
		_todo.insert(mini(1, _todo.size()), [world_id, e, true])
	_say(line)
	if not _running:
		_run()


## Not this one after all.
func leave(world_id: String, slug: String) -> void:
	var mine: bool = making(world_id, slug) and str(_todo[0][1]["slug"]) == slug and _todo[0][0] == world_id
	_todo = _todo.filter(func(j): return j[0] != world_id or str(j[1]["slug"]) != slug)
	if mine:
		rest()
	_say(line)


func stop() -> void:
	_todo.clear()
	rest()
	_say("")


## The card is wanted by somebody else, now. The loop sees its process gone and waits.
func rest() -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_pid = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		rest()


func _say(s: String) -> void:
	line = s
	changed.emit()


func _free_now() -> bool:
	var page := get_tree().current_scene
	return page != null and page.scene_file_path.ends_with("main_menu.tscn") and not LocalGM._busy and not LocalGM._json_busy


func _run() -> void:
	_running = true
	while not _todo.is_empty():
		if not _free_now():
			await get_tree().create_timer(1.0).timeout
			continue
		var job: Array = _todo[0]
		var w: String = job[0]
		var e: Dictionary = job[1]
		var got := await _make(job)
		if got == "rested" or not _todo.has(job):
			continue
		if got == "":
			_todo.erase(job)
		else:
			var id := "%s/%s" % [w, e["slug"]]
			_failed[id] = int(_failed.get(id, 0)) + 1
			print("Sculptor: %s, try %d: %s" % [id, _failed[id], got])
			Art.forget(picture_key(w, str(e["slug"])))      # a new picture is a new chance
			if got == "no painter" or _failed[id] >= TRIES:
				_todo.erase(job)
		changed.emit()
	Art.aside = false
	_running = false
	_say("")


## A picture to make it from; a new one each time it is asked. → "", or what went wrong.
func paint(w: String, e: Dictionary) -> String:
	var key := picture_key(w, str(e["slug"]))
	Services.ensure_engine()
	if not await Services.warm_art(120.0):
		return "no painter"
	Art.forget(key)
	Art.request(key, prompt_for(e, WorldSkin.family_for_id(w)), {"profile": "portrait", "lane": Art.Lane.NOW, "seed": randi() % 1000000})
	while Art.status(key) in ["queued", "painting"]:
		await get_tree().create_timer(0.3).timeout
	if not Art.has_art(key):
		return "no picture"
	# Its face in the book and the turn order, too. The compiler paints one for its own.
	var face := "%s/art/creatures/%s.png" % [Compiler.world_dir(w), str(e["slug"]).validate_filename()]
	if bool(e.get("made", false)) or not FileAccess.file_exists(face):
		DirAccess.make_dir_recursive_absolute(face.get_base_dir())
		DirAccess.copy_absolute(Art.path_for(key), face)
		Compiler._tex_cache.erase(face + "@320")
	changed.emit()
	return ""


## "" when the figure is saved, "rested" when the card was wanted, else what went wrong.
func _make(job: Array) -> String:
	var w: String = job[0]
	var e: Dictionary = job[1]
	var slug := str(e["slug"])
	var nm := str(e.get("name", slug))
	if FileAccess.file_exists(figure_path(w, slug)) and not job[2]:
		return ""
	var key := picture_key(w, slug)
	if not Art.has_art(key):
		_say("Painting %s" % nm)
		var no := await paint(w, e)
		if no != "":
			return no
	Art.aside = true                   # one tenant on the card at a time
	while Art._painting != "":
		await get_tree().create_timer(0.3).timeout
	if not _free_now() or not _todo.has(job):
		Art.aside = false
		return "rested"
	_say("Sculpting %s" % nm)
	var bench := ProjectSettings.globalize_path("user://sculpting")
	DirAccess.make_dir_recursive_absolute(bench)
	var raw := bench.path_join("raw.glb")
	DirAccess.remove_absolute(raw)
	var dir := kit()
	_pid = OS.create_process(dir.path_join("bin/trellis-cli.exe"), ["-i", ProjectSettings.globalize_path(Art.path_for(key)), "-o", raw,
		"-m", dir.path_join("models"), "--res", "512", "--webp", "off", "--require-gpu", "--seed", str(randi() % 1000000)])
	if _pid <= 0:
		Art.aside = false
		return "the sculptor did not start"
	var mine := _pid
	var t := 0.0
	while OS.is_process_running(mine):
		if not _free_now() or not _todo.has(job) or t > LONGEST:
			OS.kill(mine)
		await get_tree().create_timer(0.5).timeout
		t += 0.5
	Art.aside = false
	_pid = -1
	if not _free_now() or not _todo.has(job):
		return "rested"
	if not FileAccess.file_exists(raw):
		return "the sculptor made nothing in %.0f s" % t
	_say("Finishing %s" % nm)
	var small := "user://sculpting/%s.res" % slug.validate_filename()
	var task := Thread.new()
	task.start(func(): return Maker.slim(raw, small, 0.0, 200000, pose_for(e) == BEAST))
	while task.is_alive():
		await get_tree().process_frame
	if not task.wait_to_finish():
		return "not a usable figure"
	var dst := figure_path(w, slug)
	DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
	print("Sculptor: %s/%s in %.0f s" % [w, slug, t])
	if DirAccess.rename_absolute(small, dst) != OK:
		return "could not save it"
	ResourceLoader.load(dst, "", ResourceLoader.CACHE_MODE_REPLACE)       # or the board keeps the old one
	return ""


## Its other side to the front, for good: a quarter turn. The sculptor gets one in ten wrong.
func turn(world_id: String, slug: String) -> void:
	var p := figure_path(world_id, slug)
	var part := p.trim_suffix(".res") + ".part.res"
	if Maker.quarter(p, part):
		DirAccess.rename_absolute(part, p)
		ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_REPLACE)
	elif FileAccess.file_exists(part):
		DirAccess.remove_absolute(part)
	changed.emit()

# ── The picture a figure is made from ───────────────────────────────────────
## Thick, separate limbs, all in view: the sculptor guesses what it cannot see, and loses
## what is thin. Learned one figure at a time in scripts/paint_foe.py.
const STAND := "Full body from head to toe, standing, seen from the front, limbs and weapon held clear of the body"
const BEAST := "The whole animal, all its feet flat on the floor, seen from the front quarter, natural animal anatomy, no clothes, no weapon"
const FLYER := "The whole creature in the air, both wings spread wide and held level, seen from the front and a little above, legs tucked in"
const DRONE := "The whole flying machine in the air, seen from the front and a little above, solid thick chunky parts, its fans closed round discs, no thin wires, no legs"
const MACHINE := "The whole machine standing on a flat floor, all its legs in view, seen from the front quarter and a little above, solid thick chunky parts, nobody in it, no thin wires"
const COILED := "The whole creature, its thick body coiled once on a flat floor, the thin pointed end of its tail lying on the floor in front of the coil, its smooth raised neck and head facing the viewer"
const RESTING := "The whole creature resting on a flat floor, all of it in view, its limbs spread apart, seen from the front and a little above"
const AFLOAT := "The whole figure floating upright, seen from the front, one solid piece from head to hem, arms held a little out from the body"
const KIND := "The whole creature, standing the way its kind stands, every limb in view and held apart, seen from the front"
const VESSEL := "The whole ship, its bow towards the viewer, seen from the front and a little above, solid thick chunky parts, sails furled, nobody aboard, no water"
const POSE := {"giant-rat": BEAST, "wolf": BEAST, "giant-spider": BEAST, "young-dragon": BEAST, "razor-gull": FLYER,
	"scav-drone-cyber": DRONE, "security-mech-cyber": MACHINE, "serpent": COILED, "horror": RESTING, "slime": RESTING, "specter": AFLOAT,
	"ogre": KIND}               # what shape_of says when no word gave it a shape
const LOOK := {"cyber": "cyberpunk", "space": "science fiction", "everyday": "present-day film", "steam": "steampunk",
	"horror": "gothic horror", "norse": "norse saga"}


static func pose_for(e: Dictionary) -> String:
	var said := (" %s %s " % [e.get("name", ""), e.get("desc", "")]).to_lower()
	if said.contains(" ship ") or said.contains(" galleon ") or said.contains(" vessel "):
		return VESSEL              # a haunted one: worlds by the sea invent these
	return POSE.get(Board.shape_of(e), STAND)


static func prompt_for(e: Dictionary, family: String) -> String:
	var what := str(e.get("desc", e.get("name", "a creature"))).strip_edges().trim_suffix(".")
	# The model ends on what it does, and to whom: "..., creating phantom ships that lure real
	# prey" paints ships. The player's own words are all meant: "..., with a crown of candles".
	var does := RegEx.create_from_string(", (\\w+ing|its|that|as if)\\b[^,]*$").search(what)
	if does != null and not bool(e.get("made", false)):
		what = what.left(does.get_start())
	return ("One %s: %s. %s, menacing. Highly detailed realistic %s design, rich natural colours, soft even studio light. " +
		"A single figure alone, centred, on a plain flat light grey background, no ground, no scenery, no smoke, no text.") % [
		str(e.get("name", "creature")), what, pose_for(e), LOOK.get(family, "dark fantasy")]
