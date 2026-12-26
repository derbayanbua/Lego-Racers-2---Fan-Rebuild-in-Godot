# The four further race worlds next to Sandy Island and where their data lives.
#
# Evidence:
#  - terrain per world: world-terrains-v1/index.json (cLegoTerrain/cTerrain2
#    record of the world's .WRL -> exported terrain bundle);
#  - Car Craze: tracks 1-4 run on carcraze-track01..04, the bonus track (5)
#    on carcraze-track05 (export 563ebcd). Track 3 starts on cc_bridge, track 5
#    runs entirely on object roads (CC_ROAD_QUARTER01-04, CC_ROAD_RAMPS);
#  - track names TRK_NM_<ARC|DIN|MAR|XAL><n>, world names WRLD_*, loading
#    screens and world icons: original strings / frontend textures;
#  - cSea records exist in ARCTIC.WRL and DINO.WRL only (records.json).
# Rebuild values, not original: sky colours, seen only behind the original sky
# (world_effects.gd) and in the ambient light. The sea lies in world_water.gd.
extends RefCounted

const FE: String = "GAME DATA/FRONTEND/FRONTEND BITS/"
const TRACKS: Array[int] = [1, 2, 3, 4, 5]

const WORLDS: Dictionary = {
	"arctic": {
		"label_key": "WRLD_ARCTIC", "objects": "arctic", "track_key": "TRK_NM_ARC%d",
		"terrain": {1: "arctic-robs-love-child", 2: "arctic-robs-love-child", 3: "arctic-robs-love-child",
			4: "arctic-robs-love-child", 5: "arctic-robs-love-child"},
		"cars": "ARCTIC", "name": "Arctic",
		"icon": FE + "CIRCULAR THING/WORLD ICON ARCTIC.MIP",
		"loading": FE + "LOADING SCREENS/BACKGROUNDS/PC/LOADING ARCTIC 0%d.MIP",
		"sky_top": Color(0.36, 0.55, 0.82), "sky_horizon": Color(0.86, 0.91, 0.97),
	},
	"mars": {
		"label_key": "WRLD_MARS", "objects": "mars", "track_key": "TRK_NM_MAR%d",
		"terrain": {1: "mars-okses-lovechild", 2: "mars-okses-lovechild", 3: "mars-okses-lovechild",
			4: "mars-okses-lovechild", 5: "mars-okses-lovechild"},
		"cars": "MARS", "name": "Mars",
		"icon": FE + "CIRCULAR THING/WORLD ICON LOM.MIP",
		"loading": FE + "LOADING SCREENS/BACKGROUNDS/PC/LOADING MARS 0%d.MIP",
		"sky_top": Color(0.30, 0.16, 0.12), "sky_horizon": Color(0.85, 0.55, 0.38),
	},
	"dino": {
		"label_key": "WRLD_DINO", "objects": "dino", "track_key": "TRK_NM_DIN%d",
		"terrain": {1: "dino-adventurers", 2: "dino-adventurers", 3: "dino-adventurers",
			4: "dino-adventurers", 5: "dino-adventurers"},
		"cars": "ADVENTURE", "name": "Dino Island",
		"icon": FE + "CIRCULAR THING/WORLD ICON ADVENTURERS.MIP",
		"loading": FE + "LOADING SCREENS/BACKGROUNDS/PC/LOADING DINO VALLEY 0%d.MIP",
		"sky_top": Color(0.32, 0.52, 0.72), "sky_horizon": Color(0.80, 0.86, 0.80),
	},
	"carcraze": {
		"label_key": "WRLD_XALAX", "objects": "carcraze", "track_key": "TRK_NM_XAL%d",
		"terrain": {1: "carcraze-track01", 2: "carcraze-track02", 3: "carcraze-track03",
			4: "carcraze-track04", 5: "carcraze-track05"},
		"cars": "CARCRAZE", "name": "Xalax",
		"icon": FE + "CIRCULAR THING/WORLD ICON XALAX.MIP",
		"loading": FE + "LOADING SCREENS/BACKGROUNDS/PC/LOADING XALAX 0%d.MIP",
		"sky_top": Color(0.10, 0.08, 0.25), "sky_horizon": Color(0.55, 0.35, 0.65),
	},
}


static func has_world(world: String) -> bool:
	return WORLDS.has(world)


static func info(world: String) -> Dictionary:
	return WORLDS.get(world, {})


static func world_ids() -> Array:
	return ["dino", "arctic", "mars", "carcraze"]
