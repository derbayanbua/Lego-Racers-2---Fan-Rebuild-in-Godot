extends RefCounted
# Real I/F/O input through the existing fixture; no new pickup placement/rules.
var checks: int = 0
var failures: Array[String] = []
func _check(ok: bool, label: String) -> void:
 checks += 1
 if not ok:
  failures.append(label)
  push_error(label)
func _press(tree: SceneTree, key: Key, preview: Node = null) -> void:
 var event: InputEventKey = InputEventKey.new()
 event.keycode = key
 event.physical_keycode = key
 event.pressed = true
 Input.parse_input_event(event)
 Input.flush_buffered_events()
 for frame in range(3): await tree.physics_frame
 if preview != null:
  var controls: Dictionary = preview.item_runtime.snapshot().actors["local-preview"].source_controls
  _check(controls.player_kind_68 == 1 and (int(controls.primary_b0) & 0x800) != 0 and controls.alternate_c4 == 0,"explicit Rebuild F mapping reaches actual source primary packet while held")
 event = InputEventKey.new()
 event.keycode = key
 event.physical_keycode = key
 Input.parse_input_event(event)
 Input.flush_buffered_events()
 for frame in range(3): await tree.physics_frame
func run(preview: Node, tree: SceneTree) -> Dictionary:
 var start: Dictionary = preview.source_track2_view.source_start_report
 _check(start.get("ok",false) and start.get("source_record_offset",0) == 72032 and start.get("slot",0) == 1,"normal Track2 start consumes original RaceStartPos slot1 under explicit Rebuild grid policy")
 if start.get("ok",false):
  _check(preview.source_track2_start_transform.origin.is_equal_approx(start.source_position),"actual reset/start transform retains original XYZ without terrain snapping")
  _check(preview.source_track2_start_transform.basis.is_equal_approx(Basis(start.source_quaternion.normalized())),"actual reset/start transform retains source quaternion under Godot basis projection")
  await _press(tree,KEY_R)
  _check(Vector2(preview.vehicle.global_position.x,preview.vehicle.global_position.z).distance_to(Vector2(start.source_position.x,start.source_position.z)) < 0.01,"real R resets actual vehicle XZ to original grid pose")
  _check(preview.vehicle.global_basis.is_equal_approx(Basis(start.source_quaternion.normalized())),"real R restores actual vehicle source orientation")
 var ambient: Dictionary = preview.source_ambient_report
 _check(ambient.get("ok",false) and ambient.get("source_record_offset",-1) == 142652,"Track2 selects the source ambient record through named layer masks")
 _check(preview.preview_environment.ambient_light_color.is_equal_approx(Color(220.0/255.0,129.0/255.0,181.0/255.0)),"selected original RGB reaches actual Environment without interpreting alpha as disabled light")
 var directional: Node = preview.source_track2_view
 _check(directional.source_directional_report.get("ok",false) and directional.source_directional_lights.size() == 2,"Track2 named masks load two original enabled directional objects")
 if directional.source_directional_lights.size() == 2:
  var records: Array = directional.source_directional_report.lights
  for index: int in range(2):
   var light: DirectionalLight3D = directional.source_directional_lights[index]
   _check(light.visible and light.light_color.is_equal_approx(records[index].source_diffuse) and (-light.global_basis.z).is_equal_approx(records[index].source_direction),"source directional RGB and ray reach actual node under explicit identity projection")
 var hazard: Dictionary = preview.source_hazard_report
 _check(hazard.get("ok",false) and hazard.get("hazards",[]).size() == 8,"Track2 activates seven source boxes and one source sphere")
 if hazard.get("ok",false) and not hazard.hazards.is_empty():
  # Synthetic relocation tests the shared production query/feedback, not original respawn.
  var saved_position: Vector3 = preview.vehicle.global_position
  _check(preview.source_hazard_recovery_profile.get("ok",false),"initial Source controller recovery profile configures from explicit Rebuild spawn")
  var recovery_before: int = preview.source_hazard_recovery_count
  preview.vehicle.reset_motion(hazard.hazards[0].center,0.0)
  preview.vehicle.velocity = Vector3(3.0,4.0,5.0)
  preview._update_source_hazard_contact()
  preview._process(0.0)
  _check(preview.source_hazard_contact.get("hit",false) and preview.hud.text.contains("Original-Gefahrenkontakt:"),"actual preview position reaches source hazard predicate and HUD")
  _check(preview.source_hazard_recovery_count == recovery_before + 1 and preview.source_hazard_last_recovery.get("accepted",false),"source hazard requests exactly one closed initial-anchor recovery")
  _check(preview.vehicle.global_position.is_equal_approx(preview.source_hazard_last_recovery.get("source_position",Vector3.INF)) and not preview.source_hazard_query.query_source_point(preview.vehicle.global_position).get("hit",true),"source recovery pose reaches actual vehicle outside hazard")
  _check(preview.vehicle.velocity == Vector3(3.0,4.0,5.0),"hazard pose setter preserves velocity rather than inventing a reset")
  preview.vehicle.reset_motion(Vector3(0.0,100000.0,0.0),0.0)
  preview._update_source_hazard_contact()
  _check(not preview.source_hazard_contact.get("hit",true),"leaving source hazards clears current contact without another recovery")
  preview.vehicle.reset_motion(saved_position,0.0)
  preview._update_source_hazard_contact()
 var previous_factor: float = preview.vehicle.rebuild_tuning.source_delta_factor
 preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
 await _press(tree,KEY_F3)
 var runtime: RefCounted = preview.item_runtime
 _check(preview.native_item_mode and preview.native_item_type == 6,"handoff starts actual F3 source fixture")
 preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
 preview.vehicle.set_race_frozen(true)
 await _press(tree,KEY_I)
 await _press(tree,KEY_F,preview)
 await _press(tree,KEY_F)
 var old_token: int = runtime.snapshot().hands["local-preview"].instance_token
 preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
 for frame in range(80):
  await tree.physics_frame
  if runtime.snapshot().instances.get(old_token,{}).get("pool_state_184",0) == 4:
   break
 preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
 var state: Dictionary = runtime.snapshot()
 _check(state.instances.has(old_token) and not state.hands.has("local-preview") and state.pool.claim_count == 1,"state4 clears source hand while retaining background and physical pool slot")
 preview._process(0.0)
 _check(preview.hud.text.contains("Hand: frei") and preview.hud.text.contains("weiterlaufend: 1"),"HUD distinguishes free hand from retained background slot")
 var background_origin: Vector3 = state.instances[old_token].origin
 # Explicit fixture relocation checks owner/world-center separation, not original driving.
 preview.vehicle.rebuild_tuning.source_delta_factor = 1.0
 preview.vehicle.reset_motion(preview.item_fixture_pickup + Vector3(12.0,0.0,0.0),0.0)
 for frame in range(6): await tree.physics_frame
 state = runtime.snapshot()
 _check(state.instances[old_token].origin.is_equal_approx(background_origin),"released background center stays fixed when its source owner moves away")
 _check(state.actors["local-preview"].position.distance_to(background_origin) > 10.0,"preview actually updates the displaced owner independently of the old item center")
 preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
 for frame in range(3): await tree.physics_frame
 preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
 await _press(tree,KEY_I)
 state = runtime.snapshot()
 _check(state.hands.has("local-preview") and state.instances.size() == 2 and state.pool.claim_count == 2,"real I acquires a second same-owner item while old radius remains active")
 if not state.hands.has("local-preview"):
  preview._clear_item_fixture("exit")
  preview.vehicle.rebuild_tuning.source_delta_factor = previous_factor
  return {"checks":checks,"failures":failures}
 var new_token: int = state.hands["local-preview"].instance_token
 _check(new_token != old_token and state.instances[new_token].pool_index != state.instances[old_token].pool_index,"same-owner instances retain distinct authoritative tokens and pool slots")
 await _press(tree,KEY_F)
 await _press(tree,KEY_F)
 state = runtime.snapshot()
 _check(state.instances[new_token].pool_state_184 == 5 and state.instances[old_token].pool_state_184 == 4,"real F arms new hand without replacing old background lifecycle")
 var audio: Node = preview.native_item_audio_monitor
 var old_charge: AudioStreamPlayer = audio.get_player("local-preview","254",old_token)
 var new_charge: AudioStreamPlayer = audio.get_player("local-preview","254",new_token)
 _check(is_instance_valid(old_charge) and is_instance_valid(new_charge) and old_charge != new_charge and new_charge.playing,"same-owner pooled sound handles use independent actual players")
 await _press(tree,KEY_O)
 state = runtime.snapshot()
 _check(not state.instances.has(new_token) and state.instances.has(old_token) and state.pool.claim_count == 1,"real O releases the hand instance and preserves its owner's background")
 _check(not new_charge.playing,"host cancel stops the released instance audio")
 preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
 for frame in range(360):
  await tree.physics_frame
  if runtime.snapshot().instances.is_empty(): break
 state = runtime.snapshot()
 _check(state.instances.is_empty() and state.pool.claim_count == 0,"normal preview physics continues ticking the unheld background until specific expiry")
 preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
 await _press(tree,KEY_F3)
 _check(runtime.snapshot().closed and audio.snapshot().playing == 0,"fixture exit releases all instances and their sound players")
 await _press(tree,KEY_F3)
 preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
 var shift: InputEventKey = InputEventKey.new()
 shift.keycode = KEY_SHIFT
 shift.physical_keycode = KEY_SHIFT
 shift.pressed = true
 Input.parse_input_event(shift)
 Input.flush_buffered_events()
 await _press(tree,KEY_I)
 shift = InputEventKey.new()
 shift.keycode = KEY_SHIFT
 shift.physical_keycode = KEY_SHIFT
 Input.parse_input_event(shift)
 Input.flush_buffered_events()
 state = preview.item_runtime.snapshot()
 _check(state.hands.has("local-preview") and state.hands["local-preview"].native_type == 2,"real Shift-I routes seeded source sampling through source weights into native broadcast acquisition")
 preview._process(0.0)
 _check(preview.hud.text.contains("SOURCE-ITEM TYP 2") and preview.hud.text.contains("Broadcasts:"),"HUD follows acquired weighted class rather than original fixture class")
 await _press(tree,KEY_F)
 await _press(tree,KEY_F)
 state = preview.item_runtime.snapshot()
 _check(state.hands.has("local-preview") and state.hands["local-preview"].pool_state_184 == 5,"weighted acquisition uses actual ready/fire lifecycle")
 await _press(tree,KEY_O)
 _check(preview.item_runtime.snapshot().instances.is_empty(),"weighted native claim releases through normal O input")
 _check(preview.item_runtime.snapshot().rng.draw_count == 1,"sampled acquisition consumes exactly one draw in its isolated source stream")
 shift = InputEventKey.new()
 shift.keycode = KEY_SHIFT
 shift.physical_keycode = KEY_SHIFT
 shift.pressed = true
 Input.parse_input_event(shift)
 Input.flush_buffered_events()
 await _press(tree,KEY_I)
 shift = InputEventKey.new()
 shift.keycode = KEY_SHIFT
 shift.physical_keycode = KEY_SHIFT
 Input.parse_input_event(shift)
 Input.flush_buffered_events()
 state = preview.item_runtime.snapshot()
 _check(state.instances.is_empty() and state.pool.claim_count == 0 and state.rng.draw_count == 2,"second source draw selects unsupported class without fallback claim or extra draws")
 _check(preview.item_feedback.contains("Typ 3") and preview.item_feedback.contains("unsupported_native_class"),"unsupported sampled class is reported instead of inventing a weapon")
 await _press(tree,KEY_F3)
 preview.vehicle.rebuild_tuning.source_delta_factor = previous_factor
 return {"checks":checks,"failures":failures}
