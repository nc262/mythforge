#!/usr/bin/env python3
"""Paint creatures, heroes and their weapons the way scripts/sculpt.py needs them: whole body, nothing behind it.

    python scripts/paint_foe.py kobold wolf ...      then look at them, then sculpt.py

Uses the game's own painter: pwsh scripts/start-image-sdcpp.ps1 first. About 6 s each, and it
gives the card back 20 s later. Pictures land in assets-cc0/trellis/in/<slug>.png.
A second number after a slug (kobold:7) is the seed, for when the first is no good.
"""
import base64
import json
import os
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets-cc0", "trellis", "in")
PAINTER = os.environ.get("PAINTER", "http://127.0.0.1:8189") + "/sdapi/v1/txt2img"
# Thick, separate limbs: the sculptor guesses what it cannot see, and loses what is thin.
STANCE = "Full body from head to toe, standing, seen from the front, limbs and weapon held clear of the body"
BEAST = ("Wildlife photograph of the whole animal, all its feet flat on the floor, seen from the front quarter, "
         ""
         "natural animal anatomy, no clothes, no weapon")
STYLE = ("%s. %s, %s. Highly detailed realistic dark fantasy design, rich natural "
         "colours, soft even studio light. A single figure alone, centred, on a plain flat light grey "
         "background, no ground, no scenery, no smoke, no text.")
DESIGN = {"cyber": "cyberpunk character", "everyday": "present-day film character"}      # by how the slug ends
BEASTS = ["giant-rat", "giant-spider", "wolf", "zombie-dog", "chrome-rat-cyber", "cyber-hound-cyber"]
# Heroes are painted in key colours, like a green screen: the board swaps blue for the
# player's skin and green for their hair (scenes/combat/hero_skin.gdshader). Their fists
# are empty, because the board puts whatever is equipped into them.
HERO = ("adventurer with bright cobalt-blue skin, blue face, blue neck, blue bare hands, and bright pure green hair. "
        "Handsome heroic face, confident")
LEATHER = ("Fitted layered brown leather armour with stitched panels, shoulder guards, bracers, belt with pouches, "
           "dark grey linen trousers, tall leather boots, short plain brown wool cloak on the back, nothing blue or green in the clothes")
CLOTH = ("Layered adventurer's cloth: a long cream wool tunic to the knee with dark red embroidered trim, a dark brown sash and "
         "rope belt with pouches, a short dark red mantle over the shoulders, brown trousers, soft leather boots, nothing blue or "
         "green in the clothes")
MAIL = ("A knee-length shirt of dark steel chainmail with short sleeves, a dark red cloth tabard over it, wide leather belt, "
        "steel shoulder plates, brown trousers, leather boots with steel shin guards, nothing blue or green in the clothes")
PLATE = ("Complete knight's plate armour of polished silver-grey steel covering the whole body from the neck down: breastplate, "
         "large layered shoulder plates, steel upper arms, steel forearms, steel skirt plates, both thighs fully covered in steel, "
         "steel knees and steel boots, thin brass trim, dark red cape on the back, only the head and the hands bare, nothing "
         "blue or green in the armour")
FISTS = ("Full body from head to toe, standing, seen from the front, feet apart, arms held a little away from the body, "
         "both hands closed into empty fists, no weapon, no gloves")
DRONE = ("The whole flying machine in the air, seen from the front and a little above, solid thick chunky parts, "
         "its fans closed round discs, no thin wires, no legs", "menacing")
MACHINE = ("The whole machine standing on a flat floor, all its legs in view, seen from the front quarter and a little "
           "above, solid thick chunky parts, nobody in it, no thin wires", "menacing")
