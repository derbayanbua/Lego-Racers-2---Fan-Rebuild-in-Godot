class_name ProfileStore
extends RefCounted
# Versioned REBUILD JSON only. Never reads/writes the original save format.
# Synchronous authoritative-thread API; no concurrent writers or OS-race guarantee.
static var WORKSPACE: String = ProjectSettings.globalize_path("res://").replace("\\","/").trim_suffix("/")
const VERSION := 2
const TRACK2_SCOPE := "EXPLICIT_REBUILD_TRACK2_SINGLE_GRAPH_RETURN"
var _root: String = ""
var _root_abs: String = ""
var _temp_sequence: int = 0

func _init() -> void:
 configure()

func configure(root: Variant = "res://work/profiles") -> Dictionary:
 if typeof(root) != TYPE_STRING or not root.begins_with("res://work/") or root.contains("\\"):
  return _failure("root must be res://work/ inside this project","invalid_path")
 var relative: String = root.trim_prefix("res://").trim_suffix("/")
 for component in relative.split("/"):
  if not _safe_id(component):
   return _failure("unsafe directory component","invalid_path")
 var project: String = ProjectSettings.globalize_path("res://").replace("\\","/").trim_suffix("/")
 var absolute: String = ProjectSettings.globalize_path("res://" + relative).replace("\\","/").simplify_path()
 if not absolute.to_lower().begins_with(WORKSPACE.to_lower() + "/work/"):
  return _failure("directory escapes workspace work folder","invalid_path")
 var link_error: String = _link_error(absolute)
 if not link_error.is_empty(): return _failure(link_error,"unsafe_link")
 _root = "res://" + relative
 _root_abs = absolute
 return {"valid":true,"error":"","path":_root,"link_guard":"DirAccess.is_link best effort; not OS race protection"}

func default_profile(id: Variant) -> Dictionary:
 if not _safe_id(id): return _failure("invalid profile ID","invalid_profile_id")
 return {"valid":true,"error":"","profile":{"schema_version":VERSION,"profile_id":id,"name":id,"settings":{"master_volume":1.0,"music_volume":1.0,"sfx_volume":1.0},"courses":{},"objectives":{}}}

func load_profile(id: Variant) -> Dictionary:
 var path_result: Dictionary = _path(id)
 if not path_result.valid: return path_result
 var path: String = path_result.path
 if not FileAccess.file_exists(path):
  var backup: String = path + ".bak"
  var backup_link: String = _link_error(backup)
  if not backup_link.is_empty(): return _failure(backup_link,"unsafe_link")
  if FileAccess.file_exists(backup) or DirAccess.dir_exists_absolute(backup):
   var blocked: Dictionary = _failure("primary missing but backup exists; explicit recovery required","backup_present")
   blocked["exists"] = false
   blocked["path"] = path
   blocked["backup_path"] = backup
   return blocked
  var default: Dictionary = default_profile(id)
  default["exists"] = false
  default["reason"] = "missing_default"
  default["path"] = path
  return default
 var read: Dictionary = _read(path,id)
 read["exists"] = true
 read["path"] = path
 return read

