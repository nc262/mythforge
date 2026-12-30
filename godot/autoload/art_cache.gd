extends Node
## Art — every generated image the game wears: world key art, hero and NPC
## portraits, item icons, battle-map underlays, parchment world maps. All
## painted once by the local image engine, cached in user://art/<key>.png.
## Keys: "<world_id>" · "hero-<cid>" · "npc-<slug>" · "item-<slug>" ·
## "map-<place-slug>" · "chart-<world_id>".

signal art_ready(key: String)

const WORLD_PROMPTS := {
	"embervale": "a candlelit fantasy valley village at dusk, timber inn glowing warm, misty hills, cinematic high fantasy establishing shot, no people, no text",
	"neonspire": "a rain-slick cyberpunk megacity street at night, neon cyan and magenta signs, towering spire, cinematic sci-fi establishing shot, no people, no text",
	"everyday": "a cozy corner cafe on a quiet city street at golden hour, warm window light, bicycles, slice of life illustration, no people, no text",
}

## EAS environments — the illustrated rooms the interface stands inside.
## One shared set today; per-world variants are a matrix row.
const ENV_PROMPTS := {
	"env-wartable": "a dungeon master's war room from a seated player's view: a massive candlelit oak war table covered with a huge parchment campaign map, miniature armies, brass compass, quills, ink pots, dripping wax seals, open books, scattered dice, old letters, a sheathed sword leaning on the table, a storm through leaded windows behind, dust floating in warm candlelight, volumetric light, ultra detailed fantasy interior illustration, no people, no text",
	"env-forge": "inside an ancient mythic forge: molten metal glowing in stone channels, a great anvil at center, faint glowing runes floating in the air, chains and ancient statues in shadow, weapons displayed on stone walls like museum pieces, sparks rising, volumetric orange light against deep blue darkness, ultra detailed fantasy interior illustration, no people, no text",
	"env-pack": "an opened leather adventurer's travel pack laid on a wooden camp table, worn leather folds and loosened brass buckles, canvas stretched open, small potion bottles, coiled rope, scattered gold coins, a folded map, warm lantern light, ultra detailed fantasy still life illustration, slightly top-down view, no people, no text",
	"env-merchant": "a fantasy merchant's stall interior: worn wood shelves and crates, hanging lanterns, a brass coin scale, folded rich fabrics, displayed weapons and curios, coin stacks, warm lamplight and deep shadow, ultra detailed fantasy interior illustration, no people, no text",
	"env-journal": "a large open leather-bound journal on a candlelit desk, aged parchment pages with handwritten margins and small ink illustrations, ribbon bookmarks, red wax seals, an ink pot and quill beside it, warm candlelight, ultra detailed fantasy still life illustration, slightly top-down view, no people, no text",
	"env-maptable": "an ancient cartographer's table seen from above: dark oak surface, brass compass and dividers, red wax route markers, pinned notes, a magnifying lens, a guttering candle at the corner, ultra detailed fantasy still life illustration, no people, no text",
	"env-fireside": "a warm fireside corner of a tavern at night: two chairs across a small wooden table, crackling fireplace, candlelight, shelves of books and portraits on the wall, rich shadow and amber light, ultra detailed fantasy interior illustration, no people, no text",
}

## The opening cinematic's four genre panoramas (menu boot sequence).
const CINE_PROMPTS := {
	"cine-fantasy": "a dragon flying over misty mountains, ancient castles, deep forests and ruined towers at dawn, epic fantasy panorama, cinematic wide establishing shot, volumetric light, ultra detailed digital painting, no text",
	"cine-neonspire": "a glowing holographic dragon projection soaring between neon skyscrapers of a rain-slick cyberpunk megacity at night, cyan and magenta light, cinematic wide establishing shot, ultra detailed digital painting, no text",
	"cine-everyday": "a peaceful suburban street at golden sunset, warm glowing homes, big trees, bicycles on the sidewalk, quiet empty street, cinematic wide establishing shot, ultra detailed digital painting, no text",
	"cine-space": "a deep space vista with glowing nebulae, a vast orbital station and distant cruisers, far shimmering civilizations, cinematic wide establishing shot, ultra detailed digital painting, no text",
}

var _generating := {}
var _round_cache := {}   # key -> circular-masked ImageTexture
var _tex_cache := {}     # key -> ImageTexture (avoid re-reading disk every frame)
var _queue: Array = []   # [{key, prompt, size}] — one generation at a time
var _pumping := false

## A2 — the generative-art pipeline. A manifest (key → {size, used}) records what
## exists; a per-asset .json sidecar records how it was made.
##
## THE PAINTINGS ARE PERMANENT. There used to be a 700 MB LRU that deleted the
## least-recently-used art to stay under budget, justified by "evicted art
## self-heals: the next ensure(key, prompt) simply repaints it". That is not
## true, and the same function said so four paragraphs further down —
## "destroys art the player already waited for".
##
## Three things settle it:
##   · NOTHING REGENERATES FROM A SIDECAR. Every reference to `_meta_path` in
##     this repo either writes one or deletes one. There is no restore path, so
##     eviction was never caching — it was deletion with a note attached.
##   · SOME ART CANNOT BE REMADE EVEN IN PRINCIPLE. A hero's portrait is copied
##     from `heroprev`, a shared scratch key the next forging overwrites. Once
##     evicted, that face is gone for good; `heroes.json` on this machine has a
##     hero pointing at a file the LRU took.
##   · 700 MB IS ~520 PAINTINGS. Warming six worlds makes 273. The ceiling was
##     two warm runs away, and this is a game whose whole premise is its art.
##
## The repo had already reasoned its way here for tiles and never generalised it:
## "it is a one-way door — the detail cannot come back without another GPU pour.
## Keep the pixels." Disk is the cheapest thing in the stack. Keep all of them.
##
## A runaway generator is still real (R10 queued 1.3 GB of tiles), so the total
## is still watched — but the answer to runaway growth is to SHOUT, never to
## delete work the player waited minutes for.
const ART_WARN_BYTES := 10 * 1024 * 1024 * 1024   # ~10 GB — a loop, not a player
var _manifest := {}
var _manifest_loaded := false


## Terrain tiles are a shipped asset library, not per-playthrough art, so they
## live outside the LRU entirely.
##
## RCA (R10): the tile pour queued 753 tiles at ~1.6 MB each — ~1.3 GB against a
## 700 MB budget. Every finished tile evicted an older one, so the pour ran for
## hours at 17 s/tile with net zero growth and could never finish. Before it
## reached that equilibrium it had evicted *every other painting in the game*:
## hero portraits, battle maps, item art, all of it. LRU is right for art a
## playthrough accumulates; it is wrong for a fixed library that must all be
## present at once.
## Tiles are stored at whatever the model produced (1024). Downsampling them to
## "just enough for a grid cell" was a false economy: it saves ~1.2 GB on a
## machine where disk is the cheapest thing in the stack, and it is a one-way
## door — the detail cannot come back without another GPU pour. Keep the pixels.
const TILE_DIR := "user://tiles"


func _is_tile(key: String) -> bool:
	return key.begins_with("tile-")


func _dir_for(key: String) -> String:
	return TILE_DIR if _is_tile(key) else "user://art"


func path_for(key: String) -> String:
	return "%s/%s.png" % [_dir_for(key), key.validate_filename()]


func _meta_path(key: String) -> String:
	return "%s/%s.json" % [_dir_for(key), key.validate_filename()]


