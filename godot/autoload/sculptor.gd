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

var world := ""               # whose creatures are being made
var line := ""                # what is happening, for the page to show
var _todo: Array = []
var _pid := -1
var _running := false
var _failed := {}             # "world/slug" -> tries that came to nothing


## Where the sculptor is installed, or "" when this PC has none.
func kit() -> String:
	var here := OS.get_executable_path().get_base_dir()
	for dir in [here.path_join("trellis"), here.path_join("../assets-cc0/trellis"),
			ProjectSettings.globalize_path("res://").path_join("../assets-cc0/trellis")]:
		if FileAccess.file_exists(dir.path_join("bin/trellis-cli.exe")) and FileAccess.file_exists(dir.path_join("models/shape_flow_512.gguf")):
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
	return not _todo.is_empty() and (world_id == "" or world == world_id)


func finish(world_id: String) -> void:
	for k in _failed.keys():                  # asked again: try the stubborn ones again too
		if str(k).begins_with(world_id + "/"):
			_failed.erase(k)
	world = world_id
	_todo = left(world_id)
	_say("")
	if not _running:
		_run()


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
		var e: Dictionary = _todo[0]
		var w := world
		var got := await _make(w, e)
		if got == "rested" or _todo.is_empty() or _todo[0] != e:
			continue
		if got == "":
			_todo.pop_front()
		else:
			var id := "%s/%s" % [w, e["slug"]]
			_failed[id] = int(_failed.get(id, 0)) + 1
			print("Sculptor: %s, try %d: %s" % [id, _failed[id], got])
			Art.forget(picture_key(w, str(e["slug"])))      # a new picture is a new chance
			if got == "no painter" or _failed[id] >= TRIES:
				_todo.pop_front()
		changed.emit()
	Art.aside = false
	_running = false
	_say("")


## "" when the figure is saved, "rested" when the card was wanted, else what went wrong.
func _make(w: String, e: Dictionary) -> String:
	var slug := str(e["slug"])
	var nm := str(e.get("name", slug))
	if FileAccess.file_exists(figure_path(w, slug)):
		return ""
	var key := picture_key(w, slug)
	if not Art.has_art(key):
		_say("Painting %s" % nm)
		Services.ensure_engine()
		if not await Services.warm_art(120.0):
			return "no painter"
		Art.request(key, prompt_for(e, WorldSkin.family_for_id(w)), {"profile": "portrait", "lane": Art.Lane.NOW})
		while Art.status(key) in ["queued", "painting"]:
			await get_tree().create_timer(0.3).timeout
		if not Art.has_art(key):
			return "no picture"
		changed.emit()
	Art.aside = true                   # one tenant on the card at a time
	while Art._painting != "":
		await get_tree().create_timer(0.3).timeout
	if not _free_now() or _todo.is_empty():
		Art.aside = false
		return "rested"
	_say("Sculpting %s" % nm)
	var bench := ProjectSettings.globalize_path("user://sculpting")
	DirAccess.make_dir_recursive_absolute(bench)
	var raw := bench.path_join("raw.glb")
	DirAccess.remove_absolute(raw)
	var dir := kit()
	_pid = OS.create_process(dir.path_join("bin/trellis-cli.exe"), ["-i", ProjectSettings.globalize_path(Art.path_for(key)), "-o", raw,
		"-m", dir.path_join("models"), "--res", "512", "--webp", "off", "--require-gpu"])
	if _pid <= 0:
		Art.aside = false
		return "the sculptor did not start"
	var mine := _pid
	var t := 0.0
	while OS.is_process_running(mine):
		if not _free_now() or _todo.is_empty() or t > LONGEST:
			OS.kill(mine)
		await get_tree().create_timer(0.5).timeout
		t += 0.5
	Art.aside = false
	_pid = -1
	if not _free_now() or _todo.is_empty():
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
	return "" if DirAccess.rename_absolute(small, dst) == OK else "could not save it"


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
const VESSEL := "The whole ship, its bow towards the viewer, seen from the front and a little above, solid thick chunky parts, sails furled, nobody aboard, no water"
const POSE := {"giant-rat": BEAST, "wolf": BEAST, "giant-spider": BEAST, "young-dragon": BEAST, "razor-gull": FLYER,
	"scav-drone-cyber": DRONE, "security-mech-cyber": MACHINE, "serpent": COILED, "horror": RESTING, "slime": RESTING, "specter": AFLOAT}
const LOOK := {"cyber": "cyberpunk", "space": "science fiction", "everyday": "present-day film", "steam": "steampunk",
	"horror": "gothic horror", "norse": "norse saga"}


static func pose_for(e: Dictionary) -> String:
	var said := (" %s %s " % [e.get("name", ""), e.get("desc", "")]).to_lower()
	if said.contains(" ship ") or said.contains(" galleon ") or said.contains(" vessel "):
		return VESSEL              # a haunted one: worlds by the sea invent these
	return POSE.get(Board.shape_of(e), STAND)


static func prompt_for(e: Dictionary, family: String) -> String:
	var what := str(e.get("desc", e.get("name", "a creature"))).strip_edges().trim_suffix(".")
	# What comes last says what it does, and to whom: "..., creating phantom ships that lure
	# real prey" paints ships.
	var cut := what.rfind(", ")
	if cut > 0 and what.left(cut).split(" ").size() >= 5:
		what = what.left(cut)
	return ("One %s: %s. %s, menacing. Highly detailed realistic %s design, rich natural colours, soft even studio light. " +
		"A single figure alone, centred, on a plain flat light grey background, no ground, no scenery, no smoke, no text.") % [
		str(e.get("name", "creature")), what, pose_for(e), LOOK.get(family, "dark fantasy")]