func save_profile(profile: Variant) -> Dictionary:
 var validated: Dictionary = _validate_profile(profile)
 if not validated.valid: return validated
 var value: Dictionary = validated.profile
 var resolved: Dictionary = _path(value.profile_id)
 if not resolved.valid: return resolved
 var path: String = resolved.path
 var backup: String = path + ".bak"
 var replacing: bool = FileAccess.file_exists(path)
 # Never silently replace corrupt or future-version data, even with a valid input.
 if replacing:
  var previous: Dictionary = _read(path,value.profile_id)
  if not previous.valid: return _failure("existing profile is invalid: " + previous.error,"existing_invalid")
 var error: String = _link_error(backup)
 if not error.is_empty(): return _failure(error,"unsafe_link")
 if not replacing and (FileAccess.file_exists(backup) or DirAccess.dir_exists_absolute(backup)):
  return _failure("primary missing but backup exists; explicit recovery required","backup_present")
 var mkdir_error: int = DirAccess.make_dir_recursive_absolute(_root_abs)
 if mkdir_error != OK: return _failure("cannot create profile directory: " + str(mkdir_error),"io_error")
 error = _link_error(_root_abs)
 if not error.is_empty(): return _failure(error,"unsafe_link")
 _temp_sequence += 1
 var temp: String = path + ".tmp_" + str(get_instance_id()) + "_" + str(Time.get_ticks_usec()) + "_" + str(_temp_sequence)
 if FileAccess.file_exists(temp): return _failure("temporary file already exists","io_error")
 var serialized: String = JSON.stringify(value,"  ") + "\n"
 var file: FileAccess = FileAccess.open(temp,FileAccess.WRITE)
 if file == null: return _failure("cannot open temporary profile: " + str(FileAccess.get_open_error()),"io_error")
 file.store_string(serialized)
 file.flush()
 var write_error: int = file.get_error()
 file.close()
 if write_error != OK or FileAccess.get_file_as_string(temp) != serialized:
  _remove_temp(temp)
  return _failure("temporary write/flush/readback failed","io_error")
 var verified: Dictionary = _read(temp,value.profile_id)
 if not verified.valid:
  _remove_temp(temp)
  return _failure("temporary schema verification failed","io_error")
 # Windows-compatible staged replacement: target -> backup, then temp -> target.
 # Each rename is atomic, but the two-step replacement has a crash window.
 # A failed second rename attempts rollback; backup remains for explicit recovery.
 if replacing:
  if FileAccess.file_exists(backup):
   var remove_error: int = DirAccess.remove_absolute(backup)
   if remove_error != OK:
    _remove_temp(temp)
    return _failure("cannot replace previous backup","io_error")
  var backup_error: int = DirAccess.rename_absolute(path,backup)
  if backup_error != OK:
   _remove_temp(temp)
   return _failure("cannot move original to backup","io_error")
 var rename_error: int = DirAccess.rename_absolute(temp,path)
 if rename_error != OK:
  var rollback: int = OK
  if replacing: rollback = DirAccess.rename_absolute(backup,path)
  _remove_temp(temp)
  return _failure("cannot install profile; rollback=" + str(rollback),"io_error")
 return {"valid":true,"error":"","reason":"saved","path":path,"backup_path":backup if replacing else null,"profile":value.duplicate(true),"atomicity":"staged rename with backup/rollback; not crash-atomic replacement"}

