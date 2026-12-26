# Original weapon/power-up types of LEGO Racers 2 and what is known about them.
#
# Provenance (REA, LEGO Racers 2.exe sha256 e1a5c21d..., read only):
#  [O] 00490290 Weapons Manager pool: per numeric type a ctor and a pool count,
#      allocation order 1(2) 2(2) 6(4) 4(2) 5(8) 3(4) 7(4) 8(8) 9(8);
#      004905a0 selects only types 1..7 (gameplay/items/item_weight_policy.gd).
#  [O] type -> name via the sound/model strings each ctor/loader references:
#      1 ctor 486b90, loader 486c60: ncharge/ndrop/ndissap .vag     -> Nemesis
#      2 ctor 489ae0: swcharge/swfire/swrumble .vag                   -> Shockwave
#      6 ctor 48e4f0: tbfire/tbdrop/loops\tbcharge .vag               -> Thunderball
#      4 ctor 483a50: builds the name from " CorkScrew"; csfire .vag  -> Corkscrew
#  [D] by address neighbourhood (string xref sits directly behind the ctor,
#      not inside a decoded function):
#      3 ctor 481910, 4819f0 references bhhit.vag                     -> Bloodhound
#      5 ctor 48b850, 0x48d0d6 references slfire.vag                  -> Slizer Disc
#      7 ctor 48db50, 0x48dc39 references loops\Stealth.vag           -> Stealth
#  [O] timing constants of 1/2 from the decoded kernels (native_*_item.gd).
#  [O] rules and values of use, flight and hit: own notes.
extends RefCounted

const NEMESIS := 1
const SHOCKWAVE := 2
const BLOODHOUND := 3
const CORKSCREW := 4
const SLIZER := 5
const THUNDERBALL := 6
const STEALTH := 7

# Pool counts from 00490290 [O]. A type whose pool is used up cannot be drawn
# (004905a0 skips it and keeps subtracting, see ItemWeightPolicy.choose).
const POOL := {1: 2, 2: 2, 6: 4, 4: 2, 5: 8, 3: 4, 7: 4}

# Sounds per phase: own notes waffen_sound_effekte (19.11.2026);
# Bloodhound fire and Corkscrew/Bloodhound hit share files (ANALYZED pairing),
# BHALERT is loaded by no weapon in the original and is not used.
const PICKUP_SOUND := "COMMON/WEPPICK.wav" # PowerupBrick, VERIFIED
const INFO := {
	1: {"name": "Nemesis", "evidence": "O", "model": "",
		"sounds": {"charge": "WEAPONS/NCHARGE.wav", "drop": "WEAPONS/NDROP.wav", "end": "WEAPONS/NDISSAP.wav", "loop": "COMMON/LOOPED/CAVEWIND.wav"},
		# [O] FUN_004878B0: build 2 s (radius grows 0.2/s), held and lying together
		# 6 s (lying it grows to 1.3), fade 3 s = 11 s.
		"ramp": 2.0, "hold": 6.0, "fade": 3.0},
	2: {"name": "Shockwave", "evidence": "O", "model": "",
		"sounds": {"charge": "WEAPONS/SWCHARGE.wav", "fire": "WEAPONS/SWFIRE.wav", "rumble": "WEAPONS/SWRUMBLE.wav"},
		# [O] 533aac charge 3.0, 533ab0 active 4.0, pulse 0.25, max 8 pulses.
		"charge": 3.0, "active": 4.0, "pulse": 0.25, "pulses": 8},
	3: {"name": "Bloodhound", "evidence": "D", "model": "models/GAME_DATA/COMMON/WEAPONS/BLOODHOUND/MODELS/BLOODHOUND_WEAPON.gltf",
		"sounds": {"fire": "WEAPONS/CSFIRE.wav", "fly": "WEAPONS/LOOPS/BHFIRELP.wav", "hit": "WEAPONS/BHHIT.wav"}},
	4: {"name": "Corkscrew", "evidence": "O", "model": "models/GAME_DATA/COMMON/WEAPONS/CORKSCREW/MODELS/CORKSCREW_ROCKET.gltf",
		"sounds": {"drill": "WEAPONS/LOOPS/CSDRILL.wav", "fire": "WEAPONS/CSFIRE.wav", "fly": "WEAPONS/LOOPS/CSFLY.wav", "hit": "WEAPONS/BHHIT.wav"}},
	5: {"name": "Slizer Disc", "evidence": "D", "model": "models/GAME_DATA/COMMON/WEAPONS/SLIZER_DISK/SLIZER_DISK.gltf",
		"sounds": {"fire": "WEAPONS/SLFIRE.wav", "fly": "WEAPONS/LOOPS/SLFLY.wav", "bounce": "WEAPONS/SLBOUNCE.wav", "hit": "WEAPONS/SLHIT.wav"}},
	6: {"name": "Thunderball", "evidence": "O", "model": "",
		"sounds": {"charge": "WEAPONS/LOOPS/TBCHARGE.wav", "fire": "WEAPONS/TBFIRE.wav", "drop": "WEAPONS/TBDROP.wav"}},
	7: {"name": "Stealth", "evidence": "D", "model": "",
		"sounds": {"loop": "WEAPONS/LOOPS/STEALTH.wav", "steal": "WEAPONS/STSTEAL.wav"}},
}

# Strength handed to the hit (0x44A280 and the weapons' own code); a Shockwave
# pulse and a Slizer cost fixed bricks (vehicles/reference_vehicle_body.gd).
const STRENGTH := {2: 0.0, 3: 170.0, 4: 255.0, 5: 0.0, 6: 255.0, 9: 200.0}


static func name_of(type_id: int) -> String:
	return str(INFO.get(type_id, {}).get("name", "kein Power-Up"))


# Rebuild: bricks a hit costs, times the upgrades and the weight of the car.
static func damage_factor(vehicle: Object) -> float:
	return float(vehicle.get_meta(&"lr2_damage_factor", 1.0)) * float(vehicle.get_meta(&"lr2_weight_damage_factor", 1.0))