func _load_manifest() -> void:
	if _manifest_loaded:
		return
	_manifest_loaded = true
	if FileAccess.file_exists("user://art/manifest.json"):
		var p = JSON.parse_string(FileAccess.get_file_as_string("user://art/manifest.json"))
		if p is Dictionary:
			_manifest = p
	# Bring any art already on disk (pre-manifest) under management — oldest first.
	var d := DirAccess.open("user://art")
	if d != null:
		for fn in d.get_files():
			if fn.ends_with(".png"):
				var k := fn.trim_suffix(".png")
				if not _manifest.has(k):
					_manifest[k] = {"size": _file_size(path_for(k)), "used": 0.0}


func _save_manifest() -> void:
	DirAccess.make_dir_recursive_absolute("user://art")
	var f := FileAccess.open("user://art/manifest.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_manifest))
		f.close()


func _file_size(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return 0
	var n := int(f.get_length())
	f.close()
	return n


## Record a freshly-generated asset in the manifest, then enforce the budget.
func _note_asset(key: String) -> void:
	if _is_tile(key):
		return   # library asset — never evicted, never counted against the budget
	_load_manifest()
	_manifest[key] = {"size": _file_size(path_for(key)), "used": Time.get_unix_time_from_system()}
	_save_manifest()
	_enforce_budget()


## Mark an asset recently used, so the LRU keeps what's on screen.
func _touch(key: String) -> void:
	_load_manifest()
	if _manifest.has(key):
		_manifest[key]["used"] = Time.get_unix_time_from_system()


## The regeneration record beside each painting: how it was made.
func _write_sidecar(key: String, job: Dictionary, r: Dictionary) -> void:
	var meta := {
		"prompt": str(job.get("prompt", "")), "size": str(job.get("size", "")),
		"world": GameState.world_id(), "created": Time.get_datetime_string_from_system(),
		"seed": r.get("seed"), "model": r.get("model"), "workflow": r.get("workflow"),
		"negative": r.get("negative_prompt", r.get("negative")),
	}
	var f := FileAccess.open(_meta_path(key), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta))
		f.close()


var size_warned := false


## What the paintings weigh. Public because a number nothing can read is a number
## nobody will ever see.
func art_bytes() -> int:
	_load_manifest()
	var total := 0
	for k in _manifest:
		total += int(_manifest[k].get("size", 0))
	return total


## Watch the total; DELETE NOTHING. The old version of this evicted the
## least-recently-used paintings to stay under 700 MB, and the only symptom a
## player could see was that their hero's portrait had quietly stopped existing.
## A runaway generator is still worth catching — R10 queued 753 tiles, ~1.3 GB —
## so say so once, loudly, and leave every file where it is.
func _enforce_budget() -> void:
	if size_warned:
		return
	var total := art_bytes()
	if total <= ART_WARN_BYTES:
		return
	size_warned = true
	push_warning(("art is %.1f GB across %d paintings, past the %d GB mark. Nothing has been " +
		"deleted and nothing will be — but this is far more than play produces, so something " +
		"is probably generating in a loop.")
		% [total / 1073741824.0, _manifest.size(), ART_WARN_BYTES / 1073741824])


func has_art(key: String) -> bool:
	return key != "" and FileAccess.file_exists(path_for(key))


func texture_for(key: String) -> ImageTexture:
	_touch(key)
	if _tex_cache.has(key):
		return _tex_cache[key]
	if not has_art(key):
		return null
	var img := Image.load_from_file(path_for(key))
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


## A circular-alpha version (tokens, avatars). Cached in memory.
func round_tex(key: String, size := 128) -> ImageTexture:
	_touch(key)
	if _round_cache.has(key):
		return _round_cache[key]
	if not has_art(key):
		return null
	var img := Image.load_from_file(path_for(key))
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_RGBA8)
	# Center-crop square, resize, punch a circle.
	var side := mini(img.get_width(), img.get_height())
	img = img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
	img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	var r := size / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x - r + 0.5, y - r + 0.5).length()
			if d > r - 1.0:
				var px := img.get_pixel(x, y)
				px.a = clampf(r - d, 0.0, 1.0) * px.a
				img.set_pixel(x, y, px)
	var tex := ImageTexture.create_from_image(img)
	_round_cache[key] = tex
	return tex


# ═══ THE ART DIRECTOR ═══════════════════════════════════════════════════════
# The ONLY gateway to GPU generation (Director's ruling, playtest #1). No screen
# and no gameplay system may POST to /generate — enforced by a harness law.
#
# RCA that made this an engine subsystem rather than a helper: three call sites
# painted directly, two of them bypassing this queue, so a scene repaint ran
# CONCURRENTLY with a queued portrait on one GPU. Concurrent jobs on one engine
# are how the wrong picture lands in the wrong frame — the player saw a
# stranger's photograph in their scene slot. One door, always.
#
# Responsibilities: queueing · prioritization · cancellation · progress
# reporting · caching · callback routing.

## What the player is waiting on, in the order they feel it.
enum Lane {
	NOW = 0,    # they are looking at the empty frame right now
	SOON = 1,   # they will look at it in a moment (next scene, worn gear)
	IDLE = 2,   # backfill — menu key-art, warming the cache
}

## Generation PROFILES (docs/WorldCompiler.md): each content class gets the
## resolution it is actually seen at. That is the whole profile today — sd-server
## runs one checkpoint and cannot switch, and there is no matting step, so a
## `style` or `matte` field here would only record an intention nothing acts on.
const PROFILES := {
	"item":     {"size": "1024x1024"},
	"prop":     {"size": "512x512"},
	"scene":    {"size": "1024x1024"},
	"portrait": {"size": "1024x1024"},
	"showcase": {"size": "1024x1024"},
}
const DEFAULT_PROFILE := "scene"

signal art_progress(key: String, state: String)  # queued · painting · ready · failed · cancelled

var _cancelled := {}     # key → true, honoured before dispatch AND after the paint
var _callbacks := {}     # key → Array[Callable], routed to the requester only
var _owners := {}        # key → Node; if it dies before the paint lands, the job is moot
var _painting := ""      # the key currently on the GPU


## THE entry point. opts: {profile, size, lane, owner (Node), on_ready}.
## `profile` (item/prop/scene/portrait/showcase) picks the checkpoint, size and
## matting; an explicit `size` overrides the profile's. Re-requesting a queued
## key upgrades its lane and adds the callback rather than queueing twice.
func request(key: String, prompt := "", opts := {}) -> void:
	if key == "":
		return
	var cb = opts.get("on_ready")
	if has_art(key):
		if cb is Callable and cb.is_valid():
			cb.call(key)     # already painted — answer immediately, still routed
		return
	if prompt == "":
		prompt = world_prompt(key)   # the table first, then the world's own data
	if prompt == "":
		# SILENCE IS WHAT HID PY-15. This returned with no signal at all, so
		# `Art.ensure("saltmarsh")` looked like it worked and painted nothing for
		# as long as the world has existed. Say so.
		push_warning("ArtCache: nothing to paint for '%s' — no prompt given and none could be derived" % key)
		return
	if cb is Callable and cb.is_valid():
		var list: Array = _callbacks.get(key, [])
		list.append(cb)
		_callbacks[key] = list
	if opts.get("owner") is Node:
		_owners[key] = opts["owner"]
	_cancelled.erase(key)
	var lane: int = int(opts.get("lane", Lane.SOON))
	if _generating.get(key, false):
		_upgrade_lane(key, lane)   # someone now wants it sooner
		return
	var prof: Dictionary = PROFILES.get(str(opts.get("profile", DEFAULT_PROFILE)), PROFILES[DEFAULT_PROFILE])
	_generating[key] = true
	_queue.append({"key": key, "prompt": prompt, "lane": lane,
		"size": str(opts.get("size", prof["size"])),
		"negative": str(opts.get("negative", "")),
		"seed": int(opts.get("seed", -1))})       # without one, the same words paint the same picture
	_sort_queue()
	art_progress.emit(key, "queued")
	if not _pumping:
		_pump()