THING = "The whole object upright, seen flat from the front, nobody holding it"
KIND = {"scav-drone-cyber": DRONE, "combat-drone-cyber": DRONE, "taser-drone-cyber": DRONE,
        "security-mech-cyber": MACHINE, "stalker-rig-cyber": MACHINE, "spider-tank-cyber": MACHINE,
        "hero": (FISTS, "heroic"), "prop": (THING, "well made and well used"),
        "serpent": ("The whole creature, its thick body coiled once on a flat floor, the thin pointed end of its tail lying on the floor in front of the coil, its smooth raised neck and head facing the viewer, seen from the front and a little to one side", "menacing"),
        "stone-golem": (FISTS, "menacing"),
        "horror": ("The whole creature resting on a flat floor on its own thick arms, all of them in view and spread apart, seen from the front and a little above", "menacing"),
        "razor-gull": ("The whole bird in the air, both wings spread wide and held level, seen from the front and a little above, legs tucked in", "menacing"),
        "specter": ("The whole figure floating upright, seen from the front, one solid piece from hood to hem, arms held a little out from the body", "menacing"),
        "slime": ("The whole creature resting on a flat floor, seen from the front", "menacing"),
        "young-dragon": ("Whole body in side three-quarter view, walking on all four legs like a lion, belly low, both wings clear of the body", "ferocious")}
