extends Node
## Kit: the rest of the game. Setup brings the game itself; the storyteller, the worlds,
## the painter and the sculptor (20 GB) are fetched from here, behind one bar.
##
## What and from where is `data/kit.json`: exact size, SHA-256, and an address that names one
## version. The order there is the order they come in, so the game can be played after the
## first quarter. Each file grows as `<name>.part` and takes its real name only once it is
## whole and checked, so a file that exists is a file that works. Within the painter and the
## sculptor the program comes last, for the same reason.
##
## curl does the fetching: it ships with Windows, picks a half file up where it stopped, and
## runs beside the game instead of in it. Why not Setup itself: docs/Creation.md.

signal changed

const LIST := "res://data/kit.json"
const SAYS := {"story": "the storyteller", "worlds": "the worlds", "voice": "voice input",
	"painter": "the painter", "sculptor": "the sculptor"}

var root := ""                # where the game is installed; "" fetches nothing (the editor)
var parts: Array = []
var on := false
var line := ""                # what is happening, for the player
var wait := 2.0               # seconds before trying a broken line again; it grows
var _pid := -1
var _now := {}                # the part on its way
var _spoiled := {}            # address -> times it came damaged
var _speed := 0.0
var _seen := 0
var _seen_at := 0


func _ready() -> void:
	if not OS.has_feature("editor"):
		root = OS.get_executable_path().get_base_dir()
	parts = JSON.parse_string(FileAccess.get_file_as_string(LIST))
	var cfg := ConfigFile.new()
	cfg.load(Api.SETTINGS_FILE)
	if root != "" and not Api.test_mode and bool(cfg.get_value("settings", "kit_on", false)):
		start.call_deferred()      # it was on its way when the game was closed


func place(p: Dictionary) -> String:
	return ProjectSettings.globalize_path(str(p["to"]).replace("app://", root + "/"))


## Is it here, from this list or from anywhere the game would find it?
func have(p: Dictionary) -> bool:
	if FileAccess.file_exists(place(p)):
		return true
	match str(p["what"]):
		"narrator": return not LocalGM.chat_models().is_empty()
		"memory": return LocalMemory.embed_model_file() != ""
		"voice": return LocalGM.stt_model_file() != ""
		"world": return Compiler._zips.has(str(p["to"]).get_file().get_basename())
		"painter": return Services.painter_elsewhere()
		"sculptor": return Sculptor.kit() != ""
	return false


func missing() -> Array:
	return [] if root == "" else parts.filter(func(p): return not have(p))


func left() -> int:
	return missing().reduce(func(n, p): return n + int(p["size"]) - _got(p), 0)


## What is left, the worlds once more (they are unpacked too), and a little air.
func _room_for() -> int:
	return missing().reduce(func(n, p): return n + (int(p["size"]) if p["what"] == "world" else 0), left() + 1_000_000_000)


func total() -> int:
	return parts.reduce(func(n, p): return n + int(p["size"]), 0)


## Is something half here?
func begun() -> bool:
	return missing().any(func(p): return _got(p) > 0)


## Can a story be told yet? The one thing nothing else can stand in for.
func story_coming() -> bool:
	return missing().any(func(p): return p["what"] == "narrator")


func _got(p: Dictionary) -> int:
	var f := FileAccess.open(place(p) + ".part", FileAccess.READ)
	return mini(f.get_length(), int(p["size"])) if f != null else 0


## Seconds to go at the speed of late, or -1 when that cannot be said.
func seconds_left() -> int:
	return int(left() / _speed) if on and _speed > 1000.0 else -1


func start() -> void:
	if on or root == "":
		return
	on = true
	_spoiled.clear()
	_remember(true)
	_run()


func pause() -> void:
	on = false
	_remember(false)
	_kill()
	_say("")


func _remember(yes: bool) -> void:
	if Api.test_mode:
		return
	var cfg := ConfigFile.new()
	cfg.load(Api.SETTINGS_FILE)
	cfg.set_value("settings", "kit_on", yes)
	cfg.save(Api.SETTINGS_FILE)


func _kill() -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_pid = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		_kill()


func _say(s: String) -> void:
	line = s
	changed.emit()


var _running := false

func _run() -> void:
	if _running:
		return
	_running = true
	var pause_for := wait
	while on:
		var todo := missing().filter(func(p): return int(_spoiled.get(p["url"], 0)) < 2)
		if todo.is_empty():
			break
		var room := DirAccess.open(root)
		if room != null and room.get_space_left() < _room_for():
			_say("Not enough room on this disk: it needs %.0f GB free." % (_room_for() / 1e9))
			on = false
			break
		_now = todo[0]
		var got := _got(_now)
		var wrong := await _fetch(_now)
		if wrong == "":
			pause_for = wait
			changed.emit()
			continue
		if not on:
			break
		print("Kit: %s: %s" % [place(_now).get_file(), wrong])
		if wrong == "damaged":
			_spoiled[_now["url"]] = int(_spoiled.get(_now["url"], 0)) + 1
			continue
		pause_for = wait if _got(_now) > got else minf(pause_for * 2.0, wait * 16.0)
		_say(wrong)
		await get_tree().create_timer(pause_for).timeout
	_running = false
	_now = {}
	_speed = 0.0
	if on:                         # nothing more it can do: all here, or what is left is no good
		on = false
		_remember(false)
		_say("" if missing().is_empty() else "Some files arrived damaged twice and were thrown away. Try again later.")
	else:
		changed.emit()


