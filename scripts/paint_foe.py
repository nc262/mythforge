#!/usr/bin/env python3
"""Paint creatures, heroes and their weapons the way scripts/sculpt.py needs them: whole body, nothing behind it.

    python scripts/paint_foe.py kobold wolf ...      then look at them, then sculpt.py

Uses a ComfyUI already running on this PC (127.0.0.1:8188) with FLUX.2 klein 4B (Apache-2.0),
and leaves nothing in its output folder. Z-Image-Turbo took 19 s a step on this card. Pictures land in assets-cc0/trellis/in/<slug>.png.
A second number after a slug (kobold:7) is the seed, for when the first is no good.
"""
import json
import os
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets-cc0", "trellis", "in")
HOST = "http://127.0.0.1:8188"
# Thick, separate limbs: the sculptor guesses what it cannot see, and loses what is thin.
STANCE = "Full body from head to toe, standing, seen from the front, limbs and weapon held clear of the body"
BEAST = ("Wildlife photograph of the whole animal, all its feet flat on the floor, seen from the front quarter, "
         ""
         "natural animal anatomy, no clothes, no weapon")
STYLE = ("%s. %s, %s. Highly detailed realistic dark fantasy design, rich natural "
         "colours, soft even studio light. A single figure alone, centred, on a plain flat light grey "
         "background, no ground, no scenery, no smoke, no text.")
BEASTS = ["giant-rat", "giant-spider", "wolf"]
# Heroes are painted in key colours, like a green screen: the board swaps blue for the
# player's skin and green for their hair (scenes/combat/hero_skin.gdshader). Their fists
# are empty, because the board puts whatever is equipped into them.
HERO = ("adventurer with bright cobalt-blue skin, blue face, blue neck, blue bare hands, and bright pure green hair. "
        "Handsome heroic face, confident")
LEATHER = ("Fitted layered brown leather armour with stitched panels, shoulder guards, bracers, belt with pouches, "
           "dark grey linen trousers, tall leather boots, short plain brown wool cloak on the back, nothing blue or green in the clothes")
FISTS = ("Full body from head to toe, standing, seen from the front, feet apart, arms held a little away from the body, "
         "both hands closed into empty fists, no weapon, no gloves")
THING = "The whole object upright, seen flat from the front, nobody holding it"
KIND = {"hero": (FISTS, "heroic"), "prop": (THING, "well made and well used")}
BODY = {
    "hero-leather-male": "A strong lean young man, an " + HERO + ". Short tousled green hair, clean-shaven. " + LEATHER,
    "hero-leather-female": "An athletic young woman, an " + HERO + ". Shoulder-length hair tied back, green. " + LEATHER,
    "prop-sword": "A knightly longsword, very long slender tapering steel blade, wide straight brass cross-guard, long dark leather two-hand grip, small round brass pommel, point downwards",
    "prop-staff": "A tall gnarled wooden quarterstaff, dark oak, leather-wrapped grip in the middle, iron cap at both ends",
    "prop-dagger": "A steel dagger, thick double-edged blade, brass guard, dark leather grip",
    "prop-shield": "A round wooden oak shield with an iron rim, iron boss in the centre and iron studs, painted planks",
    "kobold": "A small wiry kobold, a humanoid lizard covered in rust-red scales like a tiny wingless dragon, long crocodile snout with little teeth, two swept-back horns, frilled cheeks, long scaly tail, no fur, ragged leather harness and loincloth, holding a short thick spear upright in one hand",
    "skeleton": "An animated human skeleton warrior, weathered ivory-white bones, dented iron helmet, scraps of rusted chainmail on the ribs and hips, a notched broad sword in one hand and a round wooden shield in the other",
    "giant-rat": "A monstrous giant sewer rat walking on exactly four legs, side three-quarter view, long low horizontal body, matted brown fur, scarred pink ears, bared yellow teeth, thick bald pink tail stretched out behind",
    "giant-spider": "One huge tarantula seen from the front and well above, legs spread out evenly like a star, four legs on the left side and four legs on the right side, black hairy body, round abdomen with dark red markings, shining black eyes, two fangs",
    "orc": "A fierce muscular orc warrior, grey-green skin, tusks, black topknot, red war paint, spiked iron shoulder plate, fur and leather kilt, heavy boots, a big jagged battle axe in one hand",
    "bandit": "A lean human bandit in a dark hood with a cloth mask over the mouth, worn brown leather armour, belts and pouches, tall boots, holding one short sword in the right hand, the left hand an empty open fist",
    "cultist": "A human cultist in heavy dark crimson hooded robes with black trim, the whole face covered by a smooth bone-white mask with two dark eye holes, black gloves, bone necklace, rope belt, sandals, a curved ritual dagger in one raised hand",
    "zombie": "A shambling human zombie, rotting grey-green flesh, exposed ribs, sunken milky eyes, torn peasant shirt and trousers, bare feet, both arms reaching forward and apart",
    "wolf": "One single large grey wolf standing in side profile with its head turned to the camera, snarling, one head, four legs, thick shaggy fur, yellow eyes, bushy tail",
    "troll": "A tall lanky troll, mottled swamp-green warty skin, long arms with huge claws, hunched back, broad ugly face with a fat drooping warty nose, wide mouth with an underbite and two tusks, wild mossy hair, tattered hide loincloth, big splayed feet",
}