# Explicit caller/user recovery only. Never invokes itself during load or save.
func recover_backup(id: Variant) -> Dictionary:
 var resolved: Dictionary = _path(id)
 if not resolved.valid: return resolved
 var path: String = resolved.path
 var backup: String = path + ".bak"
 var guard: String = _link_error(backup)
 if not guard.is_empty(): return _failure(guard,"unsafe_link")
 if not FileAccess.file_exists(backup): return _failure("no backup file available","backup_missing")
 var validated: Dictionary = _read(backup,id)
 if not validated.valid: return _failure("backup rejected: " + validated.error,"invalid_backup")
 var has_primary: bool = FileAccess.file_exists(path)
 if DirAccess.dir_exists_absolute(path): return _failure("primary path is a directory","io_error")
 if has_primary:
  var primary: Dictionary = _read(path,id)
  if primary.valid: return _failure("valid primary will not be overwritten by recovery","primary_valid")
  if primary.get("reason","") not in ["corrupt","invalid_profile","unsupported_version"]:
   return _failure("cannot safely preserve unreadable primary","io_error")
 var bytes: PackedByteArray = FileAccess.get_file_as_bytes(backup)
 if bytes.is_empty(): return _failure("cannot read backup bytes","io_error")
 _temp_sequence += 1
 var suffix: String = str(get_instance_id()) + "_" + str(Time.get_ticks_usec()) + "_" + str(_temp_sequence)
 var temp: String = path + ".tmp_recovery_" + suffix
 var preserved: String = path + ".preserved_" + suffix
 if FileAccess.file_exists(temp) or FileAccess.file_exists(preserved) or DirAccess.dir_exists_absolute(preserved):
  return _failure("recovery staging path already exists","io_error")
 guard = _link_error(temp)
 if not guard.is_empty(): return _failure(guard,"unsafe_link")
 guard = _link_error(preserved)
 if not guard.is_empty(): return _failure(guard,"unsafe_link")
 var file: FileAccess = FileAccess.open(temp,FileAccess.WRITE)
 if file == null: return _failure("cannot open recovery staging file","io_error")
 file.store_buffer(bytes)
 file.flush()
 var write_error: int = file.get_error()
 file.close()
 if write_error != OK or FileAccess.get_file_as_bytes(temp) != bytes:
  _remove_temp(temp)
  return _failure("recovery staging flush/readback failed","io_error")
 var staged: Dictionary = _read(temp,id)
 if not staged.valid:
  _remove_temp(temp)
  return _failure("recovery staging validation failed","invalid_backup")
 if has_primary:
  var preserve_error: int = DirAccess.rename_absolute(path,preserved)
  if preserve_error != OK:
   _remove_temp(temp)
   return _failure("cannot preserve damaged primary","io_error")
 var install_error: int = DirAccess.rename_absolute(temp,path)
 if install_error != OK:
  var rollback: int = OK
  if has_primary: rollback = DirAccess.rename_absolute(preserved,path)
  _remove_temp(temp)
  return _failure("recovery install failed; rollback=" + str(rollback),"io_error")
 return {"valid":true,"error":"","reason":"backup_recovered","profile":staged.profile.duplicate(true),"path":path,"backup_path":backup,"preserved_path":preserved if has_primary else null,"original_backup_retained":true,"atomicity":"staged rename; not crash-atomic replacement"}
func record_finished_result(profile: Variant, course_id: Variant, synthetic: Variant, source: Variant, finished_payload: Variant) -> Dictionary:
 var validated: Dictionary = _validate_profile(profile)
 if not validated.valid: return validated
 if not _safe_id(course_id): return _failure("invalid course ID","invalid_result")
 if typeof(synthetic) != TYPE_BOOL or typeof(source) != TYPE_STRING or source.strip_edges().is_empty() or source.length() > 256:
  return _failure("explicit synthetic flag and source required","invalid_result")
 if not finished_payload is Dictionary or finished_payload.get("valid") != true or finished_payload.get("available") != true:
  return _failure("finished race result required","invalid_result")
 var result: Variant = finished_payload.get("result")
 if not result is Dictionary: return _failure("finished result data required","invalid_result")
 if result.get("rule_scope") != "EXPLICIT_REBUILD_ORDERED_ROUTE" or result.get("original_runtime_verified") != false:
  return _failure("explicit Rebuild race payload required","invalid_result")
 if not _positive_integer(result.get("completed_laps")) or not _positive_number(result.get("elapsed_seconds")):
  return _failure("positive laps and finite positive time required","invalid_result")
 var lap_times: Variant = result.get("lap_times_seconds")
 if not lap_times is Array or lap_times.size() != int(result.completed_laps):
  return _failure("lap history must match completed laps","invalid_result")
 var total: float = 0.0
 var best: float = INF
 for lap in lap_times:
  if not _positive_number(lap): return _failure("lap times must be finite and positive","invalid_result")
  total += float(lap)
  best = minf(best,float(lap))
 if not is_finite(total) or not _near(total,float(result.elapsed_seconds)) or not _positive_number(result.get("best_lap_seconds")) or not _near(best,float(result.best_lap_seconds)):
  return _failure("inconsistent result total/best lap","invalid_result")
 var ids: Variant = result.get("ordered_ids")
 if not ids is Array or ids.is_empty(): return _failure("result route required","invalid_result")
 var seen: Dictionary = {}
 for id in ids:
  if not _safe_id(id) or seen.has(id): return _failure("invalid result route IDs","invalid_result")
  seen[id] = true
 var updated: Dictionary = validated.profile
 var courses: Dictionary = updated.courses
 if courses.has(course_id):
  if courses[course_id].synthetic != synthetic or courses[course_id].source != source:
   return _failure("course provenance mismatch","invalid_result")
  # Times over different lap counts are not comparable; reject ambiguous merging.
  if courses[course_id].laps != int(result.completed_laps):
   return _failure("course lap count mismatch","invalid_result")
 var previous_best: float = float(courses[course_id].best_seconds) if courses.has(course_id) else float(result.elapsed_seconds)
 courses[course_id] = {"synthetic":synthetic,"source":source,"best_seconds":minf(previous_best,float(result.elapsed_seconds)),"last_seconds":float(result.elapsed_seconds),"laps":int(result.completed_laps)}
 return {"valid":true,"error":"","profile":updated.duplicate(true)}

