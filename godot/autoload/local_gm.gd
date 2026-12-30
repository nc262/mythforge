extends Node
## The narrator — llama.cpp in the game's own process, via the NobodyWho
## GDExtension, on the same Vulkan device that draws the frame. See
## docs/Architecture.md.
##
## Two things must be true for it to speak: the extension is installed and a
## GGUF model sits in user://models. Neither is checked at import time, so the
## game still opens without them — and says so, honestly, rather than falling
## through to some quieter second path that hides the fault.
##
## Streaming keeps the old shape on purpose: tokens arrive on `response_updated`
## and are re-emitted as `Api.sse_delta`, one `sse_done` at the end. The tag
## pipeline, the language gate and Chronicle all sit downstream of that seam and
## none of them need to know who is talking.

## Where a player's models live. Kept out of `res://` on purpose: a 4-8 GB GGUF
## has no business inside the exe, and the same file serves every adventure.
const MODEL_DIR := "user://models"

## llama.cpp accelerates on this AMD card through VULKAN — no ROCm, no CUDA,
## and so none of the shim scaffolding a CUDA-only runtime would drag in.
const CLASS_CHAT := "NobodyWhoChat"
const CLASS_MODEL := "NobodyWhoModel"

## Context for a NARRATOR turn.
const CTX := 8192

## Context for a STRUCTURED turn, which needs more, because the whole answer is
## one message with nothing to evict. The Worldsmith's world-core call died with
##
##   Error during context shift: Context shift failed: not enough messages to shift
##   help: The message fits in the context but there is not enough room left for
##         the response. Either shorten the message or increase n_ctx.
##
## after 98 s — roughly 1400 tokens at the rate this box generates, which is a
## perfectly ordinary answer, not a runaway. A chat context sized for a
## conversation is simply too small for one object that carries a world in it.
const JSON_CTX := 16384

## How long one structured answer may take before it is written off. Generous
## because a cold world-core call is genuinely slow; the point is only that a
## wedged worker must not take the session with it.
const GEN_DEADLINE := 180.0

var _model: Node = null
var _chat: Node = null
var _busy := false
## Whether the narrator's worker has reported ready. One await, once — awaiting
## `worker_started` after it has already fired waits for a signal never coming.
var _chat_warm := false
## A SECOND chat over the same model, for structured answers.
##
## The sampler is per-chat-node, so constraining the narrator's node to JSON
## would silently turn prose into objects. Sharing `_model` means this costs a
## context, not another 4.6 GB of weights.
var _json_chat: Node = null
## One JSON node, so one caller at a time. Chronicle fires codex and quests off
## the same turn and the World Compiler runs its own stages; two `ask()` calls
## on one chat node interleave into a single garbled answer that still parses.
var _json_busy := false
## Which call is in flight. Only used to tell a live deadline from a stale one.
var _json_gen := 0
## Whether the shared node currently holds the prose sampler. The two configs
## replace each other, so whoever runs next has to put its own back.
var _json_prose := false
## What the JSON worker has written so far, so a deadline can say WHAT hung.
var _json_partial := ""
## BT-20. What a worker thread is doing on the graphics card right now: "load", "turn",
## "json", "beat" (LocalMemory), "ears". Not `_busy`: that is let go the moment a turn is
## cancelled, and the thread is still reading.
var at_work := {}
var _leaving := false
signal _json_free
## Emitted with the answer on success and with "" on failure — see the note where
## it is wired up.
signal _json_done(text: String)


func _ready() -> void:
	get_tree().auto_accept_quit = Api.test_mode


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not Api.test_mode:
		quit()


## BT-20: THE WAY OUT OF THE GAME. Closing it while a worker read a prompt or loaded the
## model tore the graphics card down under it: a segfault every time (5 of 5), and none
## once it had begun to write. A worker told to stop ends within two seconds, so wait for
## that with the window out of the way. Never `get_tree().quit()` in the game itself.
func quit() -> void:
	if _leaving:
		return
	_leaving = true
	if not at_work.is_empty():
		AudioServer.set_bus_mute(0, true)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
	var until := Time.get_ticks_msec() + 10000      # a worker that hangs may not hold the door
	while not at_work.is_empty() and Time.get_ticks_msec() < until:
		for c in [_chat, _json_chat]:      # again and again: told before it had begun, it did not hear
			if c != null and is_instance_valid(c) and c.has_method("stop_generation"):
				c.call("stop_generation")
		await get_tree().create_timer(0.1).timeout
	get_tree().quit()


