# LAN game: finding each other, the lobby and the messages between the computers.
# Lives below the root, so it stays while the scenes change. The host computes
# the race (network/lan_race.gd), the others send their keys and show it.
# Rebuild design; the original's own network menu (0x15) offers the same modes.
# Every message is an array [kind, ...]; objects are never decoded.
# shortcut: one player per computer, count views per member to add splitscreen.
extends Node

const PlayerSettings = preload("res://shared/player_settings.gd")
const CustomCars = preload("res://progression/custom_cars.gd")
const LoadingScreen = preload("res://ui/loading_screen.gd")
const LeagueState = preload("res://progression/league_state.gd")

const NODE_NAME := "LanSession"
const MENU_SCENE := "res://ui/main_menu.tscn"
const MENU_RETURN_META: StringName = &"lr2_menu_return"
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const LEAGUE_META: StringName = &"lr2_league"
const PROTOCOL: int = 1 # raise it when a message changes
const PORT: int = 24610
const FIND_PORT: int = 24611
const QUESTION := "LR2LAN?"
const MAX_PLAYERS: int = 4
const GRID: int = 8
const LOADING_MS: int = 180000 # a world loads in one go, nobody answers meanwhile
const RACING_MS: int = 10000

signal changed # members or found hosts
signal lost(reason: String)

const MAX_MESSAGE: int = 262144 # bytes unpacked, larger ones are dropped
const SCENES := ["res://gameplay/original_track_race.tscn", "res://gameplay/world_track_race.tscn"]
const WORLDS := ["sandy", "arctic", "dino", "mars", "carcraze"]

var hosting: bool = false
var joined: bool = false
var in_race: bool = false
var members: Array = [] # {id, name, figure, car, here, loaded}, the host first; id 0 = left during the race
var me: int = 0
var found: Array = [] # {address, port, mark, name, players, busy, fits, age}
var race = null # network/lan_race.gd
var change_scenes: bool = true # tests change none
var why: String = "" # the connection ended, shown by the menu
var _peer: ENetMultiplayerPeer
var _finder: PacketPeerUDP
var _mark: int = randi() # tells hosts of the same name apart
var _ask_in: float = 0.0


static func current(tree: SceneTree) -> Node:
	return tree.root.get_node_or_null(NODE_NAME) if tree != null else null


static func open(tree: SceneTree) -> Node:
	var session: Node = current(tree)
	if session == null:
		session = new()
		session.name = NODE_NAME
		tree.root.add_child(session)
	return session


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


# ------------------------------------------------------------- open and join

func host(port: int = PORT) -> Error:
	close()
	_peer = ENetMultiplayerPeer.new()
	var made: Error = _peer.create_server(port, 8) # more than may play: they get an answer
	if made != OK:
		_peer = null
		return made
	hosting = true
	joined = true
	_peer.peer_disconnected.connect(_gone)
	_peer.peer_connected.connect(_keep_all)
	var own: Dictionary = own_profile()
	own.merge({"id": 1, "here": true})
	members = [own]
	me = 0
	_finder = PacketPeerUDP.new()
	if _finder.bind(FIND_PORT) != OK: # taken: joining by address still works
		_finder = null
	changed.emit()
	return OK


func join(address: String, port: int = PORT) -> Error:
	close()
	_peer = ENetMultiplayerPeer.new()
	var made: Error = _peer.create_client(address, port)
	if made != OK:
		_peer = null
		return made
	_peer.peer_connected.connect(func(id: int) -> void:
		_keep_all(id)
		send(id, ["hello", PROTOCOL, own_profile()]))
	return OK


# ENet holds back unreliable packets once answers get slow, which a slow or
# loading computer always looks like; 5000 and 2 are its own defaults.
func _keep_all(id: int) -> void:
	_peer.get_peer(id).throttle_configure(5000, 2, 0)


func search() -> void:
	close()
	found = []
	_finder = PacketPeerUDP.new()
	_finder.set_broadcast_enabled(true)
	if _finder.bind(0) != OK:
		_finder = null
	_ask_in = 0.0


# Ends everything but keeps the node.
func close() -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	if _finder != null:
		_finder.close()
		_finder = null
	hosting = false
	joined = false
	in_race = false
	members = []
	found = []
	me = 0


func leave() -> void:
	close()
	name = "Gone" # a new one may open in the same frame
	queue_free()


func own_profile() -> Dictionary:
	var own: Dictionary = PlayerSettings.of(0)
	return {"name": own.name, "figure": own.figure.duplicate(), "car": CustomCars.new().selected_car(1)}