# REBUILD-only objective persistence. Inputs are validated caller payloads, not an
# authenticated event log; Main must pass the actual final observation once per
# current objective generation. Never manufacture laps from this graph return.
func record_track2_objective(profile: Variant, objective_id: Variant, provenance: Variant, finished_payload: Variant, final_observation: Variant) -> Dictionary:
 var validated: Dictionary = _validate_profile(profile)
 if not validated.valid: return validated
 if not _safe_id(objective_id): return _failure("invalid objective ID","invalid_objective")
 var origin: Dictionary = _validate_track2_provenance(provenance)
 if not origin.valid: return origin
 if not finished_payload is Dictionary or typeof(finished_payload.get("valid")) != TYPE_BOOL or finished_payload.get("valid") != true or typeof(finished_payload.get("available")) != TYPE_BOOL or finished_payload.get("available") != true:
  return _failure("available finished objective required","invalid_objective")
 var value: Variant = finished_payload.get("result")
 if not value is Dictionary or not _keys(value,["generation","elapsed_seconds","accepted_crossings","checkpoint_indices","rule_scope","original_lap_semantics_verified"]):
  return _failure("unexpected or missing objective result fields","invalid_objective")
 if value.rule_scope != TRACK2_SCOPE or typeof(value.original_lap_semantics_verified) != TYPE_BOOL or value.original_lap_semantics_verified != false:
  return _failure("explicit Rebuild graph-return scope required","invalid_objective")
 if not _positive_integer(value.generation) or not _positive_number(value.elapsed_seconds) or not _integer(value.accepted_crossings) or int(value.accepted_crossings) != 10:
  return _failure("invalid objective generation/time/crossing count","invalid_objective")
 var route: Dictionary = _track2_route(value.checkpoint_indices)
 if not route.valid: return route
 var event: Dictionary = _track2_final_event(final_observation,origin.provenance)
 if not event.valid: return event
 var record: Dictionary = {"record_version":1,"rule_scope":TRACK2_SCOPE,"original_lap_semantics_verified":false,"provenance":origin.provenance,"checkpoint_indices":route.indices,"accepted_crossings":10,"best_seconds":float(value.elapsed_seconds),"last_seconds":float(value.elapsed_seconds),"last_generation":int(value.generation),"final_event":event.event}
 var updated: Dictionary = validated.profile
 if updated.objectives.has(objective_id):
  var previous: Dictionary = updated.objectives[objective_id]
  if previous.provenance != record.provenance or previous.checkpoint_indices != record.checkpoint_indices:
   return _failure("objective source/route provenance mismatch","invalid_objective")
  record.best_seconds = minf(float(previous.best_seconds),float(record.last_seconds))
 var changed: bool = not updated.objectives.has(objective_id) or updated.objectives[objective_id] != record
 updated.objectives[objective_id] = record
 return {"valid":true,"error":"","profile":updated.duplicate(true),"record":record.duplicate(true),"changed":changed}