## Legacy/simple form kept deliberately — most callers just want a key painted.
func ensure(key: String, prompt := "", size := "1024x1024", front := false) -> void:
	request(key, prompt, {"size": size, "lane": Lane.NOW if front else Lane.IDLE})


func _sort_queue() -> void:
	_queue.sort_custom(func(a, b): return int(a.get("lane", Lane.SOON)) < int(b.get("lane", Lane.SOON)))


func _upgrade_lane(key: String, lane: int) -> void:
	for job in _queue:
		if str(job.get("key", "")) == key and lane < int(job.get("lane", Lane.SOON)):
			job["lane"] = lane
			_sort_queue()
			return


## Drop a pending job. The GPU can't be interrupted mid-paint, so a cancelled
## in-flight job still finishes and still CACHES (the work is paid for either
## way) — it just never calls back or announces itself.
func cancel(key: String) -> void:
	if key == "" or has_art(key):
		return
	_cancelled[key] = true
	_callbacks.erase(key)
	_owners.erase(key)
	for i in range(_queue.size() - 1, -1, -1):
		if str(_queue[i].get("key", "")) == key:
			_queue.remove_at(i)
			_generating[key] = false
			art_progress.emit(key, "cancelled")


## Everything a departing screen asked for. Nothing paints into a dead frame.
func cancel_for(owner: Node) -> void:
	for key in _owners.keys():
		if _owners[key] == owner:
			cancel(str(key))


## Honest state for anything that wants to show it: "" · queued · painting · ready
func status(key: String) -> String:
	if has_art(key):
		return "ready"
	if _painting == key:
		return "painting"
	return "queued" if _generating.get(key, false) else ""


## How much work is outstanding — for progress copy ("2 paintings ahead of you").
func pending() -> int:
	return _queue.size() + (1 if _painting != "" else 0)


## While the GM is mid-stream the GPU belongs to the narrator. The narrator and
## the image engine share one card, so `hold` pauses OUR queue for the length of
## a stream — measured: opening the shop enqueued ten icons at ~22–27 s each
## straight across a 53 s turn, and the player waited ~2 minutes for one reply.
##
## Pausing our own queue is the whole mechanism. There is no lever on the other
## side: sd-server has no unload API, and freeing its ~4.9 GB means stopping the
## process, which buys a ~25 s checkpoint reload per story beat — a worse trade
## than the contention it relieves.
var hold := false
var aside := false        # the sculptor has the card (autoload/sculptor.gd); it always gives it back
const HOLD_MAX := 180.0   # ponytail: safety valve — a stuck flag must never freeze art for good


## Where the pictures come from. stable-diffusion.cpp serves the OpenAI image API
## itself, so this is the whole client.
const IMAGE_SERVER := "http://127.0.0.1:8189"
const IMAGE_PATH := "/v1/images/generations"
const IMAGE_MODEL := "sd-cpp-local"
## THE ONLY ROUTE TO A NEGATIVE PROMPT. `/v1/images/generations` accepts no
## `negative_prompt` field at all — read from sdcpp's `routes_openai.cpp` at our
## pinned commit — while `/sdapi/v1/txt2img` does, and this file already speaks
## that dialect for img2img. Proven necessary by picture: the chart prompt was
## rewritten to DESCRIBE ("a plain unlabelled surface, bare of markings and
## lettering") instead of forbid, which fixed the ground and did nothing about
## lettering — brasshaven came back with a BRASSHAVEN cartouche, legend blocks
## down both sides and a decorative frame, all baked into the package the map
## draws pins on top of.
const T2I_PATH := "/sdapi/v1/txt2img"
## A chart is drawn ON. Anything that claims a position or an edge fights the
## pins and roads the engine puts over it — see the Atlas note about a chart that
## "draws a position it cannot honour".
const CHART_NEG := "text, letters, words, title, caption, cartouche, legend, key, label, signature, watermark, border, frame, ornate margin, torn paper edge, rolled scroll"


## One picture, one request. Measured: 8.7 s for 512x512 cold, base64 PNG in the
## response body.
##
## The payload is deliberately thin because the engine is: `steps` and `cfg` are
## launch flags sd-server ignores in the body, and it is started with a single
## .safetensors so it cannot switch checkpoints per style. Matting, regions and
## character-consistency adapters do not exist here. When any of them become
## possible they belong in this payload, as fields.
func _paint(prompt: String, size: String, negative := "", dice := -1) -> Dictionary:
	# The harnesses drive the real game headless and must not reach a GPU.
	if Api.test_mode:
		return {}
	var req := HTTPRequest.new()
	add_child(req)
	# A negative prompt means the A1111-shaped endpoint, because the OpenAI one
	# has no field for it. Same engine, same checkpoint, different dialect.
	var wh := size.split("x")
	var use_neg := (negative != "" or dice >= 0) and wh.size() == 2      # nor for a seed
	var path := T2I_PATH if use_neg else IMAGE_PATH
	var body := {}
	if use_neg:
		body = {"prompt": prompt, "negative_prompt": negative,
			"width": int(wh[0]), "height": int(wh[1])}
		if dice >= 0:
			body["seed"] = dice
	else:
		body = {"model": IMAGE_MODEL, "prompt": prompt, "n": 1, "size": size}
	var err := req.request(IMAGE_SERVER + path,
		PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST,
		JSON.stringify(body))
	if err != OK:
		req.queue_free()
		return {}
	var res: Array = await req.request_completed
	req.queue_free()
	if res[1] != 200:
		return {}
	var out = JSON.parse_string(res[3].get_string_from_utf8())
	if not (out is Dictionary):
		return {}
	# The two dialects answer differently: {"images":[b64]} vs {"data":[{b64_json}]}
	var b64 := ""
	if out.get("images") is Array and not out["images"].is_empty():
		b64 = str(out["images"][0])
	elif out.get("data") is Array and not out["data"].is_empty():
		b64 = str(out["data"][0].get("b64_json", ""))
	if b64 == "":
		return {}
	return {"bytes": Marshalls.base64_to_raw(b64), "prompt": prompt, "size": size,
		"model": IMAGE_MODEL, "workflow": "sd.cpp direct"}


func _pump() -> void:
	_pumping = true
	while not _queue.is_empty():
		var waited := 0.0
		while hold and waited < HOLD_MAX:
			await get_tree().create_timer(0.25).timeout
			waited += 0.25
		while aside:
			await get_tree().create_timer(0.25).timeout
		var job: Dictionary = _queue.pop_front()
		var key := str(job["key"])
		if _cancelled.get(key, false):
			_generating[key] = false
			continue
		_painting = key
		art_progress.emit(key, "painting")
		var r := await _paint(str(job["prompt"]), str(job["size"]), str(job.get("negative", "")), int(job.get("seed", -1)))
		_painting = ""
		_generating[key] = false
		var bytes: PackedByteArray = r.get("bytes", PackedByteArray())
		if bytes.is_empty():
			_finish(key, false)
			continue
		var img := Image.new()
		if img.load_png_from_buffer(bytes) != OK and img.load_jpg_from_buffer(bytes) != OK:
			_finish(key, false)
			continue
		DirAccess.make_dir_recursive_absolute(_dir_for(key))
		# Write, then rename. Killed mid-save, a truncated PNG would still satisfy
		# has_art() — and request() answers "already painted" from that check, so
		# the key would never repaint again. Under a temp name it just isn't there.
		var tmp := path_for(key) + ".part"
		if img.save_png(tmp) != OK:
			_finish(key, false)
			continue
		DirAccess.rename_absolute(tmp, path_for(key))
		_write_sidecar(key, job, r)  # A2: how it was made, for regeneration
		_note_asset(key)             # A2: manifest + LRU budget
		_tex_cache.erase(key)
		_round_cache.erase(key)
		_finish(key, true)
	_pumping = false