# What came over the net, reduced to what a race needs.
static func clean_profile(raw: Variant, index: int) -> Dictionary:
	var out := {"name": PlayerSettings.clean_name("", index), "figure": PlayerSettings.DEFAULT_FIGURES[index % 4].duplicate(), "car": {}}
	if not raw is Dictionary:
		return out
	if raw.get("name") is String:
		out.name = PlayerSettings.clean_name(raw.name, index)
	var figure: Variant = raw.get("figure")
	if figure is Array and figure.size() == 4 and figure.all(func(v): return v is int and v >= 0 and v < 8):
		out.figure = figure.duplicate()
	var car: Variant = raw.get("car")
	if car is Dictionary and _number(car.get("chassis_id")) and car.get("bricks") is Array and car.bricks.size() < CustomCars.CCD_MAX_RECORDS:
		var clean: Dictionary = CustomCars.new_car(str(car.get("name", "Auto")).left(40), int(car.chassis_id))
		for brick: Variant in car.bricks:
			if not brick is Dictionary or not _number(brick.get("id")) or not brick.get("position") is Array or brick.position.size() != 3 \
					or not brick.position.all(func(v): return _number(v) and absf(v) < 100.0):
				return out
			clean.bricks.append({"id": int(brick.id), "position": brick.position.map(func(v): return float(v)),
				"field16": posmod(int(brick.get("field16", 0)) if _number(brick.get("field16", 0)) else 0, 4)})
		if car.get("upgrades") is Dictionary:
			clean.upgrades = {}
			for part: String in ["engine", "tyres", "shield"]:
				if _number(car.upgrades.get(part)):
					clean.upgrades[part] = clampi(int(car.upgrades[part]), 0, 5)
		out.car = clean
	return out


# The race the host wants, reduced to what a race over the network may be; {} = nothing usable.
static func clean_config(raw: Dictionary) -> Dictionary:
	if not raw.get("lan") is Array or raw.lan.size() < 2 or raw.lan.size() > MAX_PLAYERS or not WORLDS.has(raw.get("world", "sandy")):
		return {}
	var out: Dictionary = {"lan": [], "humans": raw.lan.size()}
	for i: int in range(raw.lan.size()):
		out.lan.append(clean_profile(raw.lan[i], i))
	for key: String in ["ai", "track", "laps"]:
		if _number(raw.get(key)):
			out[key] = int(raw[key])
	out.ai = clampi(int(out.get("ai", 0)), 0, GRID - out.humans)
	out.track = clampi(int(out.get("track", 1)), 1, 5)
	out.laps = clampi(int(out.get("laps", 3)), 1, 99)
	if raw.has("world"):
		out.world = raw.world
	for key: String in ["league", "battle"]:
		if raw.get(key) == true:
			out[key] = true
	if raw.get("league_state") is Dictionary:
		out.league_state = raw.league_state
	return out


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)


# ------------------------------------------------------------------- messages

func send(id: int, message: Array, reliable: bool = true) -> void:
	if _peer == null or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_peer.set_target_peer(id)
	_peer.transfer_channel = 0
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	_peer.put_packet(pack(message))


# Four bytes of size, then the compressed message.
static func pack(message: Array) -> PackedByteArray:
	var plain: PackedByteArray = var_to_bytes(message)
	var out := PackedByteArray([0, 0, 0, 0])
	out.encode_u32(0, plain.size())
	out.append_array(plain.compress(FileAccess.COMPRESSION_ZSTD))
	return out


# Empty = not one of ours.
static func unpack(packet: PackedByteArray) -> Array:
	if packet.size() < 5:
		return []
	var size: int = packet.decode_u32(0)
	if size < 1 or size > MAX_MESSAGE:
		return []
	var plain: PackedByteArray = packet.slice(4).decompress(size, FileAccess.COMPRESSION_ZSTD)
	var message: Variant = bytes_to_var(plain) if plain.size() == size else null
	return message if message is Array and not message.is_empty() and message[0] is String else []


# To everybody else who takes part.
func tell(message: Array, reliable: bool = true) -> void:
	if not hosting:
		send(1, message, reliable)
		return
	for member: Dictionary in members:
		if member.id > 1:
			send(member.id, message, reliable)


