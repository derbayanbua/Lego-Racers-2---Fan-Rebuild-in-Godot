# Interpreter for the original cinematic script format
# (GAME DATA/SCRIPTS/<world>/*.TXT), e.g.
#
#   $global
#       $name   firemanchallenge
#       $story  FIREMAN_CHALLENGE
#       $length 22.75
#       ...
#   $end
#   $time 3.5
#       $actor 1
#           $expression TALK 2
#       $end
#       $subtitle FIREMAN CHA_FIRE0 2.5
#
# Token vocabulary: SCRIPTS/SCRIPT KEY VALUE PAIRS.TXT (the shipped parser
# tables). Subtitles are read here; every other timed command becomes an entry
# of `events`, which gameplay/story/film_stage.gd plays.
extends RefCounted

# Who speaks (table 0x543728): key of the name, voice, portrait (-1 none, see ui/talk_box.gd).
enum {BERG, WOMAN, MAN, MARTIAN, WARRIOR, ANGRY}
const VOICES := ["BERG/BERG", "GENERIC FEMALES/GENF3", "GENERIC MEN/GENMN1", "MARTIANS/ALIEN", "WARRIOR/WAR", "GENERIC MEN/ANGRY"]
const VOICE_CLIPS := [7, 10, 8, 10, 10, 6]
const SPEAKERS := {
	"SPARKY": ["NPC_NM_SPKY", MAN, 81], "PIPPIN": ["NPC_NM_PIPP", WOMAN, 52], "THUNDER": ["NPC_NM_JT", MAN, 56],
	"WORKMAN2": ["NPC_NM_WK2", MAN, 65], "POSTMAN": ["NPC_NM_POST", MAN, 63], "FIREMAN": ["NPC_NM_FIRE", MAN, 62],
	"POLICEMAN": ["NPC_NM_POL", MAN, 64], "WORKMAN1": ["NPC_NM_WK1", MAN, 67], "WORKMAN3": ["NPC_NM_WK3", MAN, 69],
	"PROF_VOLTAGE": ["NPC_NM_PROF", MAN, 66], "FOREMAN": ["NPC_NM_FORE", MAN, 68], "DOCTOR": ["NPC_NM_DOC", MAN, 60],
	"NURSE": ["NPC_NM_NURS", WOMAN, 61], "LIGHTHOUSE_KEEPER": ["NPC_NM_LHKP", MAN, 59], "BEACH_BABE1": ["NPC_NM_BAB1", WOMAN, 71],
	"BEACH_BABE2": ["NPC_NM_BAB2", WOMAN, 72], "BEACH_BABE3": ["NPC_NM_BAB3", WOMAN, 73], "BEACH_DUDE": ["NPC_NM_BDUD", MAN, 70],
	"GENERIC_MALE1": ["NPC_NM_GM1", MAN, 78], "GENERIC_MALE2": ["NPC_NM_GM2", MAN, 79], "GENERIC_MALE3": ["NPC_NM_GM3", MAN, 80],
	"GENERIC_FEMALE1": ["NPC_NM_GF1", WOMAN, 75], "GENERIC_FEMALE2": ["NPC_NM_GF2", WOMAN, 76],
	"GENERIC_FEMALE3": ["NPC_NM_GF3", WOMAN, 77], "COASTGUARD": ["NPC_NM_CG", MAN, 58], "FISHERMAN": ["NPC_NM_FISH", MAN, 74],
	"SANISTER": ["NPC_NM_SAM", MAN, 57], "SLYBOOTS": ["NPC_NM_SLY", MAN, 53], "ACHU": ["NPC_NM_ACHU", MAN, 51],
	"MORAT": ["NPC_NM_MOR", MAN, 54], "BUNGO": ["NPC_NM_BUNG", MAN, 55], "ALEXIS": ["NPC_NM_ALEX", WOMAN, 50],
	"MIKE": ["NPC_NM_MIKE", MAN, 99], "BERG": ["NPC_NM_BERG", BERG, 89], "FROSTY": ["NPC_NM_FROS", MAN, 86],
	"CHILLY": ["NPC_NM_CHLY", MAN, 87], "ROSS": ["NPC_NM_CPRO", MAN, 85], "CRYSTAL": ["NPC_NM_CRYS", MAN, 84],
	"COSMO": ["NPC_NM_COSM", MAN, 83], "SCOOTER": ["NPC_NM_SCOO", MAN, 88], "ARCTIC_DOC": ["NPC_NM_DOC2", MAN, 82],
	"RIGEL": ["NPC_NM_RIG", MARTIAN, 94], "BB": ["NPC_NM_BB", MAN, 93], "DOC": ["NPC_NM_MDOC", MAN, 92], "VEGA": ["NPC_NM_VEG", MARTIAN, 90],
	"ALTAIR": ["NPC_NM_ALT", MARTIAN, 91], "SCIENTIST": ["NPC_NM_SCIE", MARTIAN, 97], "ANTARIES": ["NPC_NM_ANTA", MARTIAN, 98],
	"ROCKET_RACER": ["NPC_NM_RORA", MAN, 95], "LIGHTOR": ["NPC_NM_LTR", WARRIOR, -1], "WARRIOR": ["NPC_NM_WARR", WARRIOR, 96],
	"GHOST": ["NPC_NM_GHOS", WARRIOR, -1], "CHILL": ["NPC_NM_CHLL", WARRIOR, -1], "DUSTER": ["NPC_NM_DUST", WARRIOR, -1],
	"FREEZE": ["NPC_NM_FREE", WARRIOR, -1], "SNAKE": ["NPC_NM_SNAK", WARRIOR, -1],
}
const SECONDS_PER_LETTER: float = 0.1