## Route the result: to the requester's callback first, then the world at large.
## A cancelled or orphaned job stays silent — its picture is cached for later,
## but nothing repaints for a screen that has already gone.
func _finish(key: String, ok: bool) -> void:
	var cbs: Array = _callbacks.get(key, [])
	_callbacks.erase(key)
	var owner = _owners.get(key)
	_owners.erase(key)
	if _cancelled.get(key, false):
		_cancelled.erase(key)
		art_progress.emit(key, "cancelled")
		return
	art_progress.emit(key, "ready" if ok else "failed")
	if not ok:
		return
	if owner != null and not is_instance_valid(owner):
		return                      # the frame it was for is gone
	for cb in cbs:
		if cb is Callable and cb.is_valid():
			cb.call(key)
	art_ready.emit(key)


# ── Prompt builders: one voice for each art family ──────────────────────────
func world_flavor() -> String:
	# A COMPILED world speaks for itself: its Style Guide's prompt_anchor is the
	# single clause appended to every image, and the strongest defence against
	# style drift (docs/WorldCompiler.md §11 R2). An uncompiled world falls back
	# to its deterministic family flavour (M-B).
	var anchor := Compiler.prompt_anchor(GameState.world_id())
	if anchor != "":
		return anchor
	return str(WorldSkin.skin_for_id(GameState.world_id()).get("flavor", {}).get("world", "high fantasy"))


## A subject's world-style phrase (character fashion, creature kind, item
## materials) from the World Style Guide — shapes generated art per world (A1).
func subject_style(kind: String) -> String:
	return str(WorldSkin.style_for_id(GameState.world_id()).get(kind, ""))


## UI-7 — THE WORLD'S FLAVOUR, WITH ITS LIGHTING TAKEN OUT, FOR ITEMS ONLY.
##
## `world_flavor()` carries medium AND atmosphere: embervale's is "high fantasy
## oil painting, candlelit". On a scene that is exactly right. On a 512 px item
## icon the atmosphere stops being lighting and becomes SUBJECT.
##
## Measured, one item, three prompts:
##   with "candlelit"          → a lit candle mounted on a sword hilt
##   with "candlelit" removed  → a blade (silhouette still wrong — see below)
##   plus a shape clause       → a correct short blade
##
## The compiler already knew: `_stage_parts` carries a note that appending the
## scene anchor "turned a sword into a lantern", and it stopped appending it.
## `ensure_item_icon` — the legacy per-name path — never got the same treatment.
##
## The first clause of a flavour is its MEDIUM ("high fantasy oil painting",
## "cyberpunk neon concept render"); what follows is the weather. An item wants
## the medium and nothing else.
func item_flavor() -> String:
	var full := world_flavor()
	var head := full.split(",")[0].strip_edges()
	return head if head != "" else full


## Role templates for non-fantasy skins: a room by what it's FOR, flavoured by
## the World Skin's setting, so a cyberpunk campaign gets a cyber war room, not
## a fantasy one (per-world EAS variants — the World Style Guide driving
## environment generation). Fantasy keeps its richly-authored ENV_PROMPTS.
##
## THE %s MUST REACH THE NOUNS, not just sit in front of them (PY-24). These read
## "a %s merchant's STALL interior: wares, CURIOS and coin on WORN SHELVES, warm
## LAMPLIGHT" — a pre-industrial scene with an adjective bolted on, so Neon Spire
## painted a wooden market stall and put it behind a counter selling Pulse Rifles
## for credits. Seen in a played session. `env-fireside` already had the right
## technique and is untouched: it asks for "a source of warmth and light" rather
## than a hearth, and lets the setting decide what that is. Say the FUNCTION of
## the room and the materials of the world; never name the furniture.
const ENV_ROLE := {
	"env-wartable": "a %s campaign war room seen from a seated player's view: a great table spread with a huge map, markers, plans, and the tools of command, dramatic focused light, dust in the air, ultra detailed interior illustration, no people, no text",
	"env-forge": "a %s place of making where heroes are equipped and created: the tools and energy of creation glowing against deep shadow, sparks of light, ultra detailed interior illustration, no people, no text",
	"env-pack": "one traveller's belongings from a %s setting, laid out on a surface: their carried gear and containers in that setting's own materials, focused light, ultra detailed still life, slightly top-down view, no people, no text",
	"env-merchant": "the inside of a %s place where goods are sold, seen from the customer's side: a service counter, stock racked and cased behind it, the light and materials of that setting, deep shadow, ultra detailed interior illustration, no people, no text",
	"env-journal": "a %s archive where the world's lore is kept and read: an open record on a desk under focused warm light, ultra detailed still life, slightly top-down view, no people, no text",
	"env-maptable": "a %s cartographer's table seen from above: a chart with route markers and instruments, a light at one corner, ultra detailed still life, no people, no text",
	"env-fireside": "a warm %s gathering corner: two seats across a small table, a source of warmth and light, rich shadow, ultra detailed interior illustration, no people, no text",
}


## The active skin's family scopes the cache key so each world keeps its own
## rooms; fantasy reuses the base key (and its authored art).
## Bumped when a skinned prompt changes, because the key is role+family and knows
## nothing about the words: without this, anyone who had already painted an
## `env-merchant-cyber` would keep the wooden stall for ever (PY-24). Fantasy is
## deliberately outside it — its keys and its authored art are untouched.
const ENV_SKIN_REV := 2


func env_resolved(base_key: String) -> String:
	var fam := WorldSkin.family_for_id(GameState.world_id())
	return base_key if fam == "fantasy" else "%s-%s-v%d" % [base_key, fam, ENV_SKIN_REV]


## The same idea as `env_resolved`, for every OTHER key whose PROMPT carries
## `world_flavor()` but whose KEY did not carry the world. Those keys collided:
## `race-tiefling.png` painted in Embervale was served straight back in
## Neonspire, because `has_art` hit and nothing in the key said which world had
## commissioned it. Fantasy stays unsuffixed — its files are already on disk and
## it was here first.
##
## Build keys through these, never by hand. The old inline `"item-" + nm` was
## written out in five places and that is precisely how three of them drifted.
func fam_key(base: String) -> String:
	var fam := WorldSkin.family_for_id(GameState.world_id())
	return base if fam == "fantasy" else "%s-%s" % [base, fam]


## The inverse, for the code that parses a key back into a slug.
func fam_base(key: String) -> String:
	for f in WorldSkin.FAMILIES:
		if str(f) != "fantasy" and key.ends_with("-" + str(f)):
			return key.trim_suffix("-" + str(f))
	return key


func item_key(nm: String) -> String:
	return fam_key("item-" + nm.to_lower().replace(" ", "-"))


func race_key(nm: String) -> String:
	return fam_key("race-" + nm.to_lower().replace(" ", "-").validate_filename())


## THE PROMPT BELONGS WITH THE KEY. These were briefly written out in both the
## forge and the warm harness, which is the same hand-copying that let five
## `"item-" + nm` spellings drift apart. One caller cannot change a prompt
## without changing what every other caller paints.
const _CATALOG_POSE := "head and shoulders, neutral heroic pose, detailed face and costume, dramatic rim light, dark background, painted illustration, no text"


func race_prompt(nm: String, h: Dictionary) -> String:
	var traits: Array = h.get("traits", [])
	var look := str(traits[0]).split("—")[0].strip_edges() if not traits.is_empty() else ""
	return "character concept portrait of a %s%s, %s, %s" % [
		nm, (", " + look) if look != "" else "", world_flavor(), _CATALOG_POSE]