def ask(path: str, body: dict = None) -> bytes:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(HOST + path, data, {"Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=30).read()


def graph(words: str, seed: int) -> dict:
    def n(kind: str, **inputs) -> dict:
        return {"class_type": kind, "inputs": inputs}
    return {
        "unet": n("UNETLoader", unet_name="flux-2-klein-4b.safetensors", weight_dtype="default"),
        "clip": n("CLIPLoader", clip_name="qwen_3_4b.safetensors", type="flux2", device="default"),
        "vae": n("VAELoader", vae_name="flux2-vae.safetensors"),
        "yes": n("CLIPTextEncode", clip=["clip", 0], text=words),
        "no": n("ConditioningZeroOut", conditioning=["yes", 0]),
        "blank": n("EmptyFlux2LatentImage", width=1024, height=1024, batch_size=1),
        "noise": n("RandomNoise", noise_seed=seed),
        "steps": n("Flux2Scheduler", steps=4, width=1024, height=1024),
        "how": n("KSamplerSelect", sampler_name="euler"),
        "guide": n("CFGGuider", model=["unet", 0], positive=["yes", 0], negative=["no", 0], cfg=1.0),
        "paint": n("SamplerCustomAdvanced", noise=["noise", 0], guider=["guide", 0], sampler=["how", 0],
                   sigmas=["steps", 0], latent_image=["blank", 0]),
        "decode": n("VAEDecode", samples=["paint", 0], vae=["vae", 0]),
        "show": n("PreviewImage", images=["decode", 0]),
    }


def main(args: list) -> int:
    wanted = [(a.split(":")[0], int(a.partition(":")[2] or 1)) for a in args]
    if not wanted or any(s not in BODY for s, _ in wanted):
        sys.exit(__doc__ + "\nDescribed so far: " + ", ".join(BODY))
    os.makedirs(OUT, exist_ok=True)
    jobs = [(s, json.loads(ask("/prompt", {"prompt": graph(STYLE % (BODY[s], *KIND.get(s.split("-")[0], (BEAST if s in BEASTS else STANCE, "menacing"))), seed)}))["prompt_id"]) for s, seed in wanted]
    for slug, job in jobs:
        t = time.time()
        while True:
            done = json.loads(ask("/history/" + job)).get(job)
            if done and done["status"]["status_str"] == "error":
                sys.exit("%s: %s" % (slug, done["status"]["messages"][-1]))
            if done and done.get("outputs"):
                break
            if time.time() - t > 600:
                sys.exit(slug + ": no picture after ten minutes")
            time.sleep(1)
        pic = done["outputs"]["show"]["images"][0]
        with open(os.path.join(OUT, slug + ".png"), "wb") as f:
            f.write(ask("/view?" + urllib.parse.urlencode(pic)))
        print("painted %s in %.0fs" % (slug, time.time() - t), flush=True)
    ask("/free", {"unload_models": True, "free_memory": True})     # the sculptor needs the card next
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