BODY = {
    "hero-leather-male": "A strong lean young man, an " + HERO + ". Short tousled green hair, clean-shaven. " + LEATHER,
    "hero-leather-female": "An athletic young woman, an " + HERO + ". Shoulder-length hair tied back, green. " + LEATHER,
    "hero-cloth-male": "A strong lean young man, an " + HERO + ". Short tousled green hair, clean-shaven. " + CLOTH,
    "hero-cloth-female": "An athletic young woman, an " + HERO + ". Shoulder-length hair tied back, green. " + CLOTH,
    "hero-mail-male": "A strong lean young man, an " + HERO + ". Short tousled green hair, clean-shaven. " + MAIL,
    "hero-mail-female": "An athletic young woman, an " + HERO + ". Shoulder-length hair tied back, green. " + MAIL,
    "hero-plate-male": "A strong lean young man, an " + HERO + ". Short tousled green hair, clean-shaven. " + PLATE,
    "hero-plate-female": "An athletic young woman, an " + HERO + ". Shoulder-length hair tied back, green. " + PLATE,
    "prop-sword": "A knightly longsword, very long slender tapering steel blade, wide straight brass cross-guard, long dark leather two-hand grip, small round brass pommel, point downwards",
    "prop-staff": "A tall gnarled wooden quarterstaff, dark oak, leather-wrapped grip in the middle, iron cap at both ends",
    "prop-dagger": "A steel dagger, thick double-edged blade, brass guard, dark leather grip",
    "prop-axe": "A one-handed battle axe, broad curved steel blade on one side of the head, dark wooden haft wrapped in leather, blade at the top",
    "prop-mace": "A slender medieval flanged mace, long thin steel shaft, small round head the size of a fist with short pointed flanges at the top, leather-wrapped grip at the bottom",
    "prop-spear": "A long spear, leaf-shaped steel head at the top, thick straight ash shaft, leather grip in the middle",
    "prop-greatsword": "A huge two-handed greatsword, very long broad steel blade, wide steel cross-guard, long leather grip, heavy pommel, point downwards",
    "prop-bow": "One single curved wooden hunting bow with no string, in the shape of a tall letter C, one thick smooth polished limb from top tip to bottom tip, dark leather grip wrapped around its middle",
    "prop-crossbow": "A heavy wooden crossbow seen from above, pointing up, steel bow across the top, thick string, wooden stock",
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
    "twig-blight": "A small twisted humanoid made of thick dead branches and roots, two arms ending in sharp twig claws, two root legs, a knotted wooden head with two glowing ember-orange eyes, a few brown leaves",
    "slime": "One big solid mound of glossy translucent acid-green slime, a tall smooth unbroken blob with no holes and no face, thick drips and round bulges, a spreading puddle at its foot, one human skull, a few bones and a rusty sword half sunk into its surface",
    "zombie-dog": "One single undead rotting hound standing in side profile with its head turned to the camera, one head, exactly four legs, starved body, grey-green dead skin with only a few patches of dark fur left, bare white rib bones showing through a torn flank, bare skull bone on the muzzle, bared teeth, glowing pale eyes, thin bony tail",
    "ghoul": "A gaunt hunched ghoul, stretched pallid grey skin over bones, bald head, pointed ears, wide mouth full of needle teeth, very long arms with long black claws, ragged burial cloth around the hips, bare feet",
    "hobgoblin": "A tall disciplined hobgoblin soldier, dull brick-brown skin, flat nose, pointed ears, black top-knot, black and dark red lamellar armour, shoulder guards, armoured skirt, boots, a plain belt with nothing hanging from it, a straight longsword held out to the side in one fist, point down, the other hand an empty fist",
    "bugbear": "A hulking bugbear, a huge goblin-like brute with short smooth dark brown fur lying flat over heavy muscles, a paler leathery bear-like face, blunt nose, long pointed ears, fanged mouth, long heavy arms, a dark studded leather harness and hide loincloth, a big spiked wooden club held out to the side in one hand",
    "gnoll": "A lean savage gnoll, a humanoid with the head of a spotted hyena, open jaws, dark mane down the neck, spotted tan fur, scraps of leather and bone armour, clawed feet, holding a thick short spear upright in one hand",
    # The bodies a forged world's own creatures borrow (SHAPES in scenes/combat/board_3d.gd): plain enough to pass for many.
    "serpent": "One giant sea serpent, a very thick smooth eel body in dark slate green with a pale belly, a low fin ridge along the back, one blunt head with small cold eyes and a wide half-open jaw of short teeth",
    "horror": "A studio photograph of one small clay model of a deep-sea monster and nothing else, a bulbous leathery grey-purple body with one great round toothed mouth and a few small yellow eyes above it, carried on eight thick tapering tentacles",
    "razor-gull": "One huge fierce seabird of prey, thick white and slate-grey feathers, one large hooked yellow beak, hard orange eyes, broad thick wings with steel-grey edges, short tail",
    "specter": "A ghost, a tall hooded figure of heavy pale blue-grey cloth like wet stone, a gaunt pale face with glowing white eyes deep in the hood, long sleeves with thin grey hands, the robe narrowing below into one thick trailing tail, no legs, no weapon",
    "stone-golem": "A massive golem of rough grey granite blocks fitted into a broad man-shaped body, thick arms and legs, heavy stone fists, a small square head with two glowing amber eyes, patches of moss, a carved round rune on the chest",
    "wight": "An armoured undead warrior king, withered blue-grey face with glowing ice-blue eyes, long thin white hair, dented iron crown, blackened ornate plate and rusted chainmail, tattered dark cloak, a notched longsword held low in one hand",
    "minotaur": "A massive minotaur, head of a black bull with two wide curved horns and a brass nose ring, huge muscular torso with dark brown fur, leather and iron belt, short hide kilt, hooves, a great double-bladed axe held in one hand",
    "street-thug": "A burly broken-nosed human street thug, shaved head, heavy stubble, thick neck, sleeveless dark brown leather jerkin over a dirty cream shirt with rolled sleeves, wide belt, rough grey trousers, heavy boots, a short thick wooden club held out to the side in one fist, the other hand a fist",
    "soldier": "A stern human town guard, a plain open-faced steel helmet, short brown beard, a knee-length dark blue padded coat over chainmail, steel breastplate, leather gloves, brown trousers, tall boots, a thick short spear held upright in one hand, the other hand a fist",
    "pickpocket": "A thin sly young human pickpocket, flat wool cap, sharp face, patched olive-green waistcoat over a loose grey shirt, short brown scarf, dark knee breeches, soft shoes, one plain short single-bladed knife held point down in one fist, the other hand open",
    "con-artist": "A smiling charming human swindler, neat pointed moustache, dark slicked-back hair, a worn plum-purple velvet doublet with tarnished gold trim, white ruffled collar, black trousers, buckled shoes, a slim dagger held low in one hand, the other hand open and raised in welcome",
    "deathless-scholar": "An undead wizard, a skull face with thin dried skin and glowing cold green eyes, tall ornate black and tarnished gold robes reaching the floor, high stiff collar, heavy gold neck plate, bony hands, a thick black iron staff with a solid skull on top held upright in one hand",
    "street-thug-cyber": "A burly human street thug of a neon future city, buzz cut, a glowing red artificial eye, thick black armoured vest over bare tattooed arms, one arm of dark grey steel, grey cargo trousers, heavy boots, a short thick steel baton held out to the side in one fist",
    "gang-enforcer-cyber": "A huge human gang enforcer of a neon future city, both arms replaced by massive chrome steel arms with big fists, bald head with chrome plates, heavy dark red armoured long coat closed at the front, black trousers, armoured boots, both hands empty fists",
    "razor-ganger-cyber": "A lean vicious human woman of a neon future street gang, short bright magenta mohawk, cropped black leather jacket with spiked shoulders, black armoured trousers, knee guards, heavy boots, thick steel claw blades in place of her fingers, both hands held out to the sides",
    "corp-assassin-cyber": "A calm human corporate assassin of a neon future city, smooth black visor covering the eyes, short neat black hair, fitted charcoal-black armoured suit with thin glowing cyan lines, black gloves and boots, a short compact black pistol held low in one hand",
    "script-kiddie-cyber": "A lanky unarmed young adult hacker of a neon future city, scruffy chin stubble, oversized bright yellow hooded jacket with the hood up, big glowing goggles, baggy black trousers, chunky white trainers, one hand an empty open palm, the other hand holding a thick chunky computer tablet, no gun, no weapon",
    "scav-drone-cyber": "A small junk-built scavenger quadcopter drone, a rusty patched-together box body with one big round orange camera eye, four thick round fan pods at the corners, yellow and rust-red mismatched panels, a stubby two-pronged taser under the nose",
    "combat-drone-cyber": "A sleek military attack drone, a wide light steel-grey armoured body like a flat beetle, one glowing red sensor slit across the front, two big round fan pods left and right, one short thick gun barrel under the nose, bold orange hazard stripes",
    "taser-drone-cyber": "A battered police riot-control drone, a rounded white and blue armoured body the shape of a fat disc, red and blue lamps on top, one glowing blue eye in front, a black loudspeaker, two short thick stun prongs glowing electric blue, scratched paint",
    "security-mech-cyber": "A hulking two-legged corporate security robot with no pilot, two tons, boxy white and dark grey armour with yellow warning stripes, a small wide head with one glowing amber visor, one thick short autocannon for each forearm, two heavy legs with broad flat feet",
    "stalker-rig-cyber": "A spider-legged hunting camera robot, exactly six thick jointed dark steel legs spread out evenly in a circle, a small round body on top, one huge round glass camera lens glowing violet",
    "spider-tank-cyber": "A massive old military walking tank, exactly four thick armoured legs like a spider spread to the four corners, a low wide angular olive-grey hull, one turret on top with one long thick cannon pointing forward, chipped paint, moss and rust, a dim red sensor",
    "chrome-rat-cyber": "One single large city rat rebuilt with metal, side three-quarter view, exactly four legs, dark mangy fur with bare chrome steel plates over the shoulder and back, a chrome jaw with big metal front teeth, one glowing green eye, a thick segmented steel tail",
    "cyber-hound-cyber": "Side profile of a lone robotic doberman walking to the left, a lean black steel body with some short black fur on the neck and belly, four sturdy mechanical dog legs, a long snout with a heavy titanium jaw and steel teeth, one glowing orange eye, pointed ears, short tail",
    "chrome-zombie-cyber": "A shambling dying man whose metal implants took over, grey sickly skin, half of the face and one whole arm raw chrome steel, a blank stare with one dead white eye and one glowing cyan eye, torn dirty hospital-green shirt and dark trousers, bare feet, both arms reaching forward and apart",
    "net-phantom-cyber": "An unarmed hooded ghost made of solid glowing blue light, wearing one long heavy hooded robe in one piece down to the floor, its surface patterned with square digital pixels and circuit lines, no face, only two bright white eyes, two big open empty hands with thick fingers held out low to the sides, nothing loose or floating around it",
    "black-ice-cyber": "A tall menacing faceless warrior made of sharp facets of frosted steel-blue ice with white frosted edges, wide glowing pale cyan cracks across the whole body, broad jagged shoulders, one arm ending in a long thick crystal blade held out to the side, the other hand a big clawed fist",
    "vat-brute-cyber": "A gigantic lab-grown soldier, enormously muscular hairless pale greyish-pink body, tiny bald head sunk between the shoulders, a black steel muzzle over the mouth, thick black collar, black armoured shorts, a barcode tattoo on the chest, huge bare fists, thick bare feet",
    "ai-warden-cyber": "The robot body of a building's rogue computer, a tall broad dark steel torso like a server cabinet with rows of small red lights, a smooth blank glossy black screen for a head with one big glowing red circle on it, two long heavy mechanical arms with three-fingered steel claws, two thick steel legs",
    "street-thug-everyday": "A burly present-day human street thug, shaved head, heavy stubble, black bomber jacket zipped up, grey hooded sweatshirt, dark blue jeans, work boots, a wooden baseball bat held out to the side in one fist, the other hand a fist",
    "road-rager-everyday": "A furious flushed present-day middle-aged man scowling with his mouth shut, brown moustache, thick build, baseball cap, orange and grey checked flannel shirt with rolled sleeves over a white cotton T-shirt, blue jeans, brown work boots, a short heavy steel spanner raised in front of his shoulder in one fist, the other hand a fist",
    "stalker-everyday": "A creepy pale present-day man, a dark grey rain jacket closed to the chin with the hood up, shadowed staring eyes, black trousers, black shoes, black gloves, shoulders hunched, a kitchen knife held low in one hand",
    "loan-shark-everyday": "A heavy present-day loan shark, slicked-back grey hair, thick gold chain, dark navy pinstripe suit with an open-collared burgundy shirt, gold rings, polished black shoes, brass knuckles on one clenched fist, both arms held clear of the body",
    "con-artist-everyday": "A smiling handsome present-day swindler, perfect teeth, tidy brown hair, light tan suit, sky-blue shirt, no tie, brown leather shoes, one hand open in welcome, the other hand holding a thick brown leather briefcase",
    "young-dragon": "A ferocious young red dragon on all fours, long horizontal reptile body, four thick muscular legs with big claws, one horned head on a long lowered neck, snarling jaws with long fangs, spiked spine, dark crimson scales with black edges, two large leathery bat wings raised from the shoulders, one long spiked tail",
}


def main(args: list) -> int:
    wanted = [(a.split(":")[0], int(a.partition(":")[2] or 1)) for a in args]
    if not wanted or any(s not in BODY for s, _ in wanted):
        sys.exit(__doc__ + "\nDescribed so far: " + ", ".join(BODY))
    os.makedirs(OUT, exist_ok=True)
    for slug, seed in wanted:
        t, last = time.time(), slug.split("-")[-1]
        how = KIND.get(slug) or KIND.get(slug.split("-")[0], (BEAST if slug in BEASTS else STANCE, "menacing"))
        words = STYLE.replace("dark fantasy", DESIGN.get(last, "dark fantasy")) % (BODY[slug], *how)
        req = urllib.request.Request(PAINTER, json.dumps({"prompt": words, "seed": seed, "width": 1024, "height": 1024}).encode(),
                                     {"Content-Type": "application/json"})
        with open(os.path.join(OUT, slug + ".png"), "wb") as f:
            f.write(base64.b64decode(json.load(urllib.request.urlopen(req, timeout=300))["images"][0]))
        print("painted %s in %.0fs" % (slug, time.time() - t), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
