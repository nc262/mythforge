extends Node
## Sfx — sounds and the score. Effects are one-shots, synthesized by
## scripts/make_sfx.py. Music is real recordings: scripts/fetch_music.py fetched
## them and wrote assets/music/tracks.json, which says who made each one, under
## what licence, and which mood in which kind of world it suits.
##
## THE ENGINE PICKS THE MUSIC, from where the player stands and whether steel is
## out. The narrator may only colour a scene with one of CUES; it never names a track.

var enabled := true
var ambient_enabled := true
var ambient_volume := 0.6

var _players := {}
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _front_is_a := true
var _fades := {}          # player → the tween moving its volume

## Every mood the game can be in. tracks.json must cover each one for each family
## of world, and self_check says so.
const MOODS: Array[String] = ["title", "tavern", "town", "travel", "dungeon", "battle",
	"boss", "calm", "victory"]

## The narrator's words → a mood. "battle" is not one of them: a fight is the
## engine's to call, so the most the story gets is tension.
const CUES := {"battle": "dungeon", "combat": "dungeon", "fight": "dungeon", "danger": "dungeon",
	"tense": "dungeon", "eerie": "dungeon", "dread": "dungeon", "fear": "dungeon",
	"ominous": "dungeon", "suspense": "dungeon", "sorrow": "calm", "somber": "calm",
	"grief": "calm", "triumph": "victory", "triumphant": "victory", "victory": "victory"}

const PLACE_MOOD := {"tavern": "tavern", "home": "calm", "wilds": "travel", "ruin": "dungeon", "dungeon": "dungeon"}
const DARK_WORDS := "\\b(cave|cavern|crypt|tomb|barrow|catacomb|cellar|sewer|dungeon|ruin|mine|tunnel|lair|undercroft|vault|derelict|undercity)s?\\b"
const TAVERN_WORDS := "\\b(tavern|taproom|common room|inn|bar|pub|alehouse|mead.?hall|noodle|cantina|caf[eé]|galley)\\b"

const FADE := 2.0         # seconds one track takes to give way to the next

var tracks := {}          # id → {title, author, licence, source, moods: {mood: [family]}}
var now := ""             # the track that is playing
var _mood := ""           # what the scene calls for…
var _family := ""         # …in this kind of world
var _cue := ""            # a colour over the scene, for one track
var _heard: Array = []    # ids, oldest first: how a shuffle avoids what you just had


## MIL §15 — the interaction vocabulary, in three loudness tiers. UI feedback
## is felt not heard; rewards are warmer; ceremony is the loudest thing in the
## game. Tiers come from Ui.MIX so the whole mix is tuned in one place.
const UI_SOUNDS := ["ui_hover", "ui_click", "ui_open", "ui_close", "ui_back", "ui_deny"]
const REWARD_SOUNDS := ["equip", "purchase", "loot", "quest", "page", "travel", "save", "turn", "crit", "chime"]
const CEREMONY_SOUNDS := ["levelup"]

var _last_ui := {}   # name → msec of last play (hover gating, no stacking)


func _ready() -> void:
	for n in UI_SOUNDS + REWARD_SOUNDS + CEREMONY_SOUNDS + ["dice", "hit", "sting"]:
		var stream = load("res://assets/sfx/%s.wav" % n)
		if stream == null:
			continue
		var p := AudioStreamPlayer.new()
		p.stream = stream
		p.volume_db = _tier_db(n)
		add_child(p)
		_players[n] = p
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for mp in [_music_a, _music_b]:
		mp.volume_db = -80.0
		mp.finished.connect(_on_track_end.bind(mp))
		add_child(mp)
	tracks = Rules._load_json("res://assets/music/tracks.json")


func _tier_db(n: String) -> float:
	if n in UI_SOUNDS:
		return float(Ui.MIX["ui"])
	if n in CEREMONY_SOUNDS:
		return float(Ui.MIX["ceremony"])
	return float(Ui.MIX["reward"])


func play(n: String) -> void:
	if enabled and _players.has(n):
		_players[n].play()


## The MIL entry point for every interaction sound. Rate-gates repeats (a
## hover sweep across a rail must not machine-gun) and never stacks a sound
## on itself — a retrigger cuts the first, per the mix law.
func ui(n: String) -> void:
	if not enabled or not _players.has(n):
		return
	var now := Time.get_ticks_msec()
	var gate := int(float(Ui.DELAY["hover_gate"]) * 1000.0)
	if now - int(_last_ui.get(n, -9999)) < gate:
		return
	_last_ui[n] = now
	var p: AudioStreamPlayer = _players[n]
	if p.playing:
		p.stop()
	p.play()


