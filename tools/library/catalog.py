"""The 3D library: which free models Cutaway bundles, what they're called and how big they are by default.

Every model is CC0 (public domain): Quaternius's packs, through the mirrors named in SOURCES.
build_library.py copies or converts them into ios/Cutaway/Resources/Library and docs/models, and writes
library.json from this list. Sizes are width x depth x height in metres, front facing +Z (glTF's own front).

fit:  stretch  - furniture: scaled to the exact width, depth and height asked for
      uniform  - lamps, plants, animals: scaled evenly, by height (or by length for fish)
anims: what the app calls each animation (stand, walk, run, act, jump, wave, eat) and its name in the original file
act / voice / feet: the button's label and the sounds (tools/sounds) it and its footsteps make
trick: what a thing without that animation does when tapped (hop, spin, flip, grow)
real: the real animal's height (length for sea life) in metres; without: nodes left out; trims: seconds of a clip to keep;
brighten: how much lighter to make its colours
"""

import os

PACKS = [
    {"id": "interior", "name": "Ultimate House Interior Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/ultimatehomeinterior.html"},
    {"id": "furniture2019", "name": "Furniture Pack (March 2019)", "by": "Quaternius", "url": "https://quaternius.com"},
    {"id": "holiday", "name": "Holiday Pack (November 2016)", "by": "Quaternius", "url": "https://quaternius.com"},
    {"id": "dinosaurs", "name": "Animated Dinosaur Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/animateddinosaurs.html"},
    {"id": "animals", "name": "Ultimate Animated Animal Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/ultimateanimatedanimals.html"},
    {"id": "fish", "name": "Animated Cute Fish Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/cutefish.html"},
    {"id": "mechs", "name": "Animated Mech Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/animatedmech.html"},
    {"id": "space", "name": "Ultimate Space Kit", "by": "Quaternius", "url": "https://quaternius.com/packs/ultimatespacekit.html"},
    {"id": "enemies", "name": "Easy Enemy Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/easyenemy.html"},
    {"id": "platformer", "name": "Platformer Game Kit", "by": "Quaternius", "url": "https://quaternius.com/packs/ultimateplatformer.html"},
    {"id": "sealife", "name": "Animated Fish Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/animatedfish.html"},
]

# Set CUTAWAY_SOURCES to a folder with both of these cloned into it, or keep them beside this repository.
_HERE = os.path.expanduser(os.environ.get("CUTAWAY_SOURCES", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
SHOWCASE = next((p for p in (_HERE + "/quaternius-showcase", _HERE + "/trebeljahr/quaternius-showcase") if os.path.isdir(p)), _HERE + "/quaternius-showcase") + "/public/glb"   # github.com/trebeljahr/quaternius-showcase
MIRROR = next((p for p in (_HERE + "/freeassetsbykenneynlandquaternius", _HERE + "/beep2bleep/freeassetsbykenneynlandquaternius") if os.path.isdir(p)), _HERE + "/freeassetsbykenneynlandquaternius") + "/FreeModels by Quaternius[Patreon]"   # github.com/beep2bleep/FreeAssetsByKenneyNLandQuaternius
SOURCES = {
    "interior": SHOWCASE + "/house_interior_pack",
    "furniture2019": MIRROR + "/Home and Buildings/Furniture Pack - March 2019/Blends",
    "holiday": MIRROR + "/Miscellaneous/Holiday pack - Nov 2016/Blends",
    "dinosaurs": SHOWCASE + "/dinosaurs_pack",
    "animals": SHOWCASE + "/animals_pack",
    "fish": SHOWCASE + "/cute_fish_pack",
    "mechs": SHOWCASE + "/mech_pack",
    "space": SHOWCASE + "/ultimate_space_pack",
    "enemies": SHOWCASE + "/easy_enemies_pack",
    "platformer": SHOWCASE + "/platformer_game_pack",
    "sealife": SHOWCASE + "/fish_pack",
}

CATEGORIES = [
    ("beds", "Beds"), ("sofas", "Sofas and chairs"), ("tables", "Tables and desks"), ("storage", "Storage"),
    ("kitchen", "Kitchen and laundry"), ("bathroom", "Bathroom"), ("lights", "Lights"), ("decor", "Plants and rugs"),
    ("holiday", "Christmas"), ("dinosaurs", "Dinosaurs"), ("animals", "Animals"), ("sea", "Sea life"), ("robots", "Robots"),
    ("space", "Space"), ("bugs", "Creepy-crawlies"), ("characters", "Characters"),
]


def f(id, name, cat, pack, file, size, kind, fit="stretch", **extra):
    return dict(id=id, name=name, category=cat, pack=pack, source=file, size=size, kind=kind, fit=fit, **extra)


def dino(id, name, file, h, prefix, real, act, voice, feet, fact, **extra):
    """Room-sized (h, about what a room takes), with the real animal's height for the Real size button."""
    return f(id, name, "dinosaurs", "dinosaurs", file, [0, 0, h], "box", "uniform",
             anims={"stand": f"{prefix}_Idle", "walk": f"{prefix}_Walk", "run": f"{prefix}_Run", "act": f"{prefix}_Attack", "jump": f"{prefix}_Jump"},
             act=act, voice=voice, feet=feet, real=real, fact=fact, brighten=1.6, **extra)


def animal(id, name, file, h, act_name, clip, voice, feet="step-hoof", fact=None, **extra):
    return f(id, name, "animals", "animals", file, [0, 0, h], "box", "uniform",
             anims={"stand": "Idle", "walk": "Walk", "run": "Gallop", "act": clip, "jump": "Gallop_Jump", "eat": "Eating"},
             act=act_name, voice=voice, feet=feet, **({"fact": fact} if fact else {}), **extra)


def fish(id, name, file, length, fact=None, **extra):
    return f(id, name, "sea", "fish", file, [0, length, 0], "box", "uniform", floats=extra.pop("floats", 1.1),
             anims={"stand": "Swimming_Normal", "walk": "Swimming_Normal", "run": "Swimming_Fast", "act": "Attack"},
             act="Snap", voice="bubbles", speeds=[0.5, 1.6], **({"fact": fact} if fact else {}), **extra)


def swimmer(id, name, file, length, real, voice, fact, floats=1.4):
    """Sea animals with one swimming animation: tapped, they turn a somersault."""
    return f(id, name, "sea", "sealife", file, [0, length, 0], "box", "uniform", floats=floats, real=real,
             anims={"stand": "Swim", "walk": "Swim"}, act="Flip", trick="flip", voice=voice, speeds=[0.7, 1.8], fact=fact)


def mech(id, name, file, h):
    return f(id, name, "robots", "mechs", file, [0, 0, h], "box", "uniform",
             anims={"stand": "Idle", "walk": "Walk", "run": "Run", "act": "Dance", "jump": "Jump", "wave": "Hello"},
             act="Dance", voice="robot", feet="step-metal", dances=True)


def pilot(id, name, who, h=1.7):
    return f(id, name, "robots", "space", f"Mech_{who}-transformed.glb", [0, 0, h], "box", "uniform",
             anims={"stand": "Idle", "walk": "Walk", "run": "Run", "act": "Dance", "jump": "Jump", "wave": "Hello"},
             act="Dance", voice="robot", feet="step-metal", dances=True)


def astronaut(id, name, who, h=1.3):
    return f(id, name, "space", "space", f"Astronaut_{who}-transformed.glb", [0, 0, h], "box", "uniform",
             anims={"stand": "Idle", "walk": "Walk", "run": "Run", "act": "Wave", "jump": "Jump"},
             act="Wave", voice="radio", feet="step-boot", without=["Pistol"])


def bug(id, name, file, h, prefix, act, voice, real, clips, fact, **extra):
    return f(id, name, "bugs", "enemies", file, [0, 0, h], "box", "uniform",
             anims={k: f"{prefix}_{v}" for k, v in clips.items()}, act=act, voice=voice, real=real, fact=fact, **extra)


ITEMS = [
    # beds: one model per kind; "Will it fit?" stretches them to every standard size
    f("bed-double", "Double bed", "beds", "interior", "Bed_King.glb", [1.45, 2.05, 1.0], "bed"),
    f("bed-single", "Single bed", "beds", "interior", "Bed_Single.glb", [0.95, 2.05, 0.9], "bed"),
    f("bed-bunk", "Bunk bed", "beds", "interior", "Bed_Bunk.glb", [0.98, 2.0, 1.6], "bed"),
    # sofas and chairs
    f("sofa-three", "Three-seat sofa", "sofas", "interior", "Couch_Large1.glb", [2.1, 0.92, 0.85], "sofa"),
    f("sofa-three-grey", "Grey three-seat sofa", "sofas", "interior", "Couch_Large2.glb", [2.1, 0.92, 0.85], "sofa"),
    f("sofa-three-green", "Green three-seat sofa", "sofas", "interior", "Couch_Large3.glb", [2.1, 0.92, 0.85], "sofa"),
    f("sofa-two", "Two-seat sofa", "sofas", "interior", "Couch_Medium1.glb", [1.6, 0.9, 0.85], "sofa"),
    f("sofa-two-tan", "Tan two-seat sofa", "sofas", "interior", "Couch_Medium2.glb", [1.6, 0.9, 0.85], "sofa"),
    f("sofa-corner", "Corner sofa", "sofas", "interior", "Couch_L.glb", [2.6, 1.7, 0.85], "sofa"),
    f("armchair", "Armchair", "sofas", "interior", "Couch_Small1.glb", [0.85, 0.85, 0.85], "chair"),
    f("armchair-wide", "Wide armchair", "sofas", "interior", "Couch_Small2.glb", [1.0, 0.95, 0.8], "chair"),
    f("chair-dining", "Dining chair", "sofas", "interior", "Chair_2.glb", [0.45, 0.5, 0.95], "chair"),
    f("chair-wood", "Wooden chair", "sofas", "interior", "Chair_1.glb", [0.45, 0.5, 0.95], "chair"),
    f("chair-office", "Office chair", "sofas", "furniture2019", "OfficeChair.blend", [0.62, 0.62, 1.05], "chair"),
    f("stool", "Stool", "sofas", "interior", "Stool.glb", [0.4, 0.4, 0.75], "chair"),
    # tables and desks
    f("table-dining", "Dining table", "tables", "furniture2019", "Table.blend", [1.6, 0.9, 0.75], "table"),
    f("table-oval", "Oval table", "tables", "interior", "Table_RoundLarge.glb", [1.8, 0.95, 0.75], "table"),
    f("table-round", "Round table", "tables", "interior", "Table_RoundSmall.glb", [1.0, 1.0, 0.75], "table"),
    f("table-side", "Side table", "tables", "interior", "Table_RoundSmall2.glb", [0.5, 0.5, 0.55], "table"),
    f("desk", "Desk", "tables", "furniture2019", "Desk.blend", [1.2, 0.6, 0.75], "table"),
    f("bedside", "Bedside table", "tables", "interior", "NightStand_1.glb", [0.45, 0.4, 0.55], "storage"),
    f("bedside-drawer", "Bedside drawers", "tables", "interior", "NightStand_3.glb", [0.45, 0.4, 0.6], "storage"),
    # storage
    f("wardrobe", "Wardrobe", "storage", "furniture2019", "Closet.blend", [1.0, 0.6, 2.0], "storage"),
    f("cupboard-low", "Low cupboard", "storage", "furniture2019", "ShortCloset.blend", [0.9, 0.45, 1.1], "storage"),
    f("drawers", "Chest of drawers", "storage", "interior", "Drawer_4.glb", [0.9, 0.48, 0.9], "storage"),
    f("sideboard", "Sideboard", "storage", "interior", "Drawer_1.glb", [1.6, 0.45, 0.8], "storage"),
    f("tv-unit", "TV unit", "storage", "interior", "Drawer_3.glb", [1.6, 0.4, 0.5], "storage"),
    f("bookcase", "Bookcase", "storage", "interior", "Bookshelf.glb", [0.8, 0.3, 1.9], "storage"),
    f("shelves", "Open shelves", "storage", "interior", "Shelf_Large.glb", [1.2, 0.35, 0.9], "storage"),
    # kitchen and laundry
    f("fridge", "Fridge freezer", "kitchen", "interior", "Kitchen_Fridge.glb", [0.6, 0.65, 1.8], "fridge"),
    f("cooker", "Cooker", "kitchen", "interior", "Kitchen_Oven.glb", [0.6, 0.6, 0.9], "stove"),
    f("range", "Range cooker", "kitchen", "interior", "Kitchen_Oven_Large.glb", [0.9, 0.6, 0.9], "stove"),
    f("sink-unit", "Sink unit", "kitchen", "interior", "Kitchen_Sink.glb", [0.6, 0.6, 0.9], "sink"),
    f("kitchen-unit", "Kitchen drawers", "kitchen", "interior", "Kitchen_3Drawers.glb", [0.6, 0.6, 0.9], "storage"),
    f("washer", "Washing machine", "kitchen", "interior", "Bathroom_WashingMachine.glb", [0.6, 0.6, 0.85], "washer"),
    # bathroom
    f("bath", "Bath", "bathroom", "interior", "Bathroom_Bathtub.glb", [1.7, 0.75, 0.55], "bathtub", yaw=90),
    f("toilet", "Toilet", "bathroom", "interior", "Bathroom_Toilet.glb", [0.38, 0.65, 0.8], "toilet"),
    f("basin", "Basin", "bathroom", "interior", "Bathroom_Sink.glb", [0.55, 0.45, 0.85], "sink"),
    # lights
    f("lamp-floor", "Floor lamp", "lights", "interior", "Light_Floor1.glb", [0, 0, 1.6], "box", "uniform"),
    f("lamp-arc", "Tall lamp", "lights", "interior", "Light_Floor3.glb", [0, 0, 1.7], "box", "uniform"),
    f("lamp-desk", "Desk lamp", "lights", "interior", "Light_Desk.glb", [0, 0, 0.45], "box", "uniform"),
    f("chandelier", "Chandelier", "lights", "interior", "Light_Chandelier.glb", [0, 0, 0.7], "box", "uniform", hangs=True),
    # plants and rugs
    f("plant-monstera", "Monstera", "decor", "interior", "Houseplant_7.glb", [0, 0, 1.1], "box", "uniform"),
    f("plant-leafy", "Leafy plant", "decor", "interior", "Houseplant_1.glb", [0, 0, 0.9], "box", "uniform"),
    f("plant-palm", "Palm", "decor", "interior", "Houseplant_5.glb", [0, 0, 1.0], "box", "uniform"),
    f("plant-cactus", "Cactus", "decor", "interior", "Houseplant_2.glb", [0, 0, 0.6], "box", "uniform"),
    f("plant-small", "Small plant", "decor", "interior", "Houseplant_4.glb", [0, 0, 0.35], "box", "uniform"),
    f("rug", "Rug", "decor", "interior", "Carpet_1.glb", [1.6, 2.3, 0.02], "rug"),
    f("rug-square", "Square rug", "decor", "interior", "Carpet_2.glb", [2.0, 2.0, 0.02], "rug"),
    f("rug-round", "Round rug", "decor", "interior", "Carpet_Round.glb", [1.6, 1.6, 0.02], "rug"),
    f("fireplace", "Fireplace", "decor", "interior", "Fireplace.glb", [1.2, 0.4, 1.1], "fireplace"),
    # Christmas
    f("christmas-tree", "Christmas tree", "holiday", "holiday", "Christmas Tree.blend", [0, 0, 1.8], "box", "uniform"),
    f("snowman", "Snowman", "holiday", "holiday", "Snowman.blend", [0, 0, 1.2], "box", "uniform"),
    # dinosaurs: room-sized by default (a real T. rex is 4 m at the hip); "Real size" in the app scales them up
    dino("trex", "T. rex", "Trex.glb", 1.3, "TRex", 5.2, "Roar", "roar", "step-huge",
         "About {12 m} long and {4 m} tall at the hip. It lived at the very end of the age of dinosaurs, 68 to 66 million years ago."),
    dino("raptor", "Velociraptor", "Velociraptor.glb", 1.0, "Velociraptor", 0.7, "Screech", "screech", "step-paw",
         "The real one was about the size of a turkey and had feathers. The films made it bigger.", trims={"walk": 1.1667}),
    dino("triceratops", "Triceratops", "Triceratops.glb", 1.3, "Triceratops", 3.0, "Bellow", "bellow", "step-huge",
         "{8 to 9 m} long, with a skull longer than most people are tall."),
    dino("stegosaurus", "Stegosaurus", "Stegosaurus.glb", 1.4, "Stegosaurus", 4.0, "Bellow", "bellow", "step-huge",
         "Up to {9 m} long. It lived about 80 million years before T. rex, so the two never met."),
    dino("brachio", "Apatosaurus", "Apatosaurus.glb", 2.2, "Apatosaurus", 5.1, "Call", "longcall", "step-huge",
         "Around {21 m} from nose to tail: about two buses parked end to end."),
    dino("parasaur", "Parasaurolophus", "Parasaurolophus.glb", 1.6, "Parasaurolophus", 4.8, "Call", "longcall", "step-huge",
         "Its long hollow crest probably worked like a trombone, giving it a deep call."),
    # animals at about their real size
    animal("horse", "Horse", "Horse.glb", 2.0, "Kick", "Attack_Kick", "neigh", tags=["pony"], fact='Horses can sleep standing up, by locking their legs.'),
    animal("cow", "Cow", "Cow.glb", 1.6, "Moo", "Attack_Headbutt", "moo", tags=["farm"], fact="A cow's stomach has four parts, and it spends up to eight hours a day chewing the cud."),
    animal("bull", "Bull", "Bull.glb", 1.7, "Charge", "Attack_Headbutt", "moo", tags=["farm"], fact="Bulls hardly see red. It's the movement of the cape they charge at."),
    animal("alpaca", "Alpaca", "Alpaca.glb", 1.8, "Bleat", "Attack_Headbutt", "bleat", tags=["llama"], fact='Alpacas hum to each other, and a whole herd shares one toilet.'),
    animal("deer", "Deer", "Deer.glb", 1.5, "Snort", "Attack_Kick", "snort", fact='In most kinds of deer only the males have antlers, and they grow a new pair every year.'),
    animal("stag", "Stag", "Stag.glb", 2.0, "Snort", "Attack_Headbutt", "snort", tags=["deer", "reindeer"], fact='Antlers grow faster than almost anything else on an animal: up to {2 cm} a day in summer.'),
    animal("donkey", "Donkey", "Donkey.glb", 1.4, "Bray", "Attack_Kick", "bray", tags=["farm"], fact="In open desert, a donkey's bray can carry for about {3 km}."),
    animal("fox", "Fox", "Fox.glb", 0.55, "Yip", "Attack", "yip", "step-paw", fact="Foxes may use the Earth's magnetic field to aim when they pounce on mice under the snow."),
    animal("wolf", "Wolf", "Wolf.glb", 0.85, "Growl", "Attack", "growl", "step-paw", fact="In open country a wolf's howl can be heard about {10 km} away."),
    animal("husky", "Husky", "Husky.glb", 0.7, "Bark", "Attack", "bark", "step-paw", tags=["dog", "puppy"], fact='The Chukchi people of Siberia bred huskies to pull light sleds over long distances.'),
    animal("shiba", "Shiba Inu", "ShibaInu.glb", 0.55, "Bark", "Attack", "yip", "step-paw", tags=["dog", "puppy"], fact="One of Japan's oldest breeds, protected there as a natural monument since 1936."),
    # sea life, floating at head height
    swimmer("whale", "Whale", "Whale.glb", 2.6, 14.0, "whale", "A humpback whale grows to about {14 m}, and its song carries for many kilometres.", 1.6),
    swimmer("great-white", "Great white shark", "Shark.glb", 2.2, 4.5, "splash", "Usually {3.5 to 5 m} long. It has been around for longer than people have."),
    swimmer("dolphin", "Dolphin", "Dolphin.glb", 1.6, 2.8, "dolphin", "Bottlenose dolphins are {2 to 4 m} long, and each has its own whistle, a bit like a name."),
    swimmer("manta", "Manta ray", "Manta_ray.glb", 1.8, 7.0, "bubbles", "The giant manta's wings can span {7 m}. It eats plankton."),
    fish("shark", "Baby shark", "Shark.glb", 1.2, fact='Most sharks are born with a full set of teeth, ready to look after themselves.'),
    fish("swordfish", "Swordfish", "Swordfish.glb", 1.3, fact='It slashes at fish with its sword rather than spearing them.'),
    fish("clownfish", "Clownfish", "Clownfish.glb", 0.35, real=0.1, fact="About {10 cm} long. It lives among an anemone's stinging tentacles, which don't hurt it."),
    fish("goldfish", "Goldfish", "Goldfish.glb", 0.3, fact='Goldfish can remember things for months, not three seconds.'),
    fish("koi", "Koi", "Koi.glb", 0.45, fact='Koi are a kind of carp, and some live for more than 50 years.'),
    fish("blue-tang", "Blue tang", "BlueTang.glb", 0.35, fact='It has a sharp spine on each side of its tail, which is why its family are called surgeonfish.'),
    fish("puffer", "Pufferfish", "Puffer.glb", 0.35, fact='It gulps water to swell to two or three times its size. Most kinds are poisonous to eat.'),
    fish("anglerfish", "Anglerfish", "Anglerfish.glb", 0.45, fact="The light on its head is a lure: it glows thanks to bacteria that live inside."),
    fish("blobfish", "Blobfish", "Blobfish.glb", 0.45, fact="It only looks like a blob out of the deep. Down there, the pressure keeps it fish-shaped."),
    fish("piranha", "Piranha", "Piranha.glb", 0.35, fact='Piranhas eat plants and scraps as well as fish, and they bark at each other.'),
    # robots
    mech("robot-leela", "Dancing robot", "Leela.glb", 2.1),
    mech("robot-stan", "Big robot", "Stan.glb", 2.4),
    pilot("mech-panda", "Red panda mech", "RaeTheRedPanda"),
    pilot("mech-frog", "Frog mech", "FinnTheFrog"),
    pilot("mech-flamingo", "Flamingo mech", "FernandoTheFlamingo"),
    pilot("mech-bee", "Bee mech", "BarbaraTheBee"),
    # space
    astronaut("astro-panda", "Red panda astronaut", "RaeTheRedPanda"),
    astronaut("astro-frog", "Frog astronaut", "FinnTheFrog"),
    astronaut("astro-flamingo", "Flamingo astronaut", "FernandoTheFlamingo"),
    astronaut("astro-bee", "Bee astronaut", "BarbaraTheBee"),
    f("rover", "Moon rover", "space", "space", "Rover_1-transformed.glb", [0, 0, 1.5], "box", "uniform", trick="hop", voice="radio", act="Hop"),
    f("spaceship", "Spaceship", "space", "space", "Spaceship_BarbaraTheBee-transformed.glb", [0, 0, 1.0], "box", "uniform", floats=0.9, trick="flip", voice="whoosh", act="Loop"),
    f("planet-giant", "Striped planet", "space", "space", "Planet_6-transformed.glb", [0, 0, 0.8], "box", "uniform", floats=1.2, trick="spin", voice="whoosh", act="Spin"),
    f("planet-blue", "Little blue planet", "space", "space", "Planet_1-transformed.glb", [0, 0, 0.5], "box", "uniform", floats=1.4, trick="spin", voice="whoosh", act="Spin"),
    # creepy-crawlies, giant by default; "Real size" makes them tiny
    bug("spider", "Giant spider", "Spider.glb", 0.5, "Spider", "Rear up", "skitter", 0.01, {"stand": "Idle", "walk": "Walk", "act": "Attack", "jump": "Jump"},
        "A real one like this is about {3 cm} across, legs and all. Real size makes it that small.", feet="step-paw", tags=["prank"]),
    bug("frog", "Giant frog", "Frog.glb", 0.5, "Frog", "Croak", "croak", 0.04, {"stand": "Idle", "walk": "Jump", "act": "Attack"},
        "Red-eyed tree frogs are {4 to 7 cm} long. Real size makes this one fit in your hand.", feet="step-paw", speeds=[0.9, 1.6]),
    bug("snake", "Snake", "Snake.glb", 0.45, "Snake", "Hiss", "hiss", 0.15, {"stand": "Idle", "walk": "Walk", "act": "Attack", "jump": "Jump"},
        "It smells with its tongue: each flick carries scents to the roof of its mouth.", speeds=[0.4, 0.8]),
    bug("rat", "Rat", "Rat.glb", 0.3, "Rat", "Squeak", "squeak", 0.1, {"stand": "Idle", "walk": "Walk", "run": "Run", "act": "Attack", "jump": "Jump"},
        "Rats laugh when they're tickled, at a pitch too high for us to hear.", feet="step-paw", tags=["mouse", "prank"]),
    bug("wasp", "Giant wasp", "Wasp.glb", 0.35, "Wasp", "Buzz", "buzz", 0.008, {"stand": "Flying", "walk": "Flying", "act": "Attack"},
        "A common wasp is about {15 mm} long.", floats=1.3, speeds=[0.9, 1.8]),
    f("bee", "Bumblebee", "bugs", "platformer", "Bee.glb", [0, 0, 0.35], "box", "uniform", floats=1.2, real=0.012,
      anims={"stand": "Flying", "walk": "Flying", "act": "Bite_Front"}, act="Buzz", voice="buzz", speeds=[0.8, 1.6], fact='Bumblebees shiver to warm up, so they can fly on days too cold for other bees.'),
    f("crab", "Crab", "bugs", "platformer", "Crab.glb", [0, 0, 0.4], "box", "uniform", real=0.06, dances=True, brighten=2.4,
      anims={"stand": "Idle", "walk": "Walk", "act": "Dance", "jump": "Jump"}, act="Dance", voice="clack", feet="step-paw", speeds=[0.5, 1.0], fact='Most crabs walk sideways because their knees only bend that way.'),
    # characters
    f("bunny", "Blue bunny", "characters", "platformer", "Character.glb", [0, 0, 1.0], "box", "uniform",
      anims={"stand": "Idle", "walk": "Walk", "run": "Run", "act": "Wave", "jump": "Jump"}, act="Wave", voice="squeaky", feet="step-paw", tags=["rabbit"]),
    f("goblin", "Goblin", "characters", "platformer", "Enemy.glb", [0, 0, 0.8], "box", "uniform", dances=True, brighten=1.7,
      anims={"stand": "Idle", "walk": "Walk", "act": "Dance", "jump": "Jump"}, act="Dance", voice="growl", feet="step-paw", speeds=[0.6, 1.2], tags=["monster"]),
    f("skull", "Dancing skull", "characters", "platformer", "Skull.glb", [0, 0, 0.7], "box", "uniform", dances=True, brighten=1.5,
      anims={"stand": "Idle", "walk": "Walk", "act": "Dance", "jump": "Jump"}, act="Dance", voice="bones", feet="step-paw", speeds=[0.6, 1.2], tags=["halloween", "skeleton"]),
    f("heart", "Big heart", "characters", "platformer", "Heart.glb", [0, 0, 0.8], "box", "uniform", floats=0.9, trick="grow", voice="pop", act="Beat", brighten=2.6),
    f("star", "Gold star", "characters", "platformer", "Star.glb", [0, 0, 0.7], "box", "uniform", floats=1.0, trick="spin", voice="done", act="Spin", brighten=1.4),
    f("chest", "Treasure chest", "characters", "platformer", "Chest.glb", [0, 0, 0.8], "box", "uniform", trick="hop", voice="boing", act="Hop"),
]
