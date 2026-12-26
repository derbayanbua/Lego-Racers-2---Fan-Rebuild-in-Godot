# Effects placed by the world records: all are built, and some decoded rules
# (cover by gateways, thunder, bricks and fireworks by the saved game, rocks).
# Runs without a race; the shaders themselves show only in world_effects_shot.gd.
extends SceneTree

const Effects = preload("res://worlds/world_effects.gd")
const GameProgress = preload("res://progression/game_progress.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const STEP: float = 1.001 / 30.0
const WORLDS := ["sandy", "arctic", "dino", "mars", "carcraze"]
const COUNTS := {
	"sandy": {"cSkyBox": 7, "cFireWork": 4, "cSteamPoint": 2, "cSunFlare": 6, "cWorldRain": 1},
	"arctic": {"cSkyBox": 9, "cAwardDisplay": 8, "cClouds": 1, "cSunFlare": 1, "cWorldSnow": 3},
	"dino": {"cSkyBox": 2, "cAwardDisplay": 8, "cBoulderSpitter": 2, "cSunFlare": 1, "cWorldRain": 1},
	"mars": {"cSkyBox": 9, "cAwardDisplay": 8, "cClouds": 4, "cSunFlare": 4, "cSteamPoint": 4, "cBoulderSpitter": 2, "cShootingStars": 1},
	"carcraze": {"cSkyBox": 1, "cAwardDisplay": 8, "cFlareCircle": 2, "cSteamPoint": 5, "cLightning": 11},
}


class FakeRace extends Node:
	var players: Array = []
	var world: int = 0
	var source_gravity: float = 25.0
	var mobiles = null
	var sounds = self
	var region = self
	var heard: Array = []
	var _race_config: Dictionary = {}

	func _world_number() -> int:
		return world

	func height_at(_x: float, _z: float) -> float:
		return -1000.0

	func play(file: String, _at: Vector3, _volume: float = 1.0) -> void:
		heard.append(file)

	func announce(file: String, _volume: float = 1.0) -> void:
		heard.append(file)

	func _stream(file: String, _loop: bool) -> AudioStreamWAV:
		heard.append(file)
		return null

	func player_for(_stream_: AudioStreamWAV, _near: float, _far: float) -> AudioStreamPlayer3D:
		return null


var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	_rules()
	for i: int in range(WORLDS.size()):
		await _world(i)
	print("WORLD_EFFECTS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _rules() -> void:
	var progress = GameProgress.new()
	progress.tracks_done = 1 << (1 * 4 + 2) # Arctic, third track
	progress.bonus_items = 1 << (1 * 3 + 1)
	progress.bosses = {1: true}
	_check(range(8).map(func(i: int) -> bool: return Effects.award_won(progress, 1, i)) == [false, false, true, false, false, true, false, true], "bricks: tracks, hidden bricks, champion")
	progress.tracks_done = 0xFFFFF
	progress.bonus_items = 0x7FFF
	_check(not Effects.fireworks_due(progress), "35 bricks alone bring no fireworks")
	progress.xalax_boss = true
	_check(Effects.fireworks_due(progress), "35 bricks and Xalax beaten: fireworks")
	_check(is_equal_approx(Effects.steam_light(0.1), 0.5) and is_equal_approx(Effects.steam_light(0.5), 1.0) and is_equal_approx(Effects.steam_light(0.8), 0.5), "steam comes and goes")


func _world(number: int) -> void:
	var world: String = WORLDS[number]
	var data = JSON.parse_string(FileAccess.get_file_as_string(str(WorldCache._resolve_bundle("world-objects-v1/" + world).get("root", "")) + "records.json"))
	var race := FakeRace.new()
	race.world = number
	root.add_child(race)
	var camera := Camera3D.new()
	race.add_child(camera)
	camera.position = Vector3(0, 300, 0)
	var fx = Effects.new()
	race.add_child(fx)
	fx.build(data.records if data is Dictionary else [], null, race)
	fx.set_process(false)
	for kind: String in COUNTS[world]:
		_check(int(fx.built.get(kind, 0)) == int(COUNTS[world][kind]), "%s: %s %s" % [world, kind, str(fx.built.get(kind, 0))])
	_check(fx._sky_box != null, "%s: sky" % world)
	await process_frame
	race.players = [{"human": true, "camera": camera, "vehicle": null}, {"human": false, "camera": null, "vehicle": null}]
	for i: int in range(240):
		fx._process(STEP)
	_check(fx.views.size() == 1 and fx.views[0].area == "" and fx.views[0].strength == 1.0, "%s: one view in the open" % world)
	if world in ["sandy", "dino"]:
		_check(race.heard.any(func(file: String) -> bool: return file.begins_with("COMMON/WEATHER/THUND")), "%s: thunder after 7 s" % world)
	if world in ["sandy", "arctic"]:
		_cover(fx, world)
	if world == "sandy":
		_check(fx.steam.size() == 2 and fx.steam.values().all(func(part: Dictionary) -> bool: return not part.on), "sandy: rocket steam waits")
		_fireworks(fx, race)
	if world in ["dino", "mars"]:
		var spitters: Array = fx._parts.filter(func(part: Dictionary) -> bool: return part.has("rocks"))
		_check(spitters.all(func(part: Dictionary) -> bool: return not part.rocks.is_empty()), "%s: first rock at once" % world)
	if world == "mars":
		var clouds: Array = fx._parts.filter(func(part: Dictionary) -> bool: return part.has("clouds"))
		_check(clouds.size() == 8 and clouds.all(func(part: Dictionary) -> bool: return part.clouds.size() == 30), "mars: 60 clouds in two pictures")
	if world == "carcraze":
		var progress = GameProgress.new()
		progress.tracks_done = 1 << 16
		fx.show_progress(progress)
		_check(fx._awards.filter(func(award: Dictionary) -> bool: return award.won).size() == 1, "carcraze: one golden brick")
	race.free()


# Through a gateway to its front side leads in, back out.
func _cover(fx, world: String) -> void:
	var gate: Dictionary = fx._gates.filter(func(g: Dictionary) -> bool: return g.kind != 1)[0]
	var view: Dictionary = {"area": ""}
	fx._cover(view, gate.at - gate.normal, gate.at + gate.normal, false)
	_check(view.area == gate.area, "%s: cover behind the gateway" % world)
	fx._cover(view, gate.at + gate.normal, gate.at - gate.normal, false)
	_check(view.area == "", "%s: open again" % world)
	var beside: Vector3 = gate.side * (gate.half.x + 1.0)
	fx._cover(view, gate.at + beside - gate.normal, gate.at + beside + gate.normal, false)
	_check(view.area != gate.area, "%s: past the gateway changes nothing" % world)


func _fireworks(fx, race: FakeRace) -> void:
	var rocket: Dictionary = fx._parts.filter(func(part: Dictionary) -> bool: return part.has("pool"))[0]
	race._race_config = {"explore": true}
	fx.show_progress(GameProgress.new())
	fx._process(STEP)
	_check(rocket.node == null, "sandy: no fireworks in a new game")
	var progress = GameProgress.new()
	progress.tracks_done = 0xFFFFF
	progress.bonus_items = 0x7FFF
	progress.xalax_boss = true
	fx.show_progress(progress)
	var highest: float = 0.0
	for i: int in range(900):
		fx._process(STEP)
		highest = maxf(highest, rocket.place.y - rocket.at.y)
		if rocket.state == 5:
			break
	print("FIREWORK state=%d height=%.1f" % [rocket.state, highest])
	_check(rocket.state == 5 and highest > 50.0 and rocket.pool.all(func(spark: Dictionary) -> bool: return spark.ball), "sandy: rocket bursts into a ball")
	_check(race.heard.has("FIREWORK/LAUNCH01") and race.heard.has("FIREWORK/BANG04"), "sandy: start and bang")