func _vol_db() -> float:
	return linear_to_db(clampf(ambient_volume, 0.05, 1.0)) - 5.0


## What the ground under the player sounds like. Closed list, engine's facts only.
func mood_here() -> String:
	if Combat.active():
		return "boss" if Combat.has_dire() else "battle"
	var spot := GameState.spot().to_lower()
	var away := GameState.out_of_town()
	var here := "" if away else GameState.here()
	var kind := ""
	for l in GameState.places():
		if str(l.get("name", "")) == here:
			kind = str(l.get("kind", ""))
	if kind == "tavern" or (not away and _says(TAVERN_WORDS, spot)):
		return "tavern"
	if _says(DARK_WORDS, spot) or _says(DARK_WORDS, here.to_lower()):
		return "dungeon"
	if away:
		return "travel"
	if kind == "landmark":      # a watchpost on the valley road, or a plaza downtown
		return "town" if WorldSkin.family_for_id(GameState.world_id()) in ["cyber", "everyday", "steam", "space"] else "travel"
	return str(PLACE_MOOD.get(kind, "town"))


func _says(words: String, text: String) -> bool:
	return RegEx.create_from_string(words).search(text) != null


## Match the music to the scene. Cheap to call: the same scene keeps its track.
func follow() -> void:
	music(mood_here(), WorldSkin.family_for_id(GameState.world_id()))


func music(mood: String, family: String) -> void:
	if mood == _mood and family == _family:
		return
	var won := _cue == "victory" and _mood in ["battle", "boss"]
	_mood = mood
	_family = family
	if won:      # the fight is over, its victory is not: the new scene waits for the track to end
		return
	_cue = ""
	_play_next()


## One track of another colour, and then back to the scene. "" ends it early.
func cue(mood: String) -> void:
	if mood == _mood:
		mood = ""
	if mood == _cue or Combat.active():      # a fight owns its own score
		return
	_cue = mood
	_play_next()


## The tracks that suit a mood in a kind of world.
func pool(mood: String, family: String) -> Array:
	return tracks.keys().filter(func(id): return family in tracks[id]["moods"].get(mood, []))


## A pick from the half heard longest ago, so nothing comes straight back.
func pick(mood: String, family: String) -> String:
	var ids := pool(mood, family)
	if ids.is_empty():
		return ""
	ids.shuffle()
	ids.sort_custom(func(a, b): return _heard.find(a) < _heard.find(b))      # never heard is -1
	return str(ids[randi() % ceili(ids.size() / 2.0)])


func _play_next() -> void:
	play_track(pick(_cue if _cue != "" else _mood, _family))


## Fade over to one track by id; "" fades to silence.
func play_track(id: String) -> void:
	var front := _music_a if _front_is_a else _music_b
	var back := _music_b if _front_is_a else _music_a
	_fade(front, -80.0)
	now = ""
	if id == "" or not ambient_enabled:
		return
	var stream: AudioStream = load("res://assets/music/%s.ogg" % id)
	if stream == null:
		return
	now = id
	_heard.erase(id)
	_heard.append(id)
	_front_is_a = not _front_is_a
	back.stream = stream
	back.volume_db = -30.0      # from -80 a fade is silent for most of its length
	back.play()
	_fade(back, _vol_db())


func _fade(p: AudioStreamPlayer, to: float) -> void:
	if _fades.has(p):
		_fades[p].kill()
	var tw := create_tween()
	_fades[p] = tw
	tw.tween_property(p, "volume_db", to, FADE)
	if to <= -80.0:
		tw.tween_callback(p.stop)


## A track ran out by itself: a cue is spent, and the scene gets another of its own.
func _on_track_end(p: AudioStreamPlayer) -> void:
	if p != (_music_a if _front_is_a else _music_b):
		return
	_cue = ""
	_play_next()


func set_ambient(on: bool, volume: float) -> void:
	ambient_volume = volume
	if on != ambient_enabled:
		ambient_enabled = on
		_play_next()      # off: fades out. On: the scene starts again
	elif on and now != "":
		var front := _music_a if _front_is_a else _music_b
		if _fades.has(front):
			_fades[front].kill()
		front.volume_db = _vol_db()
