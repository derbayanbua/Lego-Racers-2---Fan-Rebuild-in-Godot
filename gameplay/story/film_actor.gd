# One figure of a story film: original skinned body, head on the neck bone,
# torso, legs and face textures of the character, original animations.
#
# Rules (original film player): script animations run for their duration and
# speed, then the actor's own idle animation comes back; changes cross-fade in
# 0.4 s; $motion moves the actor along a spline by the root velocity stored
# with the running animation; TALK alternates the closed mouth with an open one.
# [A] marks choices of the rebuild.
extends Node3D

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const WorldScenery = preload("res://worlds/world_scenery.gd")
const FACES := ["HAPPY1", "HAPPY2", "SAD1", "SAD2", "ANGRY1", "ANGRY2", "SURPRISED1", "SURPRISED2"]
const BLEND: float = 0.4
# Figure numbers of the world data (cMiniFig) -> texture and head name.
const KINDS := {2: "POSTMAN", 3: "FIREMAN", 4: "POLICEMAN", 5: "DOCTOR", 6: "NURSE", 7: "FISHERMAN", 8: "WORKMAN1",
	9: "WORKMAN2", 10: "WORKMAN3", 11: "LIGHTHOUSE KEEPER", 12: "JAN", 13: "GILLIAN", 14: "SUZIE", 15: "STEVE",
	16: "GENERIC MALE1", 17: "GENERIC MALE2", 18: "GENERIC MALE3", 19: "GENERIC FEMALE1", 20: "GENERIC FEMALE2",
	21: "GENERIC FEMALE3", 22: "COASTGUARD", 23: "BB", 24: "DOC", 25: "FOREMAN", 26: "ESKIMO1", 27: "ESKIMO2",
	28: "ROSS", 29: "CRYSTAL", 30: "ARCTIC DOC", 31: "COSMO", 32: "SPARKY", 33: "SLYBOOTS", 34: "ACHU",
	35: "TRIBESMAN1", 36: "TRIBESMAN2", 37: "ALEXIS SANISTER", 38: "MIKE", 40: "JOHNNY THUNDER", 41: "PIPPIN",
	42: "ALTAIR", 43: "ANTARES", 46: "SCIENTIST", 47: "VEGA", 52: "WARRIOR"}
# Actors the game itself provides; the player wears his own figure
# (shared/player_figure.gd). [A] the first mech is the blue one.
const NAMED := {"PLAYER": "PLAYER", "SPARKY": "SPARKY", "ROCKET_RACER": "ROCKET RACER", "SANISTER": "SAM SANISTER",
	"BOSS_ALIEN": "RIGEL", "BERG": "theberg", "BOSS_MECH": "bluemech", "TROPHY": "trophy"}
const RAMAS := ["WARRIOR", "LIGHTOR", "HALLOWEEN", "XMAS1", "XMAS2", "BEIGE RACER", "GREEN RACER"]
const ALIENS := ["CASSIOPEIA", "ALTAIR", "ANTARES", "SCIENTIST", "VEGA", "RIGEL"]
# Shared faces as in FACES.TXT.
const FACE_NAMES := {"DOCTOR": "GENERIC MALE", "NURSE": "GENERIC FEMALE", "GENERIC MALE1": "GENERIC MALE",
	"GENERIC MALE2": "GENERIC MALE", "GENERIC MALE3": "GENERIC MALE", "GENERIC FEMALE1": "GENERIC FEMALE",
	"GENERIC FEMALE2": "GENERIC FEMALE", "GENERIC FEMALE3": "GENERIC FEMALE"}

static var _bodies: Dictionary = {} # file -> {scene, velocity}
static var _files: Dictionary = {}  # original texture path -> png path
static var _textures: Dictionary = {}

var actor_name: String = ""
var idle: String = ""
var player: AnimationPlayer
var velocity: Dictionary = {} # animation -> {fps, z[]}
var radius: float = 1.0
var face: int = 0
var path = null           # film_spline.gd while $motion runs
var path_distance: float = 0.0
var link: Dictionary = {} # {node, offset}
var problems: Array[String] = []

var _body_parts: Dictionary = {} # {mesh, file, folder, bone} of a body that wears clothes
var _neck: BoneAttachment3D
var _face_material: ShaderMaterial
var _faces: Array = []
var _left: float = -1.0       # rest of a script animation, < 0 = idle runs
var _expression_left: float = -1.0
var _talk: Array = []         # [closed, [open faces]] while talking
var _talk_left: float = 0.0
var _rng := RandomNumberGenerator.new()