## Every narrator on this machine — filenames, not paths.
##
## Settings' GAME MASTER picker lists exactly these, and `model_file()` honours
## the pick. That wiring is the whole point: an earlier picker wrote `gm_model`
## and nothing ever read it, so a player could choose a narrator that was never
## consulted and the game gave no sign.
func chat_models() -> Array:
	var out: Array = []
	var d := DirAccess.open(MODEL_DIR)
	if d == null:
		return out
	for f in d.get_files():
		var lf := f.to_lower()
		if not lf.ends_with(".gguf"):
			continue
		var is_encoder := false
		for h in LocalMemory.EMBED_HINTS:
			if lf.find(h) >= 0:
				is_encoder = true
		if not is_encoder:
			out.append(f)
	out.sort()
	return out


## The player's chosen narrator, if they picked one and it is still there.
## Falling back rather than failing: a model deleted out from under the setting
## should cost you the preference, not the game.
func preferred_model() -> String:
	var cfg := ConfigFile.new()
	cfg.load(Api.SETTINGS_FILE)
	var want := str(cfg.get_value("settings", "gm_model", ""))
	return want if want != "" and chat_models().has(want) else ""


## The CHAT GGUF the narrator will actually load, or "" if there is none.
##
## Skips the embedding model, which lives in the same folder (LocalMemory picks
## it out of here by the same hints). `DirAccess.get_files()` order is whatever
## the filesystem hands back — today "llama..." happens to sort before
## "nomic...", which is luck, not a guarantee. Getting this wrong does not fail
## loudly: an 80 MB encoder loaded as the narrator answers, badly, forever. And
## since the HTTP narrator is gone there is nothing behind it to catch that.
func model_file() -> String:
	var pick := preferred_model()
	if pick != "":
		return MODEL_DIR + "/" + pick
	var all := chat_models()
	return (MODEL_DIR + "/" + str(all[0])) if not all.is_empty() else ""


## Both halves must be present. `ClassDB` is the honest test for the extension:
## the class only exists once the GDExtension has actually loaded, so a broken
## or missing install reports false instead of crashing at the first call.
func available() -> bool:
	# INERT UNDER test_mode, so the harnesses stay deterministic. `stream_chat`
	# already returns its canned reply before consulting this, but
	# `complete_json` is reached from the World Compiler with no such guard — and
	# a harness that silently runs a real 8B model is neither fast nor repeatable.
	if Api.test_mode:
		return false
	return ClassDB.class_exists(CLASS_CHAT) and ClassDB.class_exists(CLASS_MODEL) \
		and model_file() != ""


func why_unavailable() -> String:
	if not ClassDB.class_exists(CLASS_CHAT):
		return "the NobodyWho extension is not installed"
	if model_file() == "":
		if Kit.on:
			return "it is still on its way to this PC"
		if Kit.root != "":
			return "it has not been fetched yet. The button is at the lower right"
		return "no .gguf model in %s" % ProjectSettings.globalize_path(MODEL_DIR)
	return ""


func _ensure_nodes(system_prompt: String) -> bool:
	if _chat != null and is_instance_valid(_chat):
		_chat.set("system_prompt", system_prompt)
		return true
	if not available():
		return false
	_model = ClassDB.instantiate(CLASS_MODEL)
	if _model == null:
		return false
	_model.set("model_path", ProjectSettings.globalize_path(model_file()))
	add_child(_model)
	_chat = ClassDB.instantiate(CLASS_CHAT)
	if _chat == null:
		return false
	_chat.set("model_node", _model)
	_chat.set("system_prompt", system_prompt)
	_chat.set("context_length", CTX)
	add_child(_chat)
	# NobodyWho streams tokens on `response_updated` and closes with
	# `response_finished` — the same shape the rest of the game already listens
	# for, so this is a rename rather than a buffer.
	_chat.connect("response_updated", _on_token)
	_chat.connect("response_finished", _on_finished)
	# Load the weights NOW rather than on the first turn. Without this the
	# extension warns and does it lazily, which buries a ~4.6 GB model load
	# inside the player's first sentence — the one turn where the game most
	# needs to look alive.
	if _chat.has_method("start_worker"):
		if _chat.has_signal("worker_started"):
			at_work["load"] = true
			_chat.connect("worker_started", func(): at_work.erase("load"))
		_chat.call("start_worker")
	return true


