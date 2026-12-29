"""Fetch, level and catalogue the game's music. Run from the repo root:

    python scripts/fetch_music.py

TRACKS below is the only list. For each one this reads the licence off the
track's OWN page (or its own record in the composer's catalogue) and stops if it
is not CC0 or CC-BY 4.0, downloads the original into assets-cc0/music/
(gitignored), trims dead air, evens out the loudness, and writes:

    godot/assets/music/<id>.ogg     what the game plays
    godot/assets/music/tracks.json  what plays when, and who made it
    godot/assets/music/SOURCE.md    the same credits, for a person

A file already downloaded or converted is kept: delete it to redo it. ffmpeg
comes from the imageio_ffmpeg package.

What the player hated was a synthesizer holding one chord on a loop, so nothing here
may be that. Seven picks were dropped for measuring too much like the old pads: a
spectrum more than 0.87 like itself a second later, and few new notes.
"""
import html, json, re, subprocess, sys, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import imageio_ffmpeg

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "assets-cc0" / "music"
OUT = ROOT / "godot" / "assets" / "music"
FF = imageio_ffmpeg.get_ffmpeg_exe()
CATALOGUE = "https://incompetech.com/music/royalty-free/pieces.json"
OGA = "https://opengameart.org/content/"
LUFS = -20.0    # the loudness every track is brought to
PEAK = -1.0     # a quiet track with loud peaks stops short of the target instead of clipping

# families: F fantasy  N norse  P pirate  S steam  H horror  C cyber  X space  E everyday
FAM = dict(F="fantasy", N="norse", P="pirate", S="steam", H="horror", C="cyber", X="space", E="everyday")

