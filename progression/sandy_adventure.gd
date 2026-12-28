# Sandy Island adventure progress, following the ORIGINAL stage table.
#
# Source (static .data of the shipped binary, read directly):
#   0x530c9c  per stage 4 challengers x {position index, enabled}
#   0x530c78  position names: intro3_<npc>pos / default_<npc>pos
#     stage 0-1  challengers hidden          (INTRO, PRE_TOWN_HALL)
#     stage 2    all four at intro3 places   (TOWN_HALL), none enabled
#     stage 3    Workman enabled
#     stage 4    + Postman
#     stage 5    + Fireman
#     stage 6    + Policeman
#     stage 7    all four (island done)
#   Story values and tracks (REA, own notes):
#     WORKMAN 3 -> Track 1, POSTMAN 4 -> Track 2, FIREMAN 5 -> Track 3,
#     POLICEMAN 6 -> Track 4.
#
# Rebuild decisions, explicitly NOT original:
#  - (won = first place, as in the original, FUN_00411B10)
#  - the save format and location (the original save layout is not decoded).
extends RefCounted

const Rivals = preload("res://gameplay/rivals.gd")
const SAVE_VERSION: int = 1
const DEFAULT_SAVE_PATH: String = "user://sandy_adventure.json"
const FINAL_STAGE: int = 7
const FIRST_CHALLENGE_STAGE: int = 3

# Stage n = the first n of them are over. Between them the player drives: from
# Sparky's lesson to the beach, back to the town hall ($carposition, SP_INTRO5/6).
const INTRO_SCRIPTS: Array[String] = ["INTRO1.TXT", "INTRO2.TXT", "INTRO3.TXT"]
const INTRO_CARS: Array[String] = ["intro1_carpos", "intro1_carpos", "intro2_carpos"] # where the drive of a stage starts

# Order = original challenger index (0 workman2, 1 postman, 2 fireman, 3 policeman).
const CHALLENGES: Array[Dictionary] = [
	{"id": "workman", "car": "wk2carpos", "npc": "Bauarbeiter", "track": 1, "story": "WORKMAN_CHALLENGE",
		"challenge": "WORKMAN2CHALLENGE.TXT", "win": "WORKMAN2WIN.TXT", "lose": "WORKMAN2LOSE.TXT"},
	{"id": "postman", "car": "postcarpos", "npc": "Postbote", "track": 2, "story": "POSTMAN_CHALLENGE",
		"challenge": "POSTMANCHALLENGE.TXT", "win": "POSTMANWIN.TXT", "lose": "POSTMANLOSE.TXT"},
	{"id": "fireman", "car": "firecarpos", "npc": "Feuerwehrmann", "track": 3, "story": "FIREMAN_CHALLENGE",
		"challenge": "FIREMANCHALLENGE.TXT", "win": "FIREMANWIN.TXT", "lose": "FIREMANLOSE.TXT"},
	{"id": "policeman", "car": "polcarpos", "npc": "Polizist", "track": 4, "story": "POLICEMAN_CHALLENGE",
		"challenge": "POLICEMANCHALLENGE.TXT", "win": "POLICEMANWIN.TXT", "lose": "POLICEMANLOSE.TXT"},
]

# Original table, row = stage, column = challenger: enabled?
const STAGE_ENABLED: Array = [
	[false, false, false, false],
	[false, false, false, false],
	[false, false, false, false],
	[true, false, false, false],
	[true, true, false, false],
	[true, true, true, false],
	[true, true, true, true],
	[true, true, true, true],
]

var stage: int = 0
var best_places: Dictionary = {}
var save_path: String = DEFAULT_SAVE_PATH


func challenge(index: int) -> Dictionary:
	return CHALLENGES[index] if index >= 0 and index < CHALLENGES.size() else {}


func challenge_index(id: String) -> int:
	for index: int in range(CHALLENGES.size()):
		if CHALLENGES[index].id == id:
			return index
	return -1


func is_enabled(index: int) -> bool:
	if index < 0 or index >= CHALLENGES.size():
		return false
	return bool(STAGE_ENABLED[clampi(stage, 0, STAGE_ENABLED.size() - 1)][index])


func intro_done() -> bool:
	return stage >= FIRST_CHALLENGE_STAGE