## Build the narrator and WAIT for its worker, so the ~4.6 GB load happens
## somewhere the player can see it working instead of inside their first
## sentence.
##
## The nodes were built lazily by the first `stream()`, which is why `bench_gm`
## measured turn 1 at 9.0 s against 3-4 s for every turn after it. PL-9's first
## attempt tried to fix that by calling `start_worker()` earlier and measured
## that it does not help: starting early is not being loaded, and `ask()` waits
## for the weights whenever the worker was asked to start. The only thing that
## moves the felt cost is waiting for readiness somewhere else — behind the
## loading curtain, which `_open_the_adventure` already holds up.
##
## Returns false when there is no local narrator at all; the caller simply lifts
## the curtain and the game says so honestly at the first turn, as before.
func warm() -> bool:
	if not available():
		return false
	if not _ensure_nodes(""):
		return false
	if _chat_warm:
		return true
	_chat_warm = true
	if _chat.has_signal("worker_started"):
		await _chat.worker_started
	return true


## The narrator's sampler, set fresh before every turn.
##
## It had NONE — it ran on the extension's default, which the worker log shows
## carries a fixed `seed: 1234`. A fixed seed plus an envelope that barely
## changes between turns is a recipe for the same sentence twice, and that is
## what a playtest found: the smell of bread and the light in the room, every
## response.
##
## The seed therefore moves every turn. The penalties are a smaller effect and an
## honest one to state: they only act WITHIN one generation, so they stop a
## single reply circling, not the GM's habit across turns. What fixes the habit
## is showing the model what it just wrote — Composer.recent_narration().
func _tune_narrator() -> void:
	if _chat == null or not is_instance_valid(_chat) or not _chat.has_method("set_sampler_config"):
		return
	var b: Object = ClassDB.instantiate("NobodyWhoSamplerBuilder")
	if b == null or not b.has_method("top_k"):
		return
	_chat.call("set_sampler_config", b.call("top_k", 40).call("top_p", 0.95, 1) \
		.call("temperature", 0.8).call("penalties", 256, 1.12, 0.0, 0.0) \
		.call("seed", randi()).call("dist"))


## The background chat, built if it is missing. Call it holding `_json_busy`.
##
## PL-16: `prose()` used to hand its prompt to a schema-less `complete_json` when
## the node was missing, "which rebuilds the node, then this retries". It never
## retried: the answer came back through the JSON GRAMMAR, with none of PROSE's
## sampler. So the first world forged in a session, and the first after any call
## that hit its deadline, was a three-key stub with no places, and the copy step
## invented seven in word salad.
func _ensure_json_chat() -> bool:
	if _json_chat != null and is_instance_valid(_json_chat):
		return true
	_json_chat = ClassDB.instantiate(CLASS_CHAT)
	if _json_chat == null:
		return false
	_json_chat.set("model_node", _model)
	_json_chat.set("context_length", JSON_CTX)
	_json_prose = false
	add_child(_json_chat)
	_json_chat.connect("response_finished", func(t: String):
		at_work.erase("json")
		_deliver("" if _leaving else t))      # cut short, it is half an answer
	_json_chat.connect("response_updated", _on_json_token)
	if _json_chat.has_signal("worker_failed"):
		_json_chat.connect("worker_failed", func(why: String):
			push_warning("LocalGM: JSON generation failed: %s" % why)
			at_work.erase("json")
			_deliver(""))
	if _json_chat.has_method("start_worker"):
		_json_chat.call("start_worker")
		# WAIT for it. `start_worker()` is asynchronous, so configuring in the
		# same breath raced it and NobodyWho answered "Worker not started,
		# dropping sampler config" and "Attempted to reset context, but no
		# worker is running" — the first structured call of a session ran
		# unconstrained and not stateless, silently.
		#
		# This await was written once before and REVERTED, because it turned a
		# warning into `fatal runtime error: Rust cannot catch foreign
		# exceptions` (0xC0000409). That abort was upstream: NobodyWho ran the
		# GBNF grammar AFTER the truncation samplers, so when truncation left
		# no grammar-valid token, llama.cpp threw a C++ exception across the FFI
		# boundary and Rust aborted. Fixed upstream in nobodywho-godot-v9.6.0
		# (issues #421/#487, PR #644); this project pinned v9.5.0 until then.
		# Do not re-pin below v9.6.0 — the crash comes back and it is silent.
		if _json_chat.has_signal("worker_started"):
			await _json_chat.worker_started
	return true