var name: String = ""
var story: String = ""
var length: float = 0.0
var subtitles: Array[Dictionary] = []
var counts: Dictionary = {}
var events: Array[Dictionary] = [] # {time, command, target, args[, shot]}
var actors: Array[Dictionary] = [] # {name, idle}; $actor N is the index
var sounds: Dictionary = {} # name -> {sample, object, looped}
var car_position: String = ""
var figure_position: String = ""
var trigger: String = ""   # figure to talk to, lower case
var hotspot: int = 0       # jump point: 1 Arctic, 2 Dino, 3 Mars, 4 Xalax
var yesno: float = -1.0    # time of the question, -1 without one
var saves_positions: bool = false
var can_skip: bool = true
var fades: bool = true      # the world comes back out of the dark


# Key of a speaker's name in the string table.
static func speaker_key(token: String) -> String:
	return SPEAKERS.get(token.to_upper(), [token])[0]


# Long lines stay longer: a tenth of a second per letter and five more letters,
# plus half a second (0x4808D0). What follows moves back, what runs meanwhile
# is stretched. letters(key) -> length of the shown text.
func stretch(letters: Callable) -> void:
	for line: Dictionary in subtitles:
		var from: float = line.time
		var old: float = line.duration
		if old < 0.0: # until the next line (0x4808FA)
			var next: int = next_index_after(from)
			old = (subtitles[next].time if next >= 0 else length) - from
			line.duration = old
		var new: float = (letters.call(str(line.key)) + 5) * SECONDS_PER_LETTER + 0.5
		if new <= old or old <= 0.0:
			continue
		var later := func(event: Dictionary) -> bool: return event.time > from or event.time == from and event.order >= line.after
		# A running shot without an end of its own keeps its length (0x4805E9).
		var shots: Array = events.filter(func(e): return e.has("shot"))
		for k: int in range(shots.size()):
			if shots[k].shot.length <= 0.0 and not later.call(shots[k]):
				shots[k].shot.length = (shots[k + 1].time if k + 1 < shots.size() else length) - shots[k].time
		var moved := func(time: float) -> float: return time + new - old if time >= from + old else from + (time - from) * new / old if time > from else time
		for event: Dictionary in events:
			if later.call(event) and event.time < from + old:
				_slow(event, new / old)
			event.time = moved.call(event.time)
		for other: Dictionary in subtitles:
			if other != line:
				other.time = moved.call(other.time)
		if yesno >= 0.0:
			yesno = moved.call(yesno)
		length += new - old
		line.duration = new