func island_done() -> bool:
	return stage >= FINAL_STAGE


# The newest challenger this stage unlocked; beating them advances the story.
func current_challenge() -> int:
	if stage < FIRST_CHALLENGE_STAGE or stage >= FINAL_STAGE:
		return -1
	return stage - FIRST_CHALLENGE_STAGE


func finish_intro() -> void:
	if stage < FIRST_CHALLENGE_STAGE:
		stage = FIRST_CHALLENGE_STAGE


# Free drive through Sandy Bay from a named place.
static func drive_config(humans: int, start_at: String) -> Dictionary:
	return load("res://gameplay/original_track_race.gd").explore_config(humans).merged({"start_at": start_at})


# Story config of a new game: the first film, then the drive.
static func intro_film(humans: int) -> Dictionary:
	return {"scripts": [INTRO_SCRIPTS[0]], "folder": "SANDY ISLAND",
		"player_name": preload("res://shared/player_settings.gd").of(0).name,
		"next_scene": "res://gameplay/original_track_race.tscn",
		"next_meta": {"name": "lr2_race_config", "value": drive_config(humans, INTRO_CARS[0])}}


# Story config: the challenger's film, then the race against the full grid.
# driving = the challenger was met on the road, the race leads back there.
static func challenge_film(index: int, humans: int, driving: bool = false) -> Dictionary:
	return {
		"scripts": [CHALLENGES[index].challenge],
		"folder": "SANDY ISLAND",
		"player_name": preload("res://shared/player_settings.gd").of(0).name,
		"next_scene": "res://gameplay/original_track_race.tscn",
		"next_meta": {"name": "lr2_race_config", "value": {"humans": humans, "ai": Rivals.opponents(0, int(CHALLENGES[index].track), humans, true),
			"laps": Rivals.laps(0, int(CHALLENGES[index].track)), "track": int(CHALLENGES[index].track), "challenge": index, "driving": driving}},
	}


# Records a challenge result. Only beating the newest challenger advances the
# stage; re-racing an earlier one just improves its best place.
func record_result(index: int, place: int) -> Dictionary:
	if not is_enabled(index):
		return {"valid": false, "error": "challenge is not enabled at this stage", "advanced": false}
	var id: String = CHALLENGES[index].id
	if place >= 1 and (not best_places.has(id) or place < int(best_places[id])):
		best_places[id] = place
	var won: bool = place == 1
	var advanced: bool = false
	if won and index == current_challenge():
		stage += 1
		advanced = true
	return {"valid": true, "error": "", "won": won, "advanced": advanced, "stage": stage}


# Stage that fits a stored game (progression/game_progress.gd): 0 without a
# won Sandy race, else one stage per won challenger.
static func stage_from_progress(progress) -> int:
	var won: int = 0
	while won < CHALLENGES.size() and progress.track_done(0, won + 1):
		won += 1
	return FIRST_CHALLENGE_STAGE + won if won > 0 else 0


func to_dictionary() -> Dictionary:
	return {"version": SAVE_VERSION, "stage": stage, "best_places": best_places.duplicate()}


func from_dictionary(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", -1)) != SAVE_VERSION:
		return {"valid": false, "error": "unsupported adventure save"}
	var loaded_stage: int = int(data.get("stage", -1))
	if loaded_stage < 0 or loaded_stage > FINAL_STAGE:
		return {"valid": false, "error": "adventure stage out of range"}
	stage = loaded_stage
	best_places = {}
	var places: Variant = data.get("best_places", {})
	if typeof(places) == TYPE_DICTIONARY:
		for id: Variant in places.keys():
			if challenge_index(str(id)) >= 0 and int(places[id]) >= 1:
				best_places[str(id)] = int(places[id])
	return {"valid": true, "error": ""}


func save() -> Dictionary:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		return {"valid": false, "error": "cannot write %s" % save_path}
	file.store_string(JSON.stringify(to_dictionary()))
	file.close()
	return {"valid": true, "error": ""}


func load_saved() -> Dictionary:
	if not FileAccess.file_exists(save_path):
		return {"valid": true, "error": "", "fresh": true}
	var result: Dictionary = from_dictionary(JSON.parse_string(FileAccess.get_file_as_string(save_path)))
	result["fresh"] = false
	return result