func _process(delta: float) -> void:
	if _finder != null:
		_find(delta)
	if _peer == null:
		return
	_peer.poll()
	while _peer != null and _peer.get_available_packet_count() > 0:
		var from: int = _peer.get_packet_peer()
		var message: Array = unpack(_peer.get_packet())
		if not message.is_empty():
			_hear(from, message)
	if _peer != null and not hosting and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_end("Verbindung zum Gastgeber verloren." if joined else "Der Gastgeber antwortet nicht.")


func _hear(from: int, message: Array) -> void:
	if hosting:
		_hear_member(from, message)
		return
	if from != 1:
		return
	match message[0]:
		"no":
			_end(str(message[1]) if message.size() > 1 else "Abgelehnt.")
		"lobby":
			if message.size() == 3 and message[1] is Array and message[2] is int:
				var told: Array = []
				for i: int in range(mini(message[1].size(), MAX_PLAYERS)):
					var one: Variant = message[1][i]
					told.append({"id": 0, "name": PlayerSettings.clean_name(one.name if one is Dictionary and one.get("name") is String else "", i),
						"here": one is Dictionary and one.get("here") == true})
				if message[2] < 1 or message[2] >= told.size():
					return
				joined = true
				members = told
				me = message[2]
				changed.emit()
		"start":
			if message.size() == 4 and message[1] is String and message[2] is Dictionary and message[3] is int:
				var config: Dictionary = clean_config(message[2])
				if SCENES.has(message[1]) and not config.is_empty() and message[3] >= 1 and message[3] < config.humans:
					me = message[3]
					_enter(message[1], config)
		"to_lobby":
			_back_to_lobby()
		_:
			if race != null:
				race.hear(0, message)


func _hear_member(from: int, message: Array) -> void:
	var index: int = members.find_custom(func(m: Dictionary) -> bool: return m.id == from)
	if message[0] == "hello":
		if index >= 0:
			return
		var refusal: String = ""
		if message.size() != 3 or not message[1] is int or message[1] != PROTOCOL:
			refusal = "Der Gastgeber hat eine andere Spielversion."
		elif in_race:
			refusal = "Dort läuft gerade ein Rennen."
		elif members.size() >= MAX_PLAYERS:
			refusal = "Das Spiel ist voll."
		if not refusal.is_empty():
			send(from, ["no", refusal])
			return
		var member: Dictionary = clean_profile(message[2], members.size())
		member.merge({"id": from, "here": true})
		members.append(member)
		_tell_lobby()
		return
	if index < 0:
		return
	match message[0]:
		"loaded":
			members[index].loaded = true
		"here":
			if message.size() == 3 and message[1] is bool:
				members[index].merge(clean_profile(message[2], index), true)
				members[index].here = message[1]
				_tell_lobby()
		_:
			if race != null:
				race.hear(index, message)


func _tell_lobby() -> void:
	var short: Array = members.map(func(m: Dictionary) -> Dictionary: return {"name": m.name, "here": m.here})
	for i: int in range(1, members.size()):
		send(members[i].id, ["lobby", short, i])
	changed.emit()


# In the lobby (true) or in the car builder or a race (false).
func say_here(here: bool) -> void:
	if hosting:
		members[0].merge(own_profile(), true)
		members[0].here = here
		_tell_lobby()
	elif joined:
		send(1, ["here", here, own_profile()])


func _gone(id: int) -> void:
	var index: int = members.find_custom(func(m: Dictionary) -> bool: return m.id == id)
	if index < 0:
		return
	if in_race:
		members[index].id = 0 # the places in the race stay
		if race != null:
			race.left(index)
		return
	members.remove_at(index)
	_tell_lobby()


# The connection is over: the menu shows why, from a race the way leads there.
func _end(reason: String) -> void:
	var racing: bool = in_race
	close()
	why = reason
	if racing and change_scenes:
		get_tree().paused = false
		get_tree().root.set_meta(MENU_RETURN_META, {"screen": "lan"})
		get_tree().change_scene_to_file(MENU_SCENE)
	lost.emit(reason)


# The race could not be built here.
func failed(message: String) -> void:
	if hosting:
		to_lobby()
		why = message
	else:
		_end(message)


# -------------------------------------------------------------- finding hosts