# (title in Kevin MacLeod's catalogue, or "page/file" on OpenGameArt) -> {mood: families}
TRACKS = {
    # ── the title screen, before any world is chosen
    "fantasy-orchestral-theme/FantasyOrchestralTheme_1.mp3": {"title": "FNPSHCXE"},
    "Magistar": {"title": "FNPSHCXE"},
    "Heroic Age": {"title": "FNPSHCXE"},
    "Americana": {"title": "FNPSHCXE", "travel": "PSE"},
    # ── taverns, bars, noodle stands
    "medieval-the-old-tower-inn/The_Old_Tower_Inn.mp3": {"tavern": "F"},
    "medieval-the-bards-tale/The_Bards_Tale.mp3": {"tavern": "F"},
    "medieval-minstrel-dance/Minstrel_Dance_0.mp3": {"tavern": "F"},
    "medieval-kings-feast/Kings_Feast_0.mp3": {"tavern": "FN"},
    "Master of the Feast": {"tavern": "FN"},
    "The Britons": {"tavern": "FN"},
    "viking-tales/ditty_at_the_camp.wav": {"tavern": "N"},
    "Galway": {"tavern": "P"},
    "Fiddles McGinty": {"tavern": "P"},
    "Kings of Tara": {"tavern": "P"},
    "Olde Timey": {"tavern": "S"},
    "Mister Exposition": {"tavern": "S"},
    "Fig Leaf Rag": {"tavern": "S"},
    "Teller of the Tales": {"tavern": "H"},
    "Suonatore di Liuto": {"tavern": "H"},
    "Heavy Heart": {"tavern": "H"},
    "Dub Feral": {"tavern": "CX", "calm": "CX"},
    "Backed Vibes": {"tavern": "CX"},
    "Late Night Radio": {"tavern": "CE"},
    "Jerry Five": {"tavern": "X"},
    "Local Forecast - Slower": {"tavern": "E"},
    "chill-lofi-inspired/ChillLofiR_0.mp3": {"tavern": "E"},
    # ── towns and cities
    "medieval-market-day/Market_Day.mp3": {"town": "F"},
    "medieval-harvest-season/harvestseason_2.mp3": {"town": "F"},
    "town-theme-rpg/TownTheme.mp3": {"town": "F"},
    "Village Consort": {"town": "F"},
    "Thatched Villagers": {"town": "FN"},
    "Pippin the Hunchback": {"town": "N"},
    "Celtic Impulse": {"town": "NP"},
    "Achaidh Cheide": {"town": "P"},
    "merchants-and-sea-salt/merchants_and_sea_salt.wav": {"town": "P"},
    "Court of the Queen": {"town": "S"},
    "Industrious Ferret": {"town": "S"},
    "March of the Spoons": {"town": "S"},
    "Myst on the Moor": {"town": "H"},
    "Lord of the Land": {"town": "H"},
    "Crowd Hammer": {"town": "H"},
    "cyberpunk-moonlight-sonata/Cyberpunk Moonlight Sonata v2.mp3": {"town": "C"},
    "electric-city/electric_city_-_part_1_loop.flac": {"town": "C"},
    "Thinking Out Loud": {"town": "C"},
    "Destiny Day": {"town": "X"},
    "Mesmerizing Galaxy": {"town": "X"},
    "Space 1990-B": {"town": "X"},
    "Carpe Diem": {"town": "E"},
    "Local Forecast": {"town": "E"},
    "On My Way": {"town": "E", "travel": "E"},
    # ── the road, the wilds, the open sea
    "medieval-exploration/Exploration_0.mp3": {"travel": "F"},
    "grasslands-theme/DST-GrassLands.mp3": {"travel": "F"},
    "Ascending the Vale": {"travel": "FN"},
    "Skye Cuillin": {"travel": "FN"},
    "viking-tales/vikings_at_shore.wav": {"travel": "N"},
    "treasure-hunter/treasure_hunter_0.mp3": {"travel": "P"},
    "pirates-orchestra-208/Pirate's Orchestra.mp3": {"travel": "P"},
    "Airship Serenity": {"travel": "S"},
    "Living Voyage": {"travel": "S"},
    "Willow and the Light": {"travel": "H"},
    "Lost Frontier": {"travel": "H"},
    "Night of the Owl": {"travel": "H"},
    "Space 1990": {"travel": "CX"},
    "endochde/endochde_3.mp3": {"travel": "C"},
    "Odyssey": {"travel": "X"},
    "Laser Groove": {"travel": "CX"},
    "Cattails": {"travel": "E"},
    # ── dungeons, and any scene the story calls tense
    "Vanishing": {"dungeon": "FNPSHE"},
    "Invariance": {"dungeon": "FNPSCX"},
    "Serpentine Trek": {"dungeon": "FNPSH"},
    "The Path of the Goblin King": {"dungeon": "FN"},
    "The House of Leaves": {"dungeon": "HE"},
    "Phantom from Space": {"dungeon": "CX"},
    "Basement Floor": {"dungeon": "CXE"},
    # ── fights
    "medieval-battle/battle_8.mp3": {"battle": "FN"},
    "battle-theme-a/battleThemeA.mp3": {"battle": "FPSH"},
    "Five Armies": {"battle": "FNPSH"},
    "Death and Axes": {"battle": "FNPSH"},
    "Darkling": {"battle": "FNPSH"},
    "electric-city/electric_city_-_part_2_loop.flac": {"battle": "C"},
    "Harmful or Fatal": {"battle": "CX"},
    "In a Heartbeat": {"battle": "CXE"},
    "Shiny Tech II": {"battle": "CX"},
    "Mistake the Getaway": {"battle": "E"},
    "The Way Out": {"battle": "E"},
    # ── fights with something dire in them
    "boss-battle-music/Juhani Junkala - Epic Boss Battle [Seamlessly Looping].wav": {"boss": "FNPSHCXE"},
    "Black Vortex": {"boss": "FNPSH"},
    "Colossus": {"boss": "FNPSH"},
    "Future Gladiator": {"boss": "CXE"},
    "Hiding Your Reality": {"boss": "CXE"},
    # ── home, rest and grief
    "fantasy-lament-for-a-warriors-soul/Lament_for_a_Warriors_Soul_REUPLOAD.mp3": {"calm": "FNH"},
    "The Parting": {"calm": "FNPS"},
    "Midnight Tale": {"calm": "FP"},
    "Frozen Star": {"calm": "N"},
    "With the Sea": {"calm": "PS"},
    "Gymnopedie No. 3": {"calm": "SHE"},
    "Ether Vox": {"calm": "CX"},
    "Rains Will Fall": {"calm": "E"},
    "Morning": {"calm": "E", "travel": "E"},
    # ── winning
    "medieval-victory-theme/victory_0.mp3": {"victory": "FNPSH"},
    "medieval-rejoicing/Rejoicing_0.mp3": {"victory": "FNPSH"},
    "Newer Wave": {"victory": "CXE"},
    "Nowhere Land": {"victory": "CXE"},
}


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def run(*args):
    return subprocess.run([FF, "-hide_banner", "-nostats", *map(str, args)],
                          capture_output=True, text=True, encoding="utf8", errors="replace").stderr


