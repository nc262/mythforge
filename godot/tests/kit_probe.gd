extends Node
## The one download, against a web server of its own that behaves as badly as a real line:
## it hangs up halfway, sends rubbish, refuses, and forgets how to carry on. No internet,
## and nothing outside a temporary folder. Real addresses: installer/clean-room.

const PORT := 8197
var _srv := TCPServer.new()
var _open: Array = []             # {peer, head, body, at}
var _files := {}                  # name -> bytes
var _asked := {}                  # name -> [first byte wanted, each time]
var _rule := {}                   # name -> what goes wrong
var _dir := ""
var _bad := 0


func check(what: String, ok: bool, saw = "") -> void:
	print("  %s %s%s" % ["ok  " if ok else "FAIL", what, "" if ok else "   saw: %s" % saw])
	_bad += int(not ok)


func part(name: String, bytes: PackedByteArray, more := {}) -> Dictionary:
	_files[name] = bytes
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	var p := {"brings": "sculptor", "what": "test", "to": "app://kit/" + name, "url": "http://127.0.0.1:%d/%s" % [PORT, name],
		"size": bytes.size(), "sha256": h.finish().hex_encode()}
	p.merge(more, true)
	return p


func run(list: Array) -> void:
	Kit.parts = list
	Kit.start()
	var until := Time.get_ticks_msec() + 25000
	while Kit.on and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	check("came to an end", not Kit.on, Kit.line)


func whole(name: String) -> bool:
	return FileAccess.get_file_as_bytes(_dir + "/kit/" + name) == _files[name] and not FileAccess.file_exists(_dir + "/kit/" + name + ".part")