## "" when it is in its place, "damaged", or what to tell the player while we wait.
func _fetch(p: Dictionary) -> String:
	var to := place(p)
	var part := to + ".part"
	var size := int(p["size"])
	if DirAccess.make_dir_recursive_absolute(to.get_base_dir()) not in [OK, ERR_ALREADY_EXISTS]:
		return "The game's folder cannot be written to."
	if FileAccess.file_exists(part):
		# Windows will not rename a file somebody is writing: a second copy of the game, or
		# the curl of one that crashed. Two writers would ruin it.
		if DirAccess.rename_absolute(part, part + "2") != OK:
			return "Another copy of the game is fetching this."
		DirAccess.rename_absolute(part + "2", part)
	if _got(p) < size:
		_say("Fetching %s" % SAYS.get(p["brings"], p["brings"]))
		_pid = OS.create_process(OS.get_environment("SystemRoot").path_join("System32/curl.exe"), ["-sSL", "--fail",
			"--connect-timeout", "20", "--speed-limit", "1000", "--speed-time", "30", "-C", "-", "-o", part, str(p["url"])])
		if _pid <= 0:
			return "Windows could not start its own downloader (curl)."
		var mine := _pid
		_seen = left()
		_seen_at = Time.get_ticks_msec()
		while OS.is_process_running(mine):
			await get_tree().create_timer(0.5).timeout
			var ms := Time.get_ticks_msec() - _seen_at
			if ms > 2000:
				var now := left()
				_speed = lerpf(_speed, (_seen - now) * 1000.0 / ms, 1.0 if _speed == 0.0 else 0.3)
				_seen = now
				_seen_at = Time.get_ticks_msec()
			changed.emit()
		_pid = -1
		if not on:
			return "paused"
		match OS.get_process_exit_code(mine):
			0: pass
			22: return "The place this file lives is not answering. Trying again."
			23: return "The file could not be written. Is the disk full?"
			33, 36: DirAccess.remove_absolute(part)       # it cannot carry on from the middle: from the top
			_: return "Waiting for the internet."
	if _length(part) < size:
		return "The line broke. Carrying on."
	_say("Checking %s" % SAYS.get(p["brings"], p["brings"]))
	if await _aside(_sha.bind(part)) != str(p["sha256"]):
		DirAccess.remove_absolute(part)
		return "damaged"
	if p["what"] == "world":
		# Here and now, on the side. Left for later, the first press of "Begin a new adventure"
		# unpacked all six at once: Windows called the game "not responding" for half a minute.
		_say("Unpacking %s" % SAYS[p["brings"]])
		var id := to.get_file().get_basename()
		Compiler._unpacked[id] = true
		await _aside(Compiler._unpack_baked.bind(part, id))
	if p.get("unpack", false):
		if not _unpack(part, to):
			DirAccess.remove_absolute(part)
			return "damaged"
		DirAccess.remove_absolute(part)
	elif DirAccess.rename_absolute(part, to) != OK:
		return "The file could not be put in its place."
	if p["what"] == "world":
		Compiler.take_in(to)
	print("Kit: %s is here" % to.get_file())
	return ""


## Long work on a thread, while the game goes on.
func _aside(work: Callable) -> Variant:
	var task := Thread.new()
	task.start(work)
	while task.is_alive():
		await get_tree().process_frame
	return task.wait_to_finish()


func _length(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else 0


func _sha(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		h.update(f.get_buffer(8 << 20))
	return h.finish().hex_encode()


## Everything in the archive beside `to`, and `to` itself last.
func _unpack(zip: String, to: String) -> bool:
	var z := ZIPReader.new()
	if z.open(zip) != OK:
		return false
	var names := Array(z.get_files()).filter(func(n): return not str(n).ends_with("/"))
	names.sort_custom(func(a, b): return a.get_file() != to.get_file() and b.get_file() == to.get_file())
	if names.is_empty() or names[-1].get_file() != to.get_file():
		return false
	for n in names:
		if ".." in n:
			return false
		var f := FileAccess.open(to.get_base_dir().path_join(n.get_file()), FileAccess.WRITE)
		if f == null or not f.store_buffer(z.read_file(n)):
			return false
	return true