## One JSON answer from the local model.
##
## PASS A SCHEMA. Measured on llama3.1-8b, same prompt:
##
##   set_sampler_preset_json()                     4798 ms — output still arrives
##                                                 fenced in ```json and does NOT
##                                                 parse. It is not the constraint
##                                                 its name suggests.
##   set_sampler_preset_constrain_with_json_schema  717 ms — parses directly, with
##                                                 exactly the keys demanded.
##
## 6.7x faster AND correct, because the grammar prunes the token space: the model
## cannot spend tokens on a fence or a preamble, so it does not. Without a schema
## this is no better than asking in prose — the caller still has to dig the object
## out of the chatter (world_compiler._extract_json exists for precisely that).
##
## BUT A SCHEMA IS NOT FREE, and the cost is invisible until it is enormous.
## `set_sampler_preset_*` REPLACES the whole sampler config — measured by reading
## the config back out of the worker log — so a grammar-constrained call runs with
## no top-k, no top-p, no temperature and no repetition penalty. Pure sampling
## from the raw distribution. NobodyWhoSamplerBuilder has no grammar step, so
## there is no supported way to have both.
##
## That is survivable while the model is confident and catastrophic when it is
## not. A three-key schema wrote a good tagline in 2559 ms; the six-key world
## schema, one field of which is an array of 5-7 objects, produced grammar-valid
## WORD SALAD at 84 tok/s — "births freely Attendance ensemble span mind plague".
##
## So: use a schema to EXTRACT, never to INVENT. `prose()` below is the other
## half. See docs/LocalLLM-Tuning.md.
##
## Returns "" when unusable.
## `wait` overrides GEN_DEADLINE for a call somebody is SITTING THERE WAITING FOR.
## Measured: an ask from the town map took 180 s once in five, because a schema
## call runs with no sampler chain and a degenerate one runs to the deadline.
## Three minutes is fine for a background pass and unplayable at a counter.
func complete_json(prompt: String, schema := "", wait := 0.0) -> String:
	if not available():
		return ""
	if _model == null and not _ensure_nodes(""):
		return ""
	# Take the lock BEFORE touching the node. A caller that waited here may have
	# been waiting on a call whose deadline expired and freed the node out from
	# under it, so the node has to be checked on this side of the wait.
	while _json_busy:
		await _json_free
	_json_busy = true
	_json_gen += 1
	var gen := _json_gen
	at_work["json"] = true
	if _leaving or not await _ensure_json_chat() or _leaving:
		at_work.erase("json")
		_deliver("")
		return ""
	# The sampler is set EVERY call, not once, because `prose()` and this share the
	# node and each clobbers the other's config.
	if schema != "" and _json_chat.has_method("set_sampler_preset_constrain_with_json_schema"):
		_json_chat.call("set_sampler_preset_constrain_with_json_schema", schema)
		_json_prose = false
	elif _json_chat.has_method("set_sampler_preset_json"):
		_json_chat.call("set_sampler_preset_json")
		_json_prose = false
	# Stateless per call, for the same reason turns are: every prompt carries its
	# own context, so an accumulating conversation is pure cost.
	if _json_chat.has_method("reset_context"):
		_json_chat.call("reset_context")
	_json_partial = ""
	_json_blank = false
	_json_chat.call("ask" if _json_chat.has_method("ask") else "say", prompt)
	# The timer always fires, answer or not, so it carries the id of the call it
	# was armed for — otherwise a deadline left over from a call that finished in
	# time would go off in the middle of a perfectly healthy later one.
	get_tree().create_timer(GEN_DEADLINE if wait <= 0.0 else wait).timeout.connect(_on_deadline.bind(gen))
	var out: String = await _json_done
	if not _json_blank:
		return out
	_json_blank = false
	var tight := compact_schema(schema)
	return "" if tight == schema else await complete_json(prompt, tight, wait)


## Blank lines are legal JSON, and with no sampler behind the grammar the model can
## write nothing else: 21 744 of them after a long rest, three minutes in which the
## player's next two turns got no answer. Forty in a row is not an indent: stop there,
## and ask again with the schema that allows none.
const BLANK_RUN := 40
var _json_blank := false


func runs_blank(text: String) -> bool:
	return text.length() >= BLANK_RUN and text.right(BLANK_RUN).strip_edges() == ""