static func _validate_track2_provenance(value: Variant) -> Dictionary:
 if not value is Dictionary or not _keys(value,["world_id","supervisor_name","source_world_sha256","checkpoint_catalog_sha256"]):
  return _failure("invalid objective provenance fields","invalid_objective")
 if value.world_id != "SANDY" or value.supervisor_name != "CP Supervisor Track 2":
  return _failure("objective requires Sandy Track 2 provenance","invalid_objective")
 for field in ["source_world_sha256","checkpoint_catalog_sha256"]:
  if typeof(value[field]) != TYPE_STRING or value[field].length() != 64:
   return _failure("objective source digest must be SHA256 hex","invalid_objective")
  for byte in value[field].to_ascii_buffer():
   if not ((byte >= 48 and byte <= 57) or (byte >= 97 and byte <= 102)):
    return _failure("objective source digest must be lowercase SHA256 hex","invalid_objective")
 return {"valid":true,"provenance":value.duplicate(true)}

static func _track2_route(value: Variant) -> Dictionary:
 if not value is Array or value.size() != 10:
  return _failure("Track 2 return requires nine distinct nodes and a final marker","invalid_objective")
 # This scope is specific to the validated Sandy Track2 cycle, not any permutation.
 var expected: Array = [1,2,3,4,5,6,7,8,9,1]
 var ids: Array = []
 var seen: Dictionary = {}
 for i in range(10):
  if not _positive_integer(value[i]) or value[i] > 9:
   return _failure("invalid Track 2 checkpoint index","invalid_objective")
  var index: int = int(value[i])
  if index != expected[i]: return _failure("checkpoint order differs from Track 2 source cycle","invalid_objective")
  if (i == 0 or i == 9) and index != 1:
   return _failure("objective must begin and end at marker 1","invalid_objective")
  if i < 9:
   if seen.has(index): return _failure("duplicate objective checkpoint","invalid_objective")
   seen[index] = true
  ids.append(index)
 return {"valid":true,"indices":ids}

static func _track2_final_event(value: Variant, provenance: Dictionary) -> Dictionary:
 if not value is Dictionary:
  return _failure("final accepted source observation required","invalid_objective")
 for field in ["valid","accepted","crossed"]:
  if typeof(value.get(field)) != TYPE_BOOL or value.get(field) != true:
   return _failure("final source event must be valid/accepted/crossed","invalid_objective")
 var state: Variant = value.get("snapshot")
 if not state is Dictionary or typeof(state.get("configured")) != TYPE_BOOL or state.get("configured") != true or state.get("supervisor_name") != provenance.supervisor_name:
  return _failure("final source event identity mismatch","invalid_objective")
 var target: Variant = value.get("target_index",value.get("current_index"))
 for field in [target,value.get("current_index"),state.get("current_index"),state.get("marker_index")]:
  if not _integer(field) or int(field) != 1:
   return _failure("final source event must cross marker 1","invalid_objective")
 if not _integer(state.get("crossing_count")) or int(state.crossing_count) != 10:
  return _failure("final source count must be ten","invalid_objective")
 return {"valid":true,"event":{"accepted":true,"crossed":true,"supervisor_name":provenance.supervisor_name,"target_index":1,"current_index":1,"marker_index":1,"crossing_count":10}}