func class_prompt(nm: String, lore: Dictionary) -> String:
	var blurb := str(lore.get("blurb", "")).split(".")[0].strip_edges()
	return "character concept portrait of a %s%s, %s, %s" % [
		nm, (", " + blurb) if blurb != "" else "", world_flavor(), _CATALOG_POSE]


func bg_prompt(nm: String, bg: Dictionary) -> String:
	var line := str(bg.get("line", "")).split(".")[0].strip_edges()
	return "character concept portrait of a %s%s, %s, everyday dress of their trade, %s" % [
		nm, (", " + line) if line != "" else "", world_flavor(), _CATALOG_POSE]


func class_key(nm: String) -> String:
	return fam_key("class-" + nm.to_lower().replace(" ", "-").validate_filename())


func bg_key(nm: String) -> String:
	return fam_key("bg-" + nm.to_lower().replace(" ", "-").validate_filename())


## PY-28. A cast portrait's prompt is world-flavored too — `lore_book` appends
## `world_flavor()`, `game.gd` picks its style word by world id, and a foe's
## prompt carries `subject_style("char")`, which reads the world's family. So
## these leak exactly like `race-` did: the first world to paint a name owns that
## face everywhere. The prefix was spelled by hand at fourteen sites.
func npc_key(nm: String) -> String:
	return fam_key("npc-" + nm.to_lower().strip_edges().replace(" ", "-").validate_filename())


func foe_key(nm: String) -> String:
	return fam_key("foe-" + nm.to_lower().strip_edges().replace(" ", "-").validate_filename())


func beast_key(slug: String) -> String:
	return fam_key("beast-" + slug)


func map_key(place: String) -> String:
	return fam_key("map-" + place.to_lower().replace(" ", "-").validate_filename())


func env_prompt(base_key: String) -> String:
	var fam := WorldSkin.family_for_id(GameState.world_id())
	if fam == "fantasy" or not ENV_ROLE.has(base_key):
		return str(ENV_PROMPTS.get(base_key, ""))
	var setting := str(WorldSkin.skin(fam).get("flavor", {}).get("world", "high fantasy"))
	return ENV_ROLE[base_key] % setting


## Commission one of the EAS environments (queued like all art), skin-scoped.
func ensure_environment(base_key: String) -> void:
	ensure(env_resolved(base_key), env_prompt(base_key), "1344x768")


## Duplicate a painting under a new key (e.g. the approved forge-preview
## portrait becomes the played hero's face, so the face never re-rolls).
func copy(from_key: String, to_key: String) -> bool:
	if to_key == "" or not has_art(from_key):
		return false
	var img := Image.load_from_file(path_for(from_key))
	if img == null or img.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute("user://art")
	img.save_png(path_for(to_key))
	_tex_cache.erase(to_key)
	_round_cache.erase(to_key)
	_note_asset(to_key)  # the copy is a managed asset too
	return true


## Un-cache a painting so it can be re-struck (forge re-strike, style change).
func forget(key: String) -> void:
	_tex_cache.erase(key)
	_round_cache.erase(key)
	_generating.erase(key)
	_manifest.erase(key)
	if has_art(key):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path_for(key)))
	if FileAccess.file_exists(_meta_path(key)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_meta_path(key)))


## The key the hero's face ACTUALLY lives under.
##
## Six readers used to rebuild `"hero-" + cid` at the point of use. A hero banked
## in one adventure and played in another owns art under the key they were
## painted with, so the rebuilt key names a file that does not exist: the ring
## renders empty and the game re-commissions a portrait it already owns.
## (R8-02 / R8-24 — the same root cause as F-01. Ask the hero, don't guess.)
func hero_key() -> String:
	var stored := str(GameState.sheet().get("portrait_key", ""))
	# `heroprev` is the forge's SHARED scratch key — a hero pinned to it would
	# wear the next-forged hero's face. Never honour it.
	if stored != "" and stored != "heroprev" and has_art(stored):
		return stored
	return "hero-" + GameState.cid().validate_filename()


## THE HERO'S IDENTITY, as a prompt clause — the one answer to "what do they
## look like", asked by every renderer instead of each inventing its own.
##
## There is no seed lock to hold a face still: sd-server ignores `seed` in the
## request body exactly as it ignores `steps` (measured — two different seeds,
## byte-identical output). What it IS is deterministic on the prompt, so the
## prompt is the only identity anchor available, and identity therefore lives or
## dies on every renderer describing the same person.
##
## It did not. The portrait carried the player's appearance words; the paper doll
## carried none at all, so the doll was a different person wearing the same gear.
func hero_look(sheet := {}) -> String:
	var s: Dictionary = sheet if not sheet.is_empty() else GameState.sheet()
	var look := str(s.get("look", "")).strip_edges()
	var brush := str(s.get("brush", "painted")).strip_edges()
	if brush == "":
		brush = "painted"
	return (look + ", " if look != "" else "") + brush + " style"


## The hero's FULL-BODY key. Derived from the face key so a banked hero keeps one
## body as they keep one face — never rebuilt from the current adventure's id.
func hero_body_key() -> String:
	return "herobody-" + hero_key().trim_prefix("hero-")


func ensure_hero_portrait(cid: String, sheet: Dictionary, extra := "") -> void:
	# Already painted under a carried key? Then there is nothing to commission —
	# this is what used to burn a GPU render per adventure for a face we own.
	var stored := str(sheet.get("portrait_key", ""))
	if stored != "" and stored != "heroprev" and has_art(stored):
		return
	# `extra` is the forge handing over the look on the very first commission,
	# before the sheet has been written. After that the sheet is the source.
	var look := extra.strip_edges() if extra.strip_edges() != "" else hero_look(sheet)
	ensure("hero-" + cid.validate_filename(),
		"character portrait of %s, a %s %s %s, %s, %s, painted head-and-shoulders portrait, dramatic rim light, dark background, detailed face, no text" % [
			str(sheet.get("name", "a hero")), str(sheet.get("race", "")), str(sheet.get("cls", "adventurer")),
			subject_style("char"), look, world_flavor()], "1024x1024", true)


## A1 — if the world's compile already baked this name (vendor wares are a
## constant, Performance §7), never spend the player's GPU on it. That flood of
## shop icons is what pushed a third of the narrator onto the CPU.
func ensure_item_icon(nm: String) -> void:
	if Compiler.named_icon(GameState.world_id(), nm) != null:
		return
	# The SILHOUETTE is named from the item's own words (Rules.shape_clause), and
	# the flavour is stripped to its medium. Without the first, "Shortblade" came
	# back as a cruciform arming sword — the reported bug. Without the second it
	# came back as a candle.
	# LEAD WITH THE SHAPE. A diffusion model paints the first concrete noun it is
	# given, so the silhouette has to be the subject and the item's name the
	# modifier — not the other way round. Measured against the old wording on
	# eight items: plainer, truer objects (a staff without invented foliage, a
	# ring without invented gems) and a genuinely flat background, which is what
	# keeps an icon readable at 64 px.
	#
	# The background is described POSITIVELY. "no text, no hands" is a negative
	# instruction inside a positive prompt, which does not work — the chart bake
	# proved that at scale, producing a painted city and two misspelled
	# cartouches from a prompt that forbade both.
	var shape := Rules.shape_clause(nm)
	var subject: String = shape if shape != "" else nm
	ensure(item_key(nm),
		"%s, made of %s. a single %s, alone, floating centered against a flat empty black background. %s, game inventory icon, sharp silhouette, whole object in frame" % [
			subject, subject_style("item"), nm, item_flavor()], "1024x1024")


## A world's key art: THE PACKAGE FIRST, then the cache. PY-15.
##
## The fifth appearance of the root cause this file already carries an RCA for
## (see `roster_art` below). Both world-card builders in `main_menu.gd` asked
## `Art.texture_for(wid)` — the art CACHE — and nothing else, so a COMPILED
## world that ships a painted `art/key.png` in its package rendered as the
## generic diamond regardless. Ask the package first, exactly as `item_tex`
## already does for icons, and the baked art is found.
## A world's establishing prompt, DERIVED when no one hand-wrote it. PY-15.
##
## WORLD_PROMPTS held three entries for six shipped worlds, and `request()`
## answered the other three by returning — silently — so saltmarsh, fimbulreach
## and brasshaven could never have key art at all. A table cannot be the answer
## anyway: PY-15's own example is Elyrien, a world the PLAYER forged, which no
## table will ever contain.
##
## WHY IT STOPS AT THE TAGLINE, measured rather than chosen. sd-server does not
## truncate a long prompt — it splits it into 77-token chunks and concatenates
## the encodings (`tokenizer.cpp` / `conditioner.hpp` at our pinned commit). But
## SDXL's POOLED embedding, the global vector that carries overall style, is
## built from CHUNK 0 ONLY. Text past ~75 tokens still reaches cross-attention
## and never touches the style vector. Counted on the six shipped worlds:
##
##   anchor + kind + tagline    29-38 tokens   inside chunk 0, all six
##   …with lore appended        88-106 tokens  overflows, by a DIFFERENT amount
##                                             per world
##
## So appending lore would give six worlds six different amounts of style-bearing
## text, which is precisely the cross-world drift this is meant to prevent. The
## anchor leads for the same reason. Nothing here needs chunk-aware machinery —
## it needs a prompt that fits in one chunk.
func world_prompt(wid: String) -> String:
	if wid == "" or WORLD_PROMPTS.has(wid):
		return str(WORLD_PROMPTS.get(wid, ""))
	var w := _world_by_id(wid)
	if w.is_empty():
		return ""
	var fam := WorldSkin.family_for_id(wid)
	# THE MEDIUM ONLY — the rest of the anchor is prop vocabulary. These strings
	# were authored to be APPENDED to prompts that already have a subject (an
	# item, a face) via `world_flavor()`, so they carry material cues: norse ends
	# "…cold fjord light, RUNE-CARVED WOOD". In a landscape prompt that is an
	# object the model will happily paint instead of the place — fimbulreach came
	# back twice as carved rune-posts on a plinth, once with the anchor leading
	# and again with it trailing, so ORDER WAS NOT THE FIX. Taking the head
	# clause is what `item_flavor()` already does for the same reason ("medium
	# only, no trailing weather"); the world's kind and tagline carry the content.
	var anchor := str(WorldSkin.FAMILIES.get(fam, {}).get("art", "")).split(",")[0].strip_edges()
	var kind := str(w.get("kind", "")).to_lower().strip_edges()
	var tag := str(w.get("tagline", "")).strip_edges().trim_suffix(".")
	if anchor == "" and kind == "":
		return ""
	# SUBJECT FIRST, ANCHOR LAST — and both rules that decide this are real.
	# Leading with the anchor (which the pooled-embedding note above argues for)
	# put `norse`'s anchor, "…cold fjord light, RUNE-CARVED WOOD", at the front,
	# and the model did what this file already documents at `ensure_item_icon`:
	# "a diffusion model paints the first concrete noun it is given". Fimbulreach
	# came back as a carved rune-signboard standing on ice — a product shot, with
	# invented glyphs on it — instead of a fjord. saltmarsh and brasshaven were
	# fine because their anchors are pure atmosphere with no object noun to grab.
	# At ~35 tokens the anchor is inside chunk 0 wherever it sits, so it reaches
	# the style vector either way; it only has to stop being the leading noun.
	# This is also how the three hand-authored prompts read: subject, details,
	# then "cinematic high fantasy establishing shot" at the end.
	var bits: Array = ["wide cinematic establishing shot of %s" % (kind if kind != "" else "a strange land")]
	if tag != "":
		bits.append(tag)
	if anchor != "":
		bits.append(anchor)
	return ", ".join(bits)


func _world_by_id(wid: String) -> Dictionary:
	for w in Rules.builtin_worlds() + GameState.global_get("cworlds", []):
		if w is Dictionary and str(w.get("id", "")) == wid:
			return w
	return {}


func world_tex(wid: String) -> Texture2D:
	if wid == "":
		return null
	var baked: Texture2D = Compiler.key_art(wid)
	return baked if baked != null else texture_for(wid)


func item_tex(nm: String) -> Texture2D:
	var baked := Compiler.named_icon(GameState.world_id(), nm)
	return baked if baked != null else texture_for(item_key(nm))


## The right icon for an inventory item: a compiled catalogue item carries its
## own material-true `art`, painted once at compile — use it. Otherwise fall back
## to the legacy per-name generated icon. One seam for every item render.
func item_tex_for(it: Dictionary) -> Texture2D:
	if str(it.get("art", "")) != "":
		var tex := Compiler.item_texture(it)
		if tex != null:
			return tex
	return item_tex(str(it.get("name", "")))


## ── THE FIGURINE ON THE BOARD ────────────────────────────────────────────────
## The hero's token is a rendered MINIATURE, wearing what the player equipped.
##
## Rendered ONCE per loadout into an ImageTexture, not drawn live: the board
## repaints every frame for the shake and the cloud shadows, and a 3D viewport
## kept alive behind it would be a permanent tax on the one card the narrator
## also wants. Change your gear and exactly one new render happens.
##
## Nothing is written to disk. This is not commissioned art — it is a picture of
## geometry the game already ships, reproducible in a frame, so the art cache's
## LRU has no business evicting it and no reason to store it.
const FIG_PX := 256
var _fig_vp: SubViewport = null
var _fig_doll = null
var _fig_cache := {}     # loadout key → ImageTexture
var _fig_busy := {}      # loadout key → true while a render is in flight


## Hair, beard and their colour, as the sheet holds them.
func _look() -> Dictionary:
	var l = GameState.sheet().get("look")
	return l if l is Dictionary else {}


## What makes one figurine different from another: the gear, and who is wearing
## it. Two heroes in identical kit legitimately share a token.
func _loadout_key(inv: Dictionary) -> String:
	var eq: Dictionary = inv.get("equipped", {}) if inv.get("equipped") is Dictionary else {}
	var by_id := {}
	for it in inv.get("items", []):
		if it is Dictionary:
			by_id[str(it.get("id", ""))] = str(it.get("name", ""))
	# The BODY is part of the token too — a hero who changes sex or build is a
	# different miniature, and keying on gear alone would keep serving the old one.
	var s := GameState.sheet()
	# The LOOK is part of the token too. Without it a hero who cuts their hair
	# keeps the old miniature on the board, and it is the sort of staleness that
	# reads as the change not having applied.
	var bits: Array[String] = [hero_body_key(), str(s.get("race", "")), str(s.get("sex", "")),
		JSON.stringify(s.get("build", {})), JSON.stringify(s.get("look", {}))]
	for slot in ["head", "cloak", "weapon", "offhand", "shield", "armor", "hands", "legs", "feet"]:
		bits.append("%s=%s" % [slot, str(by_id.get(str(eq.get(slot, "")), ""))])
	return "|".join(bits)