# look: name from KINDS / NAMED, or a file of skinned-models-v1.
# clothes: see dress(; without them everything is named after the look.
func build(actor: String, look: String, idle_name: String, clothes: Array = []) -> bool:
	actor_name = actor
	_rng.seed = hash(actor)
	var file: String = look
	var folder: String = ""
	var bone: String = ""
	if look == look.to_upper():
		file = "alien_body" if ALIENS.has(look) else "rama_body" if RAMAS.has(look) else "minifig_body"
		folder = {"alien_body": "ALIENS/ALIEN BODIES/TEXTURES/", "rama_body": "RAMAS/RAMA BODIES/TEXTURES/"}.get(file, "CHARACTERS/BODIES/TEXTURES/")
		bone = {"alien_body": "bone_4", "rama_body": "bone_3"}.get(file, "bone_13")
	var body: Dictionary = _body(file)
	if body.is_empty():
		problems.append("body " + file)
		return false
	var model: Node3D = body.scene.duplicate()
	add_child(model)
	velocity = body.velocity
	player = model.find_children("*", "AnimationPlayer", true, false)[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var mesh: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
	radius = mesh.mesh.get_aabb().size.length() * 0.5
	if not bone.is_empty():
		_body_parts = {"mesh": mesh, "file": file, "folder": folder, "bone": bone}
		dress(clothes if not clothes.is_empty() else [look.replace(" ", "_"), FACE_NAMES.get(look, look), look, look])
	idle = idle_name.to_lower()
	if not player.has_animation(idle):
		idle = "idle_loop" if player.has_animation("idle_loop") else player.get_animation_list()[0]
	player.play(idle)
	return true


# clothes: [head model, face, torso, legs]; may change while the figure moves.
func dress(clothes: Array) -> void:
	_skin(_body_parts.mesh, 0, "GAME DATA/%s%s TORSO.MIP" % [_body_parts.folder, clothes[2]])
	if _body_parts.file == "minifig_body":
		_skin(_body_parts.mesh, 1, "GAME DATA/%s%s LEGS.MIP" % [_body_parts.folder, clothes[3]])
	_add_head(_body_parts.file, clothes[0], clothes[1])


func _skin(mesh: MeshInstance3D, surface: int, source: String) -> void:
	var picture: Texture2D = texture(source)
	if picture == null or surface >= mesh.mesh.get_surface_count():
		problems.append(source)
		return
	var material: ShaderMaterial = mesh.mesh.surface_get_material(surface).duplicate()
	material.set_shader_parameter("picture", picture)
	mesh.set_surface_override_material(surface, material)


func _add_head(file: String, head_name: String, face_name: String) -> void:
	var skeleton: Skeleton3D = find_children("*", "Skeleton3D", true, false)[0]
	var head_file: String = {"alien_body": "ALIENS/ALIEN_HEADS/MODELS/%s_HEAD", "rama_body": "RAMAS/RAMA_HEADS/MODELS/%s_HEAD"} \
		.get(file, "CHARACTERS/HEADS/MODELS/%s") % head_name
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var head: Node3D = WorldScenery._load(str(models.get("root", "")) + "models/GAME_DATA/" + head_file + ".gltf")
	if head == null or skeleton.find_bone(_body_parts.bone) < 0:
		problems.append("head " + head_file)
		return
	if _neck != null:
		_neck.free()
	_neck = BoneAttachment3D.new()
	skeleton.add_child(_neck)
	_neck.bone_name = _body_parts.bone
	# The neck bone points along its x axis, the head model along y; head
	# models look the other way than the bodies.
	head.basis = Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1))
	_neck.add_child(head)
	_face_material = null
	_faces = FACES.map(func(n): return texture("GAME DATA/CHARACTERS/HEADS/TEXTURES/%s %s FACE.MIP" % [face_name, n]))
	for mesh: MeshInstance3D in head.find_children("*", "MeshInstance3D", true, false) + ([head] if head is MeshInstance3D else []):
		for s: int in range(mesh.mesh.get_surface_count()):
			var material: Material = mesh.mesh.surface_get_material(s)
			if material is ShaderMaterial and material.resource_name.to_lower().contains(" face.tga"):
				_face_material = material.duplicate()
				mesh.set_surface_override_material(s, _face_material)
	if file == "minifig_body" and (_face_material == null or _faces[0] == null):
		problems.append("face " + face_name)
	show_face(face)