# Voice of a line, -1 for none; "$jibber" ANGRY / NONE / DEFAULT holds for the
# lines after it (0x438D60). A player with one of the last three faces is a woman (0x4653FD).
func voice_of(line: Dictionary, woman: bool) -> int:
	var mood: String = ""
	for event: Dictionary in events:
		if event.command == "$jibber" and (event.time < line.time or event.time == line.time and event.order < line.after):
			mood = str(event.args[0]).to_upper()
	if mood == "NONE":
		return -1
	if mood == "ANGRY":
		return ANGRY
	var speaker: String = str(line.speaker).to_upper()
	if speaker == "PLAYER":
		return WOMAN if woman else MAN
	return SPEAKERS[speaker][1] if SPEAKERS.has(speaker) else -1


# 0x480860 shot, 0x480A50 animation, 0x480AD0 expression, 0x480DB0 path.
static func _slow(event: Dictionary, factor: float) -> void:
	if event.has("shot"):
		event.shot.length *= factor
	var args: Array = event.args
	match str(event.command):
		"$animation":
			if args.size() > 1: args[1] = str(str(args[1]).to_float() * factor)
			if args.size() > 2: args[2] = str(str(args[2]).to_float() / factor)
			elif args.size() == 2: args.append(str(1.0 / factor))
		"$expression":
			if args.size() > 1: args[1] = str(str(args[1]).to_float() * factor)
		"$motion":
			if args.size() > 3: args[3] = str(str(args[3]).to_float() / factor)