static func _validate_track2_record(value: Variant) -> Dictionary:
 if not value is Dictionary or not _keys(value,["record_version","rule_scope","original_lap_semantics_verified","provenance","checkpoint_indices","accepted_crossings","best_seconds","last_seconds","last_generation","final_event"]):
  return _failure("invalid objective record fields","invalid_objective")
 if not _integer(value.record_version) or int(value.record_version) != 1 or value.rule_scope != TRACK2_SCOPE or typeof(value.original_lap_semantics_verified) != TYPE_BOOL or value.original_lap_semantics_verified != false:
  return _failure("unsupported objective record scope/version","invalid_objective")
 var origin: Dictionary = _validate_track2_provenance(value.provenance)
 if not origin.valid: return origin
 var route: Dictionary = _track2_route(value.checkpoint_indices)
 if not route.valid: return route
 if not _integer(value.accepted_crossings) or int(value.accepted_crossings) != 10 or not _positive_integer(value.last_generation) or not _positive_number(value.best_seconds) or not _positive_number(value.last_seconds) or value.best_seconds > value.last_seconds:
  return _failure("invalid objective record bounds","invalid_objective")
 var event: Variant = value.final_event
 if not event is Dictionary or not _keys(event,["accepted","crossed","supervisor_name","target_index","current_index","marker_index","crossing_count"]):
  return _failure("invalid stored final event fields","invalid_objective")
 var normalized: Dictionary = _track2_final_event({"valid":true,"accepted":event.accepted,"crossed":event.crossed,"target_index":event.target_index,"current_index":event.current_index,"snapshot":{"configured":true,"supervisor_name":event.supervisor_name,"current_index":event.current_index,"marker_index":event.marker_index,"crossing_count":event.crossing_count}},origin.provenance)
 if not normalized.valid: return normalized
 return {"valid":true,"record":{"record_version":1,"rule_scope":TRACK2_SCOPE,"original_lap_semantics_verified":false,"provenance":origin.provenance,"checkpoint_indices":route.indices,"accepted_crossings":10,"best_seconds":float(value.best_seconds),"last_seconds":float(value.last_seconds),"last_generation":int(value.last_generation),"final_event":normalized.event}}

func _path(id: Variant) -> Dictionary:
 if _root_abs.is_empty(): return _failure("store is not configured","invalid_path")
 if not _safe_id(id): return _failure("invalid profile ID","invalid_profile_id")
 var path: String = _root_abs + "/" + id + ".json"
 var error: String = _link_error(path)
 if not error.is_empty(): return _failure(error,"unsafe_link")
 return {"valid":true,"error":"","path":path}

func _read(path: String, id: String) -> Dictionary:
 var guard: String = _link_error(path)
 if not guard.is_empty(): return _failure(guard,"unsafe_link")
 var file: FileAccess = FileAccess.open(path,FileAccess.READ)
 if file == null: return _failure("cannot read profile","io_error")
 if file.get_length() > 1048576:
  file.close()
  return _failure("profile exceeds 1 MiB schema limit","invalid_profile")
 var raw: String = file.get_as_text()
 file.close()
 var parser := JSON.new()
 if parser.parse(raw) != OK: return _failure("corrupt JSON: " + parser.get_error_message(),"corrupt")
 var validated: Dictionary = _validate_profile(parser.data)
 if not validated.valid: return validated
 if validated.profile.profile_id != id: return _failure("profile ID does not match filename","invalid_profile")
 validated["reason"] = "loaded"
 return validated