## The token for this loadout, or null while it is still being made. Callers
## already handle null — the board draws its coloured disc until art arrives.
func figurine_tex(inv: Dictionary) -> Texture2D:
	# Headless has a dummy rasterizer: every capture is a blank square. Returning
	# null keeps the painted face in the harnesses instead of caching an empty
	# token and calling it a pass.
	if DisplayServer.get_name() == "headless":
		return null
	var key := _loadout_key(inv)
	if _fig_cache.has(key):
		return _fig_cache[key]
	if not _fig_busy.has(key):
		_fig_busy[key] = true
		_render_figurine(key, inv.duplicate(true))
	return null


func _render_figurine(key: String, inv: Dictionary) -> void:
	if _fig_vp == null:
		_fig_vp = SubViewport.new()
		_fig_vp.size = Vector2i(FIG_PX, FIG_PX)
		_fig_vp.transparent_bg = true
		_fig_vp.msaa_3d = Viewport.MSAA_4X
		# UPDATE_ONCE, driven per render. An offscreen viewport on ALWAYS is the
		# most expensive thing in this file and the least visible.
		_fig_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_fig_vp)
		var holder = load("res://scenes/char3d/modular_doll.gd").new()
		_fig_vp.add_child(holder)
		_fig_doll = holder
		# ASK THE DOLL which body its rig wears. This was hardcoded to the KayKit
		# path, so when the shipping rig changed the token kept building the old
		# chibi body and then dressing it with the NEW rig's profile — a 41-bone
		# skeleton wearing 65-bone garments, which renders as a pile of parts.
		_fig_doll.sex = str(GameState.sheet().get("sex", "male"))
		var body := str(_fig_doll.body_path())
		if ResourceLoader.exists(body):
			_fig_doll.build(load(body))
			_fig_doll.apply_build(Rules.hero_body(GameState.sheet()))
		var key_light := DirectionalLight3D.new()
		key_light.rotation_degrees = Vector3(-40, 30, 0)
		key_light.light_energy = 1.7
		_fig_vp.add_child(key_light)
		var cam := Camera3D.new()
		cam.fov = 32.0
		cam.name = "FigCam"
		_fig_vp.add_child(cam)
	if _fig_doll == null:
		_fig_busy.erase(key)
		return
	# Re-applied on EVERY render, not once at construction. The viewport and its
	# doll are built lazily and then reused for the life of the process, so a
	# look applied in that block would be whatever the hero looked like the first
	# time a token was ever asked for — and a haircut would never reach the board.
	_fig_doll.apply_look(_look())
	_fig_doll.wear_inventory(inv)
	# Re-framed per loadout, and TIGHT — this ends up ~40 px inside a ring on the
	# board, so the margin that reads well on the Gear page leaves a figure too
	# small to recognise. Re-framing also matters because the bounds move: a
	# greatsword is wider than a dagger.
	var fcam: Camera3D = _fig_vp.get_node_or_null("FigCam")
	if fcam != null:
		_fig_doll.frame_camera(fcam, 1.0, 0.40)
	_fig_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := _fig_vp.get_texture().get_image()
	_fig_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_fig_busy.erase(key)
	if img == null or img.is_empty():
		return
	_fig_cache[key] = ImageTexture.create_from_image(img)
	art_ready.emit("figurine")   # the board repaints and picks it up


## ── THE SCENE HERO, PAINTED OVER THE FIGURINE ────────────────────────────────
## The Gear page and the board show geometry. A scene wants a PAINTING, in the
## same hand that painted the world — and the two must be the same character.
##
## So the painting is derived from the figurine rather than prompted beside it.
## The spike measured why: costume in the PROMPT drifts on every repose (three
## poses, three different rangers), costume in the MESH survives both reposing
## and stylisation. Feeding the render in means identity, pose and every worn
## piece are decided by geometry, and diffusion only supplies surface.
##
## Two details that are not obvious and were paid for once already
## (scripts/stylize_render.py):
##
##  · THE ALPHA MUST COME BACK. sd-server returns RGB, so the cut-out the
##    viewport gave us for free is destroyed by the round trip. The render's own
##    alpha is re-applied afterwards, so the silhouette stays geometry's to
##    decide rather than whatever the model painted around the edges.
##  · THE MATTE IS MID-DARK, NOT BLACK OR TRANSPARENT. Flattened onto black the
##    model paints black rim-light into the edges; onto white, haze. A neutral
##    dark reads as an unlit backdrop and stays out of the way.
const HERO_PX := 768
const I2I_PATH := "/sdapi/v1/img2img"
const MATTE := Color8(38, 34, 46)
const I2I_NEG := "3d render, cgi, plastic, clay, videogame screenshot, flat vector, blurry, watermark"
## Denoise is the whole dial, measured on this stack: <=0.35 painterly with
## identity held exactly; 0.45 silhouette held but details re-invented; >=0.55
## fully re-imagined and identity gone. This sits at the top of the usable band.
const I2I_DENOISE := 0.35


## Paint the hero from their own figurine. Returns "" on success, else why not.
func repaint_hero() -> String:
	if DisplayServer.get_name() == "headless":
		return "No renderer — the figurine cannot be captured headless."
	var shot := await _figurine_plate(HERO_PX)
	if shot == null:
		return "The figurine did not render."
	var key := hero_body_key()
	art_progress.emit(key, "painting")
	var painted := await _paint_over(shot, _hero_paint_prompt())
	if painted == null:
		art_progress.emit(key, "failed")
		return "The image engine did not answer — is it running?"
	# Geometry decides the silhouette, not the paint.
	painted.convert(Image.FORMAT_RGBA8)
	for y in painted.get_height():
		for x in painted.get_width():
			var c := painted.get_pixel(x, y)
			c.a = shot.get_pixel(x, y).a
			painted.set_pixel(x, y, c)
	DirAccess.make_dir_recursive_absolute(_dir_for(key))
	painted.save_png(path_for(key))
	_note_asset(key)
	art_progress.emit(key, "ready")
	art_ready.emit(key)
	return ""


func _hero_paint_prompt() -> String:
	var s := GameState.sheet()
	# Say what must not change. Left out, the painter picks its own hair and trousers.
	var look: Dictionary = s.get("look") if s.get("look") is Dictionary else {}
	var seen := str(look.get("hair_color", "brown")) + " hair"
	var inv := GameState.inv()
	var eq: Dictionary = inv.get("equipped", {}) if inv.get("equipped") is Dictionary else {}
	for slot in ["head", "armor", "legs", "cloak", "weapon", "shield"]:
		for it in inv.get("items", []):
			if it is Dictionary and str(eq.get(slot, "")) != "" and str(it.get("id", "")) == str(eq[slot]):
				seen += ", " + str(it.get("name", ""))
	return "full-body character portrait of %s, a %s %s %s with %s, %s, %s. painted character art, confident brushwork" % [
		str(s.get("name", "a hero")), str(s.get("sex", "")), str(s.get("race", "")), str(s.get("cls", "")), seen,
		subject_style("character"), world_flavor()]


## One big, well-framed capture of the doll, matted onto neutral dark.
func _figurine_plate(px: int) -> Image:
	if _fig_vp == null:
		_render_figurine("", GameState.inv())      # builds the viewport and doll
		await get_tree().process_frame
	if _fig_vp == null or _fig_doll == null:
		return null
	var was := _fig_vp.size
	_fig_vp.size = Vector2i(px, px)
	_fig_doll.wear_inventory(GameState.inv())
	var cam: Camera3D = _fig_vp.get_node_or_null("FigCam")
	if cam != null:
		_fig_doll.frame_camera(cam, 1.0, 0.52)     # looser than the token: this is a portrait
	_fig_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := _fig_vp.get_texture().get_image()
	_fig_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_fig_vp.size = was
	return img