def slug(s):
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def source(key, pieces):
    """-> the credit for one track, and the address of its file. Raises on any other licence."""
    if "/" not in key:
        p = pieces[key]
        if p["license"] != "https://creativecommons.org/licenses/by/4.0/":
            raise SystemExit(f"{key}: licence is {p['license']}")
        return dict(title=key, author="Kevin MacLeod", licence="CC BY 4.0", source=p["url"]), p["url"]
    page, name = key.split("/", 1)
    t = get(OGA + page).decode("utf8", "replace")
    if "CC0" not in re.findall(r"license-name'>([^<]*)", t):
        raise SystemExit(f"{key}: its page does not say CC0")
    files = {urllib.parse.unquote(u.rsplit("/", 1)[1]): u for u in
             re.findall(r'href="(https://opengameart\.org/sites/default/files/[^"]+)"', t)}
    title = html.unescape(re.search(r"<title>(.*?) \| Open", t)[1])
    if page in ("viking-tales", "electric-city"):   # a page that holds several tracks
        title += ": " + re.sub(r"[_\-]+", " ", Path(name).stem.replace("_loop", "")).strip()
    author = re.search(r"Author:.*?<a [^>]*>(.*?)</a>", t, re.S)[1]
    return dict(title=title.split("(")[0].split(" [")[0].strip(), author=html.unescape(author), licence="CC0", source=OGA + page), files[name]


def level(raw, out):
    """Trim dead air, then ONE gain for the whole track, so its own quiet and loud stay."""
    cut = ("silenceremove=start_periods=1:start_threshold=-55dB,areverse,"
           "silenceremove=start_periods=1:start_threshold=-55dB,areverse")
    said = run("-i", raw, "-map", "0:a:0", "-af", cut + ",ebur128=peak=true", "-f", "null", "-")
    loud = float(re.findall(r"I:\s+(-?[\d.]+) LUFS", said)[-1])
    peak = float(re.findall(r"Peak:\s+(-?[\d.]+) dBFS", said)[-1])
    gain = min(LUFS - loud, PEAK - peak)
    said = run("-y", "-i", raw, "-map", "0:a:0", "-map_metadata", "-1", "-af", f"{cut},volume={gain:.2f}dB",
               "-ar", 44100, "-ac", 2, "-c:a", "libvorbis", "-q:a", 2, out)
    if not out.exists() or out.stat().st_size < 50_000:
        raise SystemExit(f"{raw.name}: ffmpeg made nothing\n{said[-800:]}")


def one(key, pieces):
    credit, url = source(key, pieces)
    ident = slug(credit["title"])
    raw, out = RAW / (ident + Path(urllib.parse.urlparse(url).path).suffix), OUT / (ident + ".ogg")
    if not raw.exists():
        raw.write_bytes(get(url))
    if not out.exists():
        level(raw, out)
    said = run("-i", out, "-af", "ebur128", "-f", "null", "-")
    lufs = float(re.findall(r"I:\s+(-?[\d.]+) LUFS", said)[-1])
    h, m, s = re.search(r"Duration: (\d+):(\d+):([\d.]+)", said).groups()
    print(f"{ident:45} {lufs:6.1f} LUFS {int(m)}:{int(float(s)):02} {out.stat().st_size / 1e6:5.1f} MB", flush=True)
    return ident, {**credit, "moods": {mood: [FAM[c] for c in fams] for mood, fams in TRACKS[key].items()}}


def main():
    RAW.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    pieces = {p["title"]: p for p in json.loads(get(CATALOGUE).decode("utf8", "replace"))}
    missing = [k for k in TRACKS if "/" not in k and k not in pieces]
    if missing:
        raise SystemExit(f"not in the catalogue: {missing}")
    with ThreadPoolExecutor(6) as pool:
        table = dict(pool.map(lambda k: one(k, pieces), TRACKS))
    if len(table) != len(TRACKS):
        raise SystemExit("two tracks share an id")
    (OUT / "tracks.json").write_text(json.dumps(table, indent="\t", ensure_ascii=False) + "\n", encoding="utf8", newline="\n")
    rows = "\n".join(f"| `{i}.ogg` | {t['title']} | {t['author']} | {t['licence']} | {t['source']} |" for i, t in table.items())
    (OUT / "SOURCE.md").write_text(f"""# The music: where every track came from

Written by `scripts/fetch_music.py`, from the same list as `tracks.json`. Change the
list there and run it again; an edit here is lost.

- **CC0** is public domain. No credit is owed; it is given anyway.
- **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/) needs the credit shown to
  players: Settings, "Music credits". Changed from the originals: silence trimmed at both
  ends, loudness evened out, converted to Ogg Vorbis.

The originals are in `assets-cc0/music/`, which git ignores.

| File | Title | Author | Licence | Source |
|---|---|---|---|---|
{rows}
""", encoding="utf8", newline="\n")
    for stale in {p.stem for p in OUT.glob("*.ogg")} - set(table):
        (OUT / (stale + ".ogg")).unlink()
        (OUT / (stale + ".ogg.import")).unlink(missing_ok=True)
        print("dropped, not in the list any more:", stale)
    print(len(table), "tracks,", round(sum(p.stat().st_size for p in OUT.glob("*.ogg")) / 1e6), "MB")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf8")
    main()