func _on_json_token(t: String) -> void:
	_json_partial += t
	if _json_blank or _json_prose or not runs_blank(_json_partial):
		return
	_json_blank = true
	if _json_chat.has_method("stop_generation"):
		_json_chat.call("stop_generation")
	get_tree().create_timer(3.0).timeout.connect(_on_deadline.bind(_json_gen))      # if it will not stop


## PL-13: NobodyWho compiles a JSON schema with llguidance, whose default lets
## ANY run of whitespace sit between two tokens. With no sampler chain behind the
## grammar, the Worldsmith's cast call wrote 53 386 chars of newlines and spaces
## and nothing else until GEN_DEADLINE. So: one line, no newlines, but the
## ": " and ", " this model writes by habit. Measured, the other two settings:
## - bare `whitespace_flexible: false` ({"a":"b"}) pushed it off its tokens —
##   codex and quests came back [] and a three-key object wrote prose inside its
##   first string for 83 039 chars;
## - `whitespace_pattern` is SILENTLY IGNORED by the llguidance in v9.6.0 — the
##   runaway was byte-identical with it set.
## The key is read on the ROOT object only. Applied by the Worldsmith alone: on
## Chronicle's calls it made 2 of 3 world-tick events open with a stray ": ",
## and those calls were never measured looping.
## Spliced as text: a parse/stringify round trip turns `"minItems":3` into 3.0.
func compact_schema(schema: String) -> String:
	var s := schema.strip_edges()
	if not s.begins_with("{") or s.contains("x-guidance"):
		return schema
	var rest := s.substr(1).strip_edges()
	return '{"x-guidance":{"whitespace_flexible":false,"key_separator":": ","item_separator":", "}' \
		+ ("" if rest.begins_with("}") else ",") + rest


## Speech to text, in this process. NobodyWhoSTT ships with the same extension
## as the narrator and the encoder; it wants its own whisper GGUF, matched by
## name for the same reason the encoder is.
const STT_HINTS := ["whisper", "stt", "ggml-base", "ggml-small", "ggml-tiny"]

var _stt: Node = null


func stt_model_file() -> String:
	var d := DirAccess.open(MODEL_DIR)
	if d == null:
		return ""
	for f in d.get_files():
		var lf := f.to_lower()
		if not lf.ends_with(".gguf") and not lf.ends_with(".bin"):
			continue
		for h in STT_HINTS:
			if lf.find(h) >= 0:
				return MODEL_DIR + "/" + f
	return ""


func stt_available() -> bool:
	if Api.test_mode:
		return false
	return ClassDB.class_exists("NobodyWhoSTT") and stt_model_file() != ""


## Transcribe a WAV already on disk. "" when unusable, so the caller can say so
## in the world's voice rather than surfacing a status code.
func transcribe(wav_path: String) -> String:
	if not stt_available():
		return ""
	if _stt == null or not is_instance_valid(_stt):
		_stt = ClassDB.instantiate("NobodyWhoSTT")
		if _stt == null:
			return ""
		_stt.set("model_path", ProjectSettings.globalize_path(stt_model_file()))
		_stt.set("language", "en")
		add_child(_stt)
		if _stt.has_method("start_worker"):
			_stt.call("start_worker")
	at_work["ears"] = true
	_stt.call("transcribe_file", ProjectSettings.globalize_path(wav_path))
	var heard := str(await _stt.transcription_finished)
	at_work.erase("ears")
	return heard


## Free prose from the local model, with a sampler that has actually been tuned.
##
## This is the FIRST half of every generative call: think here, then hand the
## result to `complete_json` with a schema to serialise it. Doing both at once is
## what the literature calls premature serialization, and an 8B model is squarely
## in the class that pays for it — measured here as word salad, not as a subtle
## quality dip.
##
## The numbers are the usual llama.cpp defaults rather than anything clever: top-k
## 40, top-p 0.95, temperature 0.7, and a mild repetition penalty over the last 64
## tokens. They exist because the grammar path silently has NONE of them.
const PROSE := {"top_k": 40, "top_p": 0.95, "temp": 0.7, "pen_last": 64, "pen_repeat": 1.1}