static func _validate_profile(profile: Variant) -> Dictionary:
 if not profile is Dictionary: return _failure("profile must be a Dictionary","invalid_profile")
 if not _integer(profile.get("schema_version")) or int(profile.schema_version) not in [1,VERSION]: return _failure("unsupported schema version","unsupported_version")
 var legacy: bool = int(profile.schema_version) == 1
 var expected: Array = ["schema_version","profile_id","name","settings","courses"]
 if not legacy: expected.append("objectives")
 if not _keys(profile,expected): return _failure("unexpected or missing profile fields","invalid_profile")
 if not _safe_id(profile.profile_id): return _failure("invalid profile ID","invalid_profile")
 if typeof(profile.name) != TYPE_STRING or profile.name.strip_edges().is_empty() or profile.name.length() > 128: return _failure("invalid profile name","invalid_profile")
 if not profile.settings is Dictionary or not _keys(profile.settings,["master_volume","music_volume","sfx_volume"]): return _failure("invalid settings fields","invalid_profile")
 var settings: Dictionary = {}
 for key in ["master_volume","music_volume","sfx_volume"]:
  var volume: Variant = profile.settings[key]
  if not _finite_number(volume) or volume < 0 or volume > 1: return _failure("settings volume outside 0..1","invalid_profile")
  settings[key] = float(volume)
 if not profile.courses is Dictionary: return _failure("courses must be a Dictionary","invalid_profile")
 var courses: Dictionary = {}
 for id in profile.courses:
  var course: Variant = profile.courses[id]
  if not _safe_id(id) or not course is Dictionary or not _keys(course,["synthetic","source","best_seconds","last_seconds","laps"]): return _failure("invalid course fields","invalid_profile")
  if typeof(course.synthetic) != TYPE_BOOL or typeof(course.source) != TYPE_STRING or course.source.strip_edges().is_empty() or course.source.length() > 256: return _failure("invalid course provenance","invalid_profile")
  if not _positive_integer(course.laps) or not _positive_number(course.best_seconds) or not _positive_number(course.last_seconds) or course.best_seconds > course.last_seconds: return _failure("invalid course result bounds","invalid_profile")
  courses[id] = {"synthetic":course.synthetic,"source":course.source,"best_seconds":float(course.best_seconds),"last_seconds":float(course.last_seconds),"laps":int(course.laps)}
 var objectives: Dictionary = {}
 if not legacy:
  if not profile.objectives is Dictionary: return _failure("objectives must be a Dictionary","invalid_profile")
  for id in profile.objectives:
   if not _safe_id(id): return _failure("invalid objective ID","invalid_profile")
   var objective: Dictionary = _validate_track2_record(profile.objectives[id])
   if not objective.valid: return _failure(objective.error,"invalid_profile")
   objectives[id] = objective.record
 # v1 migration is in-memory only; load never writes the old file.
 return {"valid":true,"error":"","migrated_from":1 if legacy else null,"profile":{"schema_version":VERSION,"profile_id":profile.profile_id,"name":profile.name,"settings":settings,"courses":courses,"objectives":objectives}}

static func _keys(value: Dictionary, keys: Array) -> bool:
 if value.size() != keys.size(): return false
 for key in keys:
  if not value.has(key): return false
 return true

static func _safe_id(id: Variant) -> bool:
 if typeof(id) != TYPE_STRING or id.is_empty() or id.length() > 64: return false
 for byte in id.to_ascii_buffer():
  if not ((byte >= 65 and byte <= 90) or (byte >= 97 and byte <= 122) or (byte >= 48 and byte <= 57) or byte == 95 or byte == 45): return false
 var upper: String = id.to_upper()
 if upper in ["CON","PRN","AUX","NUL"]: return false
 if upper.length() == 4 and (upper.begins_with("COM") or upper.begins_with("LPT")) and upper.substr(3) in ["1","2","3","4","5","6","7","8","9"]: return false
 return true

static func _finite_number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))

static func _positive_number(value: Variant) -> bool:
 return _finite_number(value) and value > 0

static func _integer(value: Variant) -> bool:
 return _finite_number(value) and absf(float(value)) <= 9007199254740991.0 and floorf(float(value)) == float(value)

static func _positive_integer(value: Variant) -> bool:
 return _integer(value) and value > 0

static func _near(a: float, b: float) -> bool:
 return absf(a-b) <= 0.000001 * maxf(1.0,maxf(absf(a),absf(b)))

static func _failure(message: String, reason: String) -> Dictionary:
 return {"valid":false,"error":message,"reason":reason,"profile":null}

static func _remove_temp(path: String) -> void:
 if FileAccess.file_exists(path): DirAccess.remove_absolute(path)

static func _link_error(path: String) -> String:
 # Existing path components checked before I/O. This is best-effort native link
 # detection; no claim against concurrent filesystem changes or unsupported reparse types.
 var normalized: String = path.replace("\\","/")
 var parent: String = normalized.substr(0,3)
 for part in normalized.substr(3).split("/",false):
  var directory: DirAccess = DirAccess.open(parent)
  if directory == null: break
  if directory.is_link(part): return "symbolic link/reparse path rejected: " + parent + part
  parent = parent.path_join(part)
 return ""
