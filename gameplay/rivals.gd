# Who drives against the player, in which car, how many and how long.
#
# Decoded (static reading): character table 0x543724 (text, kind, name, car),
# line-up 0x428E40 with the lists 0x53EED4 / 0x53EEF4, cars per world 0x53EE34 /
# 0x53EE48, number of cars 0x4286CF, laps 0x53EE64, roles of the bosses 0x4288D9.
# The slot is the place in the list of all cars, the humans included.
extends RefCounted

# look in the films -> [text of the name, own car or "" for one of the world]
const CHARACTERS := {
	"SPARKY": ["", ""], "CASSIOPEIA": ["NPC_NM_CASS", ""], "PIPPIN": ["NPC_NM_PIPP", ""], "MR CUNNINGHAM": ["NPC_NM_CUNN", ""],
	"BARON ROSSO": ["NPC_NM_BARO", ""], "FRANKIE SOLIDO": ["NPC_NM_FRNK", ""], "MAC": ["NPC_NM_MAC", ""], "JOHNNY THUNDER": ["NPC_NM_JT", ""],
	"WORKMAN2": ["NPC_NM_WK2", "DIGGER"], "POSTMAN": ["NPC_NM_POST", "POST VAN"], "FIREMAN": ["NPC_NM_FIRE", "FIRE TRUCK"],
	"POLICEMAN": ["NPC_NM_POL", "POLICE CAR"], "SAM SANISTER": ["NPC_NM_SAM", "BUGATTI"], "ROCKET RACER": ["NPC_NM_RORA", "ROCKET RACER"],
	"LIGHTOR": ["NPC_NM_LTR", "LIGHTOR"], "WARRIOR": ["NPC_NM_WARR", "WARRIOR"], "HALLOWEEN": ["NPC_NM_GHOS", "GHOST"],
	"XMAS2": ["NPC_NM_CHLL", "CHILL"], "BEIGE RACER": ["NPC_NM_DUST", "DUSTER"], "XMAS1": ["NPC_NM_FREE", "FREEZE"], "GREEN RACER": ["NPC_NM_SNAK", "SNAKE"],
	"theberg": ["NPC_NM_BERG", ""], "bluemech": ["", ""], # they run, without a car
}
const EVERYWHERE := ["SPARKY", "CASSIOPEIA", "PIPPIN", "MR CUNNINGHAM", "BARON ROSSO", "FRANKIE SOLIDO", "MAC", "JOHNNY THUNDER"]
const XALAX := ["ROCKET RACER", "LIGHTOR", "WARRIOR", "HALLOWEEN", "XMAS2", "BEIGE RACER", "XMAS1", "GREEN RACER"]
const CHALLENGERS := {2: "POSTMAN", 3: "FIREMAN", 4: "POLICEMAN"} # Sandy Bay, else the workman
const BOSSES := {1: "theberg", 2: "SAM SANISTER", 3: "bluemech", 4: "ROCKET RACER"}
const WORLD_CARS := [
	["POLICE CAR", "BEACH BUGGY", "CG4X4", "DUMP TRUCK", "FIRE TRUCK", "POST VAN", "DIGGER"],
	["SNOW BUGGY", "POLAR SCOUT", "SMALL SKIDOO", "MID SKIDOO", "OUTPOST VEHICLE", "SNOW PLOUGH", "ARM VEHICLE", "ARCTIC SURFER"],
	["BUGATTI", "BROWN PICKUP", "DINO CATCHER", "JEEP", "CAT TRUCK", "DINO CHASE CAR", "TRUCK"],
	["ATV", "BUGGY1", "BUGGY2", "HOVER1", "HOVER2", "HOVER3", "MOON ROVER", "MOON ROVER2"],
	["XALAX1", "XALAX2", "XALAX3", "XALAX4", "XALAX5", "XALAX6"]]
# Adventure laps per world and track.
const LAPS := [[2, 3, 3, 3], [2, 3, 3, 3, 2], [3, 2, 2, 2, 2], [3, 3, 3, 3, 3], [3, 4, 3, 4, 3]]


# 4, 6 or 8 cars by the detail level (0x428BF0); the bonus games and the demo
# always have FULL (0x428650).
const FULL: int = 8


static func cars() -> int:
	return [4, 6, FULL, FULL][preload("res://shared/graphics_settings.gd").current().quality]


# {look, text, car}
static func of(world: int, track: int, slot: int, adventure: bool) -> Dictionary:
	var look: String = (XALAX if world == 4 else EVERYWHERE)[slot % 8]
	if adventure and world == 0:
		look = CHALLENGERS.get(track, "WORKMAN2")
	elif adventure and track == 5:
		look = BOSSES[world]
	var car: String = CHARACTERS[look][1]
	return {"look": look, "text": CHARACTERS[look][0], "car": car if not car.is_empty() else WORLD_CARS[world][slot % WORLD_CARS[world].size()]}


# Sandy Bay's challenges and the boss races are duels.
static func opponents(world: int, track: int, humans: int, adventure: bool) -> int:
	return 1 if adventure and (world == 0 or track == 5) else cars() - humans


static func laps(world: int, track: int) -> int:
	return LAPS[world][track - 1]