func _ready() -> void:
	Api.test_mode = true
	_dir = OS.get_temp_dir().path_join("mythforge-kit-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(_dir + "/kit")
	Kit.root = _dir
	Kit.wait = 0.2
	if _srv.listen(PORT, "127.0.0.1") != OK:
		print("KIT-PROBE FAILED: port %d is taken" % PORT); get_tree().quit(1); return
	var big := Crypto.new().generate_random_bytes(3_000_000)
	var small := Crypto.new().generate_random_bytes(50_000)

	var real: Array = JSON.parse_string(FileAccess.get_file_as_string(Kit.LIST))
	var odd := []
	for q in real:
		var u: String = q["url"]
		if not u.begins_with("https://") or u.contains("/main/") or u.contains("/latest/") or str(q["sha256"]).length() != 64 or int(q["size"]) <= 0 or not Kit.SAYS.has(q["brings"]):
			odd.append(q["to"])
	check("the real list is whole, and every address names one version", real.size() == 22 and odd.is_empty(), odd)
	check("it brings every model the sculptor needs", Sculptor.MODELS.all(func(m): return real.any(func(p): return p["to"].ends_with("/%s.gguf" % m))))

	_rule["hangs-up.bin"] = "half"
	var list := [part("hangs-up.bin", big), part("fine.bin", small)]
	await run(list)
	check("a line that broke is carried on, not begun again", whole("hangs-up.bin") and _asked["hangs-up.bin"].size() == 2 and _asked["hangs-up.bin"][1] > 1_000_000, _asked)
	check("and the next file follows", whole("fine.bin"))
	check("nothing is left to fetch", Kit.missing().is_empty() and Kit.left() == 0)
	await run(list)
	check("a second run asks for nothing", _asked["fine.bin"].size() == 1, _asked)

	_rule["once.bin"] = "rubbish-once"
	_rule["always.bin"] = "rubbish"
	await run([part("once.bin", small), part("always.bin", small), part("after.bin", small)])
	check("a damaged file is fetched again", whole("once.bin") and _asked["once.bin"].size() == 2, _asked["once.bin"])
	check("one that is always damaged is never kept", not FileAccess.file_exists(_dir + "/kit/always.bin") and not FileAccess.file_exists(_dir + "/kit/always.bin.part"))
	check("and does not hold up the rest", whole("after.bin") and "damaged" in Kit.line, Kit.line)

	_rule["refused.bin"] = "refuse-once"
	_rule["stubborn.bin"] = "no-middle"
	FileAccess.open(_dir + "/kit/stubborn.bin.part", FileAccess.WRITE).store_buffer(small.slice(0, 9000))
	await run([part("refused.bin", small), part("stubborn.bin", small)])
	check("a refusal is tried again", whole("refused.bin"))
	check("a server that cannot carry on is asked from the top", whole("stubborn.bin"), _asked["stubborn.bin"])

	# Closed halfway and opened again: the half is still there, and is used.
	_rule["paused.bin"] = "slow"
	Kit.parts = [part("paused.bin", big)]
	Kit.start()
	while Kit._got(Kit.parts[0]) < 400_000:
		await get_tree().process_frame
	Kit.pause()
	await get_tree().create_timer(1.2).timeout
	var half := Kit._got(Kit.parts[0])
	check("pausing stops it and keeps the half", half > 0 and half < big.size() and not Kit._running, half)
	_rule.erase("paused.bin")
	await run(Kit.parts)
	check("and it carries on from there", whole("paused.bin") and _asked["paused.bin"][-1] == half, [half, _asked["paused.bin"]])

	# Somebody else is writing it: hands off.
	var p := part("shared.bin", small)
	var theirs := FileAccess.open(_dir + "/kit/shared.bin.part", FileAccess.WRITE)
	theirs.store_buffer(small.slice(0, 100))
	var said := await Kit._fetch(p)
	check("a file another copy is writing is left alone", said.begins_with("Another copy") and not _asked.has("shared.bin"), said)
	theirs.close()

	var zp := ZIPPacker.new()
	zp.open(_dir + "/t.zip")
	for n in ["bin/run.exe", "bin/lib.dll"]:
		zp.start_file(n); zp.write_file(n.to_utf8_buffer()); zp.close_file()
	zp.close()
	await run([part("t.zip", FileAccess.get_file_as_bytes(_dir + "/t.zip"), {"to": "app://kit/run.exe", "unpack": true})])
	check("an archive is unpacked and thrown away", FileAccess.file_exists(_dir + "/kit/run.exe") and FileAccess.file_exists(_dir + "/kit/lib.dll")
		and not FileAccess.file_exists(_dir + "/kit/run.exe.part"))

	for f in DirAccess.get_files_at(_dir + "/kit"):
		DirAccess.remove_absolute(_dir + "/kit/" + f)
	for f in ["/t.zip", "/kit", ""]:
		DirAccess.remove_absolute(_dir + f)
	print("KIT-PROBE OK" if _bad == 0 else "KIT-PROBE FAILED (%d)" % _bad)
	get_tree().quit(_bad)


## Just enough of a web server.
func _process(_d: float) -> void:
	while _srv.is_connection_available():
		_open.append({"peer": _srv.take_connection(), "head": "", "body": null, "at": 0, "stop": -1, "step": 1 << 18})
	for c in _open.duplicate():
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_open.erase(c)
			continue
		if c["body"] == null:
			var n := peer.get_available_bytes()
			if n > 0:
				c["head"] += peer.get_utf8_string(n)
			if c["head"].contains("\r\n\r\n"):
				_answer(c)
			continue
		var body: PackedByteArray = c["body"]
		var end: int = body.size() if c["stop"] < 0 else c["stop"]
		if c["at"] < end:
			var sent: Array = peer.put_partial_data(body.slice(c["at"], mini(end, c["at"] + c["step"])))
			c["at"] += int(sent[1])
		else:
			peer.disconnect_from_host()
			_open.erase(c)


func _answer(c: Dictionary) -> void:
	var name: String = c["head"].get_slice(" ", 1).trim_prefix("/")
	var from := 0
	var want := RegEx.create_from_string("(?i)range: bytes=(\\d+)-").search(c["head"])
	if want != null:
		from = int(want.get_string(1))
	_asked.get_or_add(name, []).append(from)
	var first: bool = _asked[name].size() == 1
	var bytes: PackedByteArray = _files[name]
	var rule := str(_rule.get(name, ""))
	if rule == "refuse-once" and first:
		c["body"] = "HTTP/1.1 503 Busy\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_utf8_buffer()
		return
	if rule == "rubbish" or (rule == "rubbish-once" and first):
		bytes = bytes.duplicate()
		bytes[bytes.size() / 2] ^= 255
	if rule == "no-middle":
		from = 0
	if rule == "slow":
		c["step"] = 20000
	var head := "HTTP/1.1 %s\r\nContent-Length: %d\r\n%sConnection: close\r\n\r\n" % ["206 Partial Content" if from > 0 else "200 OK", bytes.size() - from,
		"Content-Range: bytes %d-%d/%d\r\n" % [from, bytes.size() - 1, bytes.size()] if from > 0 else ""]
	c["body"] = head.to_utf8_buffer() + bytes.slice(from)
	if rule == "half" and first:
		c["stop"] = c["body"].size() / 2