func _find(delta: float) -> void:
	while _finder.get_available_packet_count() > 0:
		var packet: PackedByteArray = _finder.get_packet()
		var address: String = _finder.get_packet_ip()
		if hosting:
			if packet == QUESTION.to_utf8_buffer():
				_finder.set_dest_address(address, _finder.get_packet_port())
				_finder.put_packet(var_to_bytes([QUESTION, PROTOCOL, _peer.host.get_local_port(), members[0].name, members.size(), in_race, _mark]))
		elif packet.size() < 200:
			var answer: Variant = bytes_to_var(packet)
			if answer is Array and answer.size() == 7 and str(answer[0]) == QUESTION and answer[1] is int and answer[2] is int and answer[4] is int and answer[5] is bool and answer[6] is int:
				_note({"address": address, "port": answer[2], "name": str(answer[3]).left(PlayerSettings.MAX_NAME), "players": answer[4],
					"busy": answer[5] or answer[4] >= MAX_PLAYERS, "fits": answer[1] == PROTOCOL, "mark": answer[6], "age": 0.0})
	if hosting:
		return
	for entry: Dictionary in found:
		entry.age += delta
	if found.any(func(entry: Dictionary) -> bool: return entry.age > 4.0):
		found = found.filter(func(entry: Dictionary) -> bool: return entry.age <= 4.0)
		changed.emit()
	_ask_in -= delta
	if _ask_in <= 0.0:
		_ask_in = 1.0
		for address: String in askable(IP.get_local_addresses()):
			_finder.set_dest_address(address, FIND_PORT)
			_finder.put_packet(QUESTION.to_utf8_buffer())


# shortcut: takes home networks for /24, use the address entry in larger ones.
static func askable(own: PackedStringArray) -> Array:
	var out: Array = ["127.0.0.1", "255.255.255.255"]
	for address: String in own:
		var parts: PackedStringArray = address.split(".")
		if parts.size() == 4 and parts[0] != "127":
			var whole: String = "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
			if not out.has(whole):
				out.append(whole)
	return out


# The same host answers on several ways: one entry, on the first way.
func _note(entry: Dictionary) -> void:
	for old: Dictionary in found:
		if old.mark == entry.mark:
			old.age = 0.0
			if old.players != entry.players or old.busy != entry.busy:
				old.merge({"players": entry.players, "busy": entry.busy}, true)
				changed.emit()
			return
	found.append(entry)
	changed.emit()


# --------------------------------------------------------------------- racing

# Empty = everybody can start, else why not.
func why_not() -> String:
	if members.size() < 2:
		return "Es fehlt noch ein Mitspieler."
	for member: Dictionary in members:
		if not member.here:
			return "%s ist noch nicht bereit." % member.name
	return ""


# Host: the same race for everybody.
func start(scene: String, config: Dictionary) -> void:
	var league = get_tree().root.get_meta(LEAGUE_META, null) if bool(config.get("league", false)) else null
	for i: int in range(members.size() - 1, 0, -1):
		if members[i].id == 0:
			if league != null:
				league.drop(i)
			members.remove_at(i)
	if members.size() < 2: # the last one left before the next league race
		to_lobby()
		return
	config.humans = members.size()
	config.ai = clampi(int(config.get("ai", 0)), 0, GRID - members.size())
	config.lan = members.map(func(m: Dictionary) -> Dictionary: return {"name": m.name, "figure": m.figure, "car": m.car})
	if league != null:
		config.league_state = league.to_state()
	for member: Dictionary in members:
		member.loaded = false
	for i: int in range(1, members.size()):
		members[i].here = false
		send(members[i].id, ["start", scene, config, i])
	members[0].here = false
	_enter(scene, config)


func _enter(scene: String, config: Dictionary) -> void:
	in_race = true
	be_patient(LOADING_MS)
	if not hosting and config.get("league_state") is Dictionary:
		get_tree().root.set_meta(LEAGUE_META, LeagueState.from_state(config.league_state))
	if not change_scenes:
		return
	get_tree().paused = false
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	LoadingScreen.change(get_tree(), scene)


# How long the others may keep silent.
func be_patient(ms: int) -> void:
	if _peer == null or _peer.host == null:
		return
	for other: ENetPacketPeer in _peer.host.get_peers():
		if other.get_state() == ENetPacketPeer.STATE_CONNECTED:
			other.set_timeout(0, ms, ms)


# Host: the race is over for everybody.
func to_lobby() -> void:
	tell(["to_lobby"])
	_back_to_lobby()


func _back_to_lobby() -> void:
	in_race = false
	be_patient(RACING_MS)
	if hosting:
		members = members.filter(func(m: Dictionary) -> bool: return m.id != 0)
	if not change_scenes:
		return
	get_tree().paused = false
	get_tree().root.set_meta(MENU_RETURN_META, {"screen": "lan_lobby"})
	get_tree().change_scene_to_file(MENU_SCENE)