## img2img against the local engine. A different endpoint from everything else
## here — the OpenAI-shaped route this file uses elsewhere has no init image.
func _paint_over(src: Image, prompt: String) -> Image:
	if Api.test_mode:
		return null
	var flat := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	flat.fill(MATTE)
	flat.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i.ZERO)
	var req := HTTPRequest.new()
	add_child(req)
	var body := {
		"init_images": [Marshalls.raw_to_base64(flat.save_png_to_buffer())],
		"prompt": prompt, "negative_prompt": I2I_NEG,
		"denoising_strength": I2I_DENOISE,
		"width": src.get_width(), "height": src.get_height(),
	}
	var err := req.request(IMAGE_SERVER + I2I_PATH,
		PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		req.queue_free()
		return null
	var res: Array = await req.request_completed
	req.queue_free()
	if res[1] != 200:
		return null
	var out = JSON.parse_string(res[3].get_string_from_utf8())
	if not (out is Dictionary) or not (out.get("images") is Array) or out["images"].is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(str(out["images"][0]))) != OK:
		return null
	return img


## The face a combatant wears everywhere (board token, initiative rail):
## hero portrait / companion npc portrait / bestiary painting (commissioned
## from the entry's art prompt on first sight).
func combatant_tex(m: Dictionary) -> Texture2D:
	var id := str(m.get("id", ""))
	if id == "pc":
		# YOUR MINIATURE, not your portrait. The board is the table, and what
		# stands on a table is a figurine wearing what you actually equipped —
		# the same doll the Gear page fits, at token distance. Falls back to the
		# painted face only while the first render is still in flight, or where
		# there is no renderer at all (headless).
		var fig := figurine_tex(GameState.inv())
		if fig != null:
			return fig
		return round_tex(hero_key())
	if id.begins_with("cmp"):
		return round_tex(npc_key(str(m.get("name", ""))))
	var entry := Combat.bestiary_for(str(m.get("name", "")))
	if not entry.is_empty():
		var key := beast_key(str(entry.get("slug", "")))
		# R6 FUN-12/BLANK-29 — the world's beasts were painted at bake time; a
		# fight was commissioning them again because it only checked the cache.
		var baked: Texture2D = Compiler.roster_art(GameState.world_id(), key)
		if baked != null:
			return baked
		if has_art(key):
			return round_tex(key)
		ensure(key, "%s, %s, painted creature portrait, %s style, dark background, no text" % [str(entry.get("art", "")), subject_style("beast"), world_flavor()])
		return null
	# R11 — a foe the STORY invented has no bestiary entry and no package art, so
	# the board drew a letter in a circle: Samuel Jenkins, captain of pirates,
	# rendered as a red disc with an S. This is precisely what runtime generation
	# is for — the worlds ship pre-baked and the GPU is kept for what the player's
	# own tale brings to the table.
	var nm := str(m.get("name", ""))
	if nm == "":
		return null
	var nkey := npc_key(nm)
	var fkey := foe_key(nm)
	# Someone the world already knows, who has turned hostile, keeps their face.
	var known: Texture2D = Compiler.roster_art(GameState.world_id(), nkey)
	if known != null:
		return known
	if has_art(nkey):
		return round_tex(nkey)
	if has_art(fkey):
		return round_tex(fkey)
	ensure(fkey,
		"character portrait of %s, %s, warm firelight, painted head-and-shoulders portrait, dark background, no text" % [nm, subject_style("char")],
		"1024x1024", true)
	return null


func ensure_battle_map(place: String) -> String:
	var key := map_key(place)
	ensure(key, "top-down tabletop RPG battle map of %s, %s style, overhead view, painted terrain, no grid lines, no tokens, no text, muted lighting" % [place, world_flavor()], "1024x1024", true)
	return key


## World-true chart: skinned to the family ("map" for Everyday, "holo-map" for
## cyber…) — never a generic Earth map.
##
## AT-4 — THE PAINTING IS GROUND, NOT A MAP.
##
## This used to name up to six PLACES and ask for "landmarks drawn as small
## painted vignettes, winding routes between them". The engine then drew its own
## pins (Rules.place_position, deterministic from the name) and its own roads on
## top — so the chart carried two independent inventions of where everything is,
## and they never agreed. A painted tavern sat in the corner while the pin for
## that same tavern sat somewhere else entirely.
##
## The fix is NOT to ask the model for a layout. Asking for a spatial
## arrangement is strictly harder than asking for a silhouette, and the project
## already knows how that ends — see KnownIssues #5, "the model can be asked for
## a shape it will not draw". A prompt naming coordinates would fail quietly and
## look like it had worked.
##
## So the painting stops making claims it cannot keep. It paints LAND — terrain,
## water, the lie of the country — and the engine's pins and roads become the
## only statement about where anything is. Same reasoning as the missing scale
## bar: a chart that draws a position it cannot honour is a drawn lie.
##
## What it CAN take from the world honestly is its regions, because a region is
## an area and an area can be painted. A place is a point, and the points are
## ours.
## PY-26 — WHAT THE GROUND IS MADE OF, per family. The chart asked for "terrain,
## water, forest, hills and coast … empty wilderness" for EVERY world, which is
## right for Embervale and painted Neon Spire — a vertical megacity — as a
## neon-tinted river valley. The Atlas note "paints terrain, water and coast and
## nothing that claims a position" is about POSITION, not about biome: a city
## chart can show districts and arterials without claiming where anything is.
##
## Said POSITIVELY. The old prompt ended "no buildings, no settlements, no
## landmarks, no roads, no icons, no text labels, no border" — and this exact
## prompt is the one `ensure_item_icon`'s RCA is about: "the chart bake proved
## that at scale, producing a painted city and two misspelled cartouches from a
## prompt that forbade both". Forbidding does not work; describing does.
const CHART_GROUND := {
	"cyber": "dense city blocks and arterial roads, elevated rail, rooftops and light-filled canals, seen from far above",
	"steam": "packed brick districts, canals and rail yards, chimney rows and viaducts, seen from far above",
	"everyday": "suburbs and town blocks, parks, roads and river crossings, seen from far above",
	"space": "station rings and habitat modules, docking spars and service corridors, seen from far above",
	"pirate": "drowned coastline and shoals, tidal channels, sandbars and reef water",
	"norse": "fjords and snowfield, black rock coast, pine slopes and frozen inlets",
	"horror": "black woodland and marsh, dead water, low fog over broken ground",
	"fantasy": "open country of terrain, water, forest, hills and coast",
}


func chart_ground(world_id2: String) -> String:
	var fam := WorldSkin.family_for_id(world_id2)
	return str(CHART_GROUND.get(fam, CHART_GROUND["fantasy"]))


## ONE CHART PROMPT, NOT TWO. `world_compiler` carried its own copy for the BAKE
## and labelled it "the runtime twin of this prompt" — so PY-26 fixed the runtime
## one and the bake kept painting wilderness for a megacity. A re-bake would have
## faithfully reproduced the bug. Both callers come here now.
func chart_prompt(world_id2: String, style := "") -> String:
	var flavor: Dictionary = WorldSkin.skin_for_id(world_id2).get("flavor", {})
	var st := style if style != "" else str(flavor.get("world", "high fantasy"))
	# FLUX has no ear for a negative prompt, and paints a frame and a title on anything
	# called a chart or given a name. So it is asked for the ground itself, from the air.
	return "%s, painted in %s style, seen straight down from high above like a satellite photograph. the land runs off all four edges of the picture; only ground and water, evenly lit" % [
		chart_ground(world_id2), st]


func ensure_world_chart(world_id2: String) -> String:
	var key := "chart-" + world_id2.validate_filename()
	# The negative is for a checkpoint that listens to one.
	request(key, chart_prompt(world_id2), {"size": "1024x1024", "negative": CHART_NEG, "lane": Lane.IDLE})
	return key