# Faces a character does not have show the first one.
func show_face(index: int) -> void:
	face = index
	if _face_material != null and not _faces.is_empty():
		_face_material.set_shader_parameter("picture", _faces[index] if _faces[index] != null else _faces[0])


func animate(animation: String, seconds: float, speed: float) -> void:
	var key: String = animation.to_lower()
	if not player.has_animation(key):
		problems.append("animation %s of %s" % [animation, actor_name])
		return
	speed = speed if speed > 0.0 else 1.0
	_left = seconds if seconds > 0.0 else maxf(player.get_animation(key).length / speed - BLEND, 0.0)
	player.play(key, BLEND, speed)
	if player.current_animation_position > 0.0:
		player.seek(0.0)


func express(expression: String, seconds: float) -> void:
	_expression_left = seconds
	_talk = {"TALK": [0, [1, 6]], "TALK_SAD": [2, [3]]}.get(expression.to_upper(), [])
	if _talk.is_empty():
		show_face(maxi(FACES.find(expression.to_upper()), 0))
	else:
		_talk_left = 0.0
		show_face(_talk[0])


func place(at: Transform3D) -> void:
	path = null
	link = {}
	transform = at
	visible = true


func follow(spline) -> void:
	link = {}
	path = spline
	path_distance = 0.0
	visible = true
	transform = path.pose(0.0)


func walk_speed() -> float:
	var v: Dictionary = velocity.get(player.current_animation, {})
	if v.is_empty():
		return 0.0
	return v.z[mini(int(player.current_animation_position * v.fps), v.z.size() - 1)] * player.get_playing_speed()


func advance(delta: float) -> void:
	if player == null:
		return
	if _left >= 0.0:
		_left -= delta
		if _left < 0.0:
			player.play(idle, BLEND)
	if path != null:
		path_distance += walk_speed() * delta
		transform = path.pose(path_distance)
	elif not link.is_empty():
		transform = link.node.transform * Transform3D(Basis.IDENTITY, link.offset)
	player.advance(delta)
	if _expression_left >= 0.0:
		_expression_left -= delta
		if _expression_left < 0.0:
			_talk = []
			show_face(0)
	if not _talk.is_empty():
		_talk_left -= delta
		if _talk_left <= 0.0:
			var open: bool = face == _talk[0]
			show_face(_talk[1][_rng.randi() % _talk[1].size()] if open else _talk[0])
			_talk_left = _rng.randf() * 0.2 + (0.1 if open else 0.05)


static func _body(file: String) -> Dictionary:
	if _bodies.has(file):
		return _bodies[file]
	var bundle: Dictionary = WorldCache._resolve_bundle("skinned-models-v1")
	var state := GLTFState.new()
	var scene: Node3D = LH.load_gltf(str(bundle.root) + file + ".gltf", state) if bundle.get("ok", false) else null
	if scene == null:
		return {}
	var speeds := {}
	for entry: Dictionary in state.json.get("animations", []):
		var extras: Dictionary = entry.get("extras", {})
		if extras.has("root_velocity"):
			speeds[str(entry.name)] = {"fps": float(extras.fps), "z": extras.root_velocity.map(func(v): return float(v[2]))}
	for animations: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
		for key: String in animations.get_animation_list():
			animations.get_animation(key).loop_mode = Animation.LOOP_LINEAR
	_bodies[file] = {"scene": scene, "velocity": speeds}
	return _bodies[file]


# The loaded bodies stay for the next film of the row; the last one frees them.
# The list of files stays, reading it takes long.
static func release() -> void:
	for body: Dictionary in _bodies.values():
		if body.scene != null:
			body.scene.free()
	_bodies.clear()
	_textures.clear()


# Texture of the figures from original-textures-upscaled-v1.
static func texture(source: String) -> Texture2D:
	if _files.is_empty():
		var bundle: Dictionary = WorldCache._resolve_bundle("original-textures-upscaled-v1")
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.get("manifest_path", ""))))
		for entry: Dictionary in data.entries if data is Dictionary else []:
			var name: String = str(entry.source.path)
			if name.contains("/BODIES/") or name.contains("/HEADS/") or name.contains(" BODIES/") or name.contains("SPEECH_BUBBLE"):
				for level: Dictionary in entry.get("levels", []):
					if int(level.get("level", -1)) == 0:
						_files[name] = str(bundle.root) + str(level.png.file)
	if not _files.has(source):
		return null
	if not _textures.has(source):
		var image := Image.new()
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(_files[source])) != OK:
			return null
		image.generate_mipmaps()
		_textures[source] = ImageTexture.create_from_image(image)
	return _textures[source]