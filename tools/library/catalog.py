"""The 3D library: which free models Cutaway bundles, what they're called and how big they are by default.

Every model is CC0 (public domain): Quaternius's packs, through the mirrors named in SOURCES.
build_library.py copies or converts them into ios/Cutaway/Resources/Library and docs/models, and writes
library.json from this list. Sizes are width x depth x height in metres, front facing +Z (glTF's own front).

fit:  stretch  - furniture: scaled to the exact width, depth and height asked for
      uniform  - lamps, plants, animals: scaled evenly, by height (or by length for fish)
"""

PACKS = [
    {"id": "interior", "name": "Ultimate House Interior Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/ultimatehomeinterior.html"},
    {"id": "furniture2019", "name": "Furniture Pack (March 2019)", "by": "Quaternius", "url": "https://quaternius.com"},
    {"id": "holiday", "name": "Holiday Pack (November 2016)", "by": "Quaternius", "url": "https://quaternius.com"},
    {"id": "dinosaurs", "name": "Animated Dinosaur Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/animateddinosaurs.html"},
    {"id": "animals", "name": "Ultimate Animated Animal Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/ultimateanimatedanimals.html"},
    {"id": "fish", "name": "Animated Cute Fish Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/cutefish.html"},
    {"id": "mechs", "name": "Animated Mech Pack", "by": "Quaternius", "url": "https://quaternius.com/packs/animatedmech.html"},
]

SHOWCASE = "/home/claude/trebeljahr/quaternius-showcase/public/glb"      # github.com/trebeljahr/quaternius-showcase
MIRROR = "/home/claude/beep2bleep/freeassetsbykenneynlandquaternius/FreeModels by Quaternius[Patreon]"  # github.com/beep2bleep/FreeAssetsByKenneyNLandQuaternius
SOURCES = {
    "interior": SHOWCASE + "/house_interior_pack",
    "furniture2019": MIRROR + "/Home and Buildings/Furniture Pack - March 2019/Blends",
    "holiday": MIRROR + "/Miscellaneous/Holiday pack - Nov 2016/Blends",
    "dinosaurs": SHOWCASE + "/dinosaurs_pack",
    "animals": SHOWCASE + "/animals_pack",
    "fish": SHOWCASE + "/cute_fish_pack",
    "mechs": SHOWCASE + "/mech_pack",
}

CATEGORIES = [
    ("beds", "Beds"), ("sofas", "Sofas and chairs"), ("tables", "Tables and desks"), ("storage", "Storage"),
    ("kitchen", "Kitchen and laundry"), ("bathroom", "Bathroom"), ("lights", "Lights"), ("decor", "Plants and rugs"),
    ("holiday", "Christmas"), ("dinosaurs", "Dinosaurs"), ("animals", "Animals"), ("sea", "Sea life"), ("robots", "Robots"),
]


def f(id, name, cat, pack, file, size, kind, fit="stretch", **extra):
    return dict(id=id, name=name, category=cat, pack=pack, source=file, size=size, kind=kind, fit=fit, **extra)


def dino(id, name, file, h, prefix, real, stride):
    """Room-sized (h, about what a room takes), with the real animal's height for the editor's Real size button.
    stride: the height its walk and run speeds (0.9 and 3.0 m/s) look right at, so its feet don't slide."""
    k = h / stride
    return f(id, name, "dinosaurs", "dinosaurs", file, [0, 0, h], "box", "uniform",
             anims={"stand": f"Armature|{prefix}_Idle", "walk": f"Armature|{prefix}_Walk", "run": f"Armature|{prefix}_Run",
                    "act": f"Armature|{prefix}_Attack", "jump": f"Armature|{prefix}_Jump"}, act="Roar",
             speeds=[round(0.9 * k, 3), round(3.0 * k, 3)], real=real)


def animal(id, name, file, h, act="Eating", act_name="Eat"):
    return f(id, name, "animals", "animals", file, [0, 0, h], "box", "uniform",
             anims={"stand": "AnimalArmature|Idle", "walk": "AnimalArmature|Walk", "run": "AnimalArmature|Gallop",
                    "act": f"AnimalArmature|{act}", "jump": "AnimalArmature|Gallop_Jump"}, act=act_name, speeds=[1.0, 4.0])


def fish(id, name, file, length):
    return f(id, name, "sea", "fish", file, [0, length, 0], "box", "uniform", floats=1.1,
             anims={"stand": "Fish_Armature|Swimming_Normal", "walk": "Fish_Armature|Swimming_Normal",
                    "run": "Fish_Armature|Swimming_Fast", "act": "Fish_Armature|Attack"}, act="Snap", speeds=[0.5, 1.6])


def mech(id, name, file, h):
    return f(id, name, "robots", "mechs", file, [0, 0, h], "box", "uniform",
             anims={"stand": "Idle", "walk": "Walk", "run": "Run", "act": "Dance", "jump": "Jump", "wave": "Hello"},
             act="Dance", speeds=[1.0, 2.6])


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
    dino("trex", "T. rex", "Trex.glb", 1.5, "TRex", 4.0, 2.3),
    dino("raptor", "Velociraptor", "Velociraptor.glb", 1.0, "Velociraptor", 0.5, 1.1),
    dino("triceratops", "Triceratops", "Triceratops.glb", 1.3, "Triceratops", 3.0, 1.6),
    dino("stegosaurus", "Stegosaurus", "Stegosaurus.glb", 1.4, "Stegosaurus", 4.0, 1.9),
    dino("brachio", "Apatosaurus", "Apatosaurus.glb", 2.2, "Apatosaurus", 9.0, 2.4),
    dino("parasaur", "Parasaurolophus", "Parasaurolophus.glb", 1.6, "Parasaurolophus", 4.8, 2.2),
    # animals at about their real size
    animal("horse", "Horse", "Horse.glb", 2.0, "Attack_Kick", "Kick"),
    animal("cow", "Cow", "Cow.glb", 1.6),
    animal("bull", "Bull", "Bull.glb", 1.7, "Attack_Headbutt", "Charge"),
    animal("alpaca", "Alpaca", "Alpaca.glb", 1.8),
    animal("deer", "Deer", "Deer.glb", 1.5),
    animal("stag", "Stag", "Stag.glb", 2.0),
    animal("donkey", "Donkey", "Donkey.glb", 1.4),
    animal("fox", "Fox", "Fox.glb", 0.55),
    animal("wolf", "Wolf", "Wolf.glb", 0.85, "Attack", "Snap"),
    animal("husky", "Husky", "Husky.glb", 0.7),
    animal("shiba", "Shiba Inu", "ShibaInu.glb", 0.55),
    # sea life, floating at head height
    fish("shark", "Shark", "Shark.glb", 1.6),
    fish("swordfish", "Swordfish", "Swordfish.glb", 1.3),
    fish("clownfish", "Clownfish", "Clownfish.glb", 0.35),
    fish("goldfish", "Goldfish", "Goldfish.glb", 0.3),
    fish("koi", "Koi", "Koi.glb", 0.45),
    fish("blue-tang", "Blue tang", "BlueTang.glb", 0.35),
    fish("puffer", "Pufferfish", "Puffer.glb", 0.35),
    fish("anglerfish", "Anglerfish", "Anglerfish.glb", 0.45),
    # robots
    mech("robot-leela", "Dancing robot", "Leela.glb", 2.1),
    mech("robot-stan", "Big robot", "Stan.glb", 2.4),
]