func prose(prompt: String) -> String:
	if not available():
		return ""
	if _model == null and not _ensure_nodes(""):
		return ""
	while _json_busy:
		await _json_free
	_json_busy = true
	_json_gen += 1
	var gen := _json_gen
	at_work["json"] = true
	if _leaving or not await _ensure_json_chat() or _leaving:
		at_work.erase("json")
		_deliver("")
		return ""
	if not _json_prose:
		var b: Object = ClassDB.instantiate("NobodyWhoSamplerBuilder")
		if b != null and b.has_method("top_k"):
			_json_chat.call("set_sampler_config", b.call("top_k", PROSE["top_k"]) \
				.call("top_p", PROSE["top_p"], 1).call("temperature", PROSE["temp"]) \
				.call("penalties", PROSE["pen_last"], PROSE["pen_repeat"], 0.0, 0.0) \
				.call("dist"))
			_json_prose = true
	if _json_chat.has_method("reset_context"):
		_json_chat.call("reset_context")
	_json_partial = ""
	_json_chat.call("ask" if _json_chat.has_method("ask") else "say", prompt)
	get_tree().create_timer(GEN_DEADLINE).timeout.connect(_on_deadline.bind(gen))
	return await _json_done


## The single exit from a JSON call. Everything that can end one — the answer,
## `worker_failed`, the deadline — comes through here, so the lock is released
## exactly once and by whoever got there first.
func _deliver(text: String) -> void:
	if not _json_busy:
		return   # a late answer from a call that already gave up; drop it
	_json_busy = false
	_json_done.emit(text)
	_json_free.emit()


## A generation that overran its context did not fail — it HUNG. No
## `response_finished`, no `worker_failed`, no error the extension surfaced;
## the worker simply never came back, and a probe with a deliberately tiny
## context could not even be shut down afterwards. So a deadline is not belt and
## braces here, it is the only thing that notices.
##
## The node is thrown away rather than reused: a worker that missed its deadline
## is in a state this code cannot reason about, and freeing it also disconnects
## its signals, which is what stops a late answer from being handed to whichever
## call happens to be waiting next.
func _on_deadline(gen: int) -> void:
	if gen != _json_gen or not _json_busy:
		return
	push_warning("LocalGM: JSON generation exceeded its deadline after %d chars — discarding the worker. Head: %s … Tail: %s" % [_json_partial.length(), _json_partial.left(600).c_escape(), _json_partial.right(200).c_escape()])
	if _json_chat != null and is_instance_valid(_json_chat):
		_json_chat.queue_free()
	_json_chat = null
	_deliver("")


## Stop mid-sentence. NobodyWhoChat exposes `stop_generation`; the player pressing
## cancel used to set a flag that the SSE read loop polled, which does not exist
## any more now the turn runs in this process.
func stop() -> void:
	if _chat != null and is_instance_valid(_chat) and _chat.has_method("stop_generation"):
		_chat.call("stop_generation")
	if _busy:
		_busy = false
		Api.sse_done.emit(false)


func _on_token(tok: String) -> void:
	Api.sse_delta.emit(tok)


func _on_finished(_full: String) -> void:
	at_work.erase("turn")
	if _leaving:
		return      # half a page: nothing in it has happened
	_busy = false
	Api.sse_done.emit(true)


## Speak one turn, emitting `Api.sse_delta` / `sse_done` so every downstream
## listener is unchanged. Returns false if no model is loadable — the caller
## surfaces that, it does not paper over it.
func stream(message: String, system_prompt := "") -> bool:
	if _busy or _leaving or not _ensure_nodes(system_prompt):
		return false
	_busy = true
	# Each turn is STATELESS, and deliberately so.
	#
	# NobodyWhoChat keeps a conversation, but this game's context does not live
	# in one: `Composer.envelope()` rebuilds the whole situation every turn —
	# sheet, scene, clock, inventory, cast, quests, recalled beats — and
	# Chronicle owns long-term memory. Letting the chat ALSO accumulate history
	# means sending all of that twice and growing without bound.
	#
	# Measured: turn 2 cost MORE than turn 1 (51.7s against 41.6s) on a warm
	# model, which is backwards, because the second envelope pushed the
	# conversation past the 4096-token context and it began re-processing.
	# Clearing first makes every turn cost what the first one did.
	if _chat.has_method("reset_context"):
		_chat.call("reset_context")
	_tune_narrator()
	# `ask` is the current name; `say` is deprecated upstream and warns on every
	# turn. Fall back for older builds of the extension rather than requiring one.
	at_work["turn"] = true
	_chat.call("ask" if _chat.has_method("ask") else "say", message)
	return true