func parse(text: String) -> Dictionary:
	name = ""
	story = ""
	length = 0.0
	subtitles = []
	counts = {}
	events = []
	actors = []
	sounds = {}
	car_position = ""
	figure_position = ""
	trigger = ""
	hotspot = 0
	yesno = -1.0
	saves_positions = false
	can_skip = true
	fades = true
	var time: float = 0.0
	var line_number: int = 0
	var blocks: Array = [] # open blocks: [keyword, argument or shot]
	for raw: String in text.split("\n"):
		line_number += 1
		# Several commands can share a line: "$time 35  $actor 1".
		for command: String in raw.get_slice("#", 0).replace("\t", " ").split("$").slice(1):
			var parts: PackedStringArray = command.strip_edges().split(" ", false)
			if parts.is_empty():
				continue
			var keyword: String = "$" + parts[0].to_lower()
			var args: PackedStringArray = parts.slice(1)
			var block: Array = blocks.back() if not blocks.is_empty() else ["", ""]
			counts[keyword] = int(counts.get(keyword, 0)) + 1
			match keyword:
				"$name":
					if args.size() > 0: name = args[0]
				"$story":
					if args.size() > 0: story = args[0]
				"$length":
					if args.is_empty():
						continue
					if block[0] == "$cinematic":
						block[1].length = args[0].to_float()
					else:
						length = args[0].to_float()
				"$time":
					if args.is_empty() or not (args[0][0].is_valid_int() or args[0][0] in ".-"):
						return {"ok": false, "error": "line %d: $time without a number" % line_number}
					time = args[0].to_float()
					blocks.clear()
				"$subtitle":
					# $subtitle SPEAKER KEY DURATION
					if args.size() < 3 or not args[2].is_valid_float():
						return {"ok": false, "error": "line %d: malformed $subtitle" % line_number}
					subtitles.append({"time": time, "speaker": args[0], "key": args[1], "duration": float(args[2]), "after": events.size()})
				"$carposition":
					if args.size() > 0: car_position = args[0]
				"$figposition":
					if args.size() > 0: figure_position = args[0]
				"$trigger":
					if args.size() > 0: trigger = args[0].to_lower()
				"$hotspot":
					if args.size() > 0: hotspot = args[0].to_int()
				"$yesno": yesno = time
				"$savepositions": saves_positions = true
				"$nocancel": can_skip = false
				"$dontfade": fades = false
				"$setactor":
					if args.size() > 0: actors.append({"name": args[0], "idle": args[1] if args.size() > 1 else ""})
				"$global", "$dirlight", "$pointlight":
					blocks.append([keyword, ""])
				"$actor", "$mobile":
					blocks.append([keyword, args[0] if args.size() > 0 else ""])
				"$setsound":
					var sound := {"sample": "", "object": "", "looped": false}
					if args.size() > 0: sounds[args[0].to_lower()] = sound
					blocks.append([keyword, sound])
				"$cinematic":
					var shot := {"type": "", "objects": [], "start": Vector3.ZERO, "end": Vector3.ZERO, "offset": Vector3.ZERO,
						"tracking": 16.0, "zoom": "", "zoom_value": 0.0, "length": 0.0}
					events.append({"time": time, "command": "$cinematic", "target": "", "args": [], "shot": shot})
					blocks.append([keyword, shot])
				"$shot":
					if block[0] == "$cinematic" and args.size() > 0:
						block[1].type = args[0].to_upper()
						block[1].objects = Array(args.slice(1))
				"$startrelative", "$endrelative", "$targetoffset":
					if block[0] == "$cinematic" and args.size() > 2:
						block[1][{"$startrelative": "start", "$endrelative": "end", "$targetoffset": "offset"}[keyword]] = \
							Vector3(args[0].to_float(), args[1].to_float(), args[2].to_float())
				"$tracking":
					if block[0] == "$cinematic" and args.size() > 0: block[1].tracking = args[0].to_float()
				"$zoom":
					if block[0] == "$cinematic" and args.size() > 0:
						block[1].zoom = args[0].to_upper()
						block[1].zoom_value = args[1].to_float() if args.size() > 1 else 0.0
				"$sample":
					if block[0] == "$setsound": block[1].sample = " ".join(args)
				"$bindto":
					if block[0] == "$setsound" and args.size() > 0: block[1].object = args[0]
				"$looped":
					if block[0] == "$setsound": block[1].looped = true
				"$end":
					blocks.pop_back()
				"$position", "$motion", "$linkto", "$animation", "$expression", "$effect", "$sound", "$spinner", "$rendersleep", "$jibber":
					events.append({"time": time, "command": keyword, "target": str(block[1]) if block[0] in ["$actor", "$mobile"] else "",
						"args": Array(args)})
	# No own end offset: the camera keeps its start offset.
	for event: Dictionary in events:
		if event.has("shot") and event.shot.end.is_zero_approx():
			event.shot.end = event.shot.start
	subtitles.sort_custom(func(a, b): return float(a.time) < float(b.time))
	# Equal times keep the order of the file (sort_custom is not stable).
	for k: int in range(events.size()):
		events[k].order = k
	events.sort_custom(func(a, b): return a.time < b.time or (a.time == b.time and a.order < b.order))
	if length <= 0.0 and not subtitles.is_empty():
		var last: Dictionary = subtitles[subtitles.size() - 1]
		length = float(last.time) + float(last.duration)
	return {"ok": true, "error": "", "name": name, "story": story, "length": length,
		"subtitles": subtitles.size(), "staged": counts.has("$cinematic")}


# The subtitle visible at a given time, or {} between lines.
func subtitle_at(seconds: float) -> Dictionary:
	for entry: Dictionary in subtitles:
		if seconds >= float(entry.time) and seconds < float(entry.time) + float(entry.duration):
			return entry
	return {}


# Index of the first subtitle starting after `seconds`, -1 if none.
func next_index_after(seconds: float) -> int:
	for index: int in range(subtitles.size()):
		if float(subtitles[index].time) > seconds + 0.001:
			return index
	return -1
