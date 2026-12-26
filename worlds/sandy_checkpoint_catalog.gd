extends RefCounted
const WorldCache=preload('res://assets/world_cache_root.gd')
const LH=preload('res://shared/lh_to_godot.gd')
const CATALOG_PATH := "res://assets/imported_private/sandy-checkpoints-v1/checkpoints.json"
const MANIFEST_PATH := "res://assets/imported_private/sandy-checkpoints-v1/manifest.json"
const SOURCE_HASH := "5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420"
static func load_catalog() -> Dictionary:
 var resolved: Dictionary=WorldCache.resolve_bundle('sandy-checkpoints-v1')
 if not resolved.ok: return _error(resolved.error)
 var catalog_path: String=resolved.root+'checkpoints.json'
 var manifest = JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or not manifest.get("files") is Array or manifest.files.size() != 1: return _error("Invalid checkpoint manifest")
 var entry = manifest.files[0]
 if not entry is Dictionary or entry.get("name") != "checkpoints.json" or FileAccess.get_sha256(catalog_path) != entry.get("sha256") or FileAccess.get_file_as_bytes(catalog_path).size()!=entry.get("bytes"): return _error("Checkpoint output hash mismatch")
 var c = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
 if not c is Dictionary or c.get("schema_version") != 1 or c.get("source_sha256") != SOURCE_HASH or c.get("checkpoint_count") != 44 or not c.get("groups") is Array or c.groups.size() != 4: return _error("Unsupported Sandy checkpoint catalog")
 if not c.get("preview_mapping") is Dictionary or c.preview_mapping.get("id") != "PREVIEW_IDENTITY_SOURCE_AXES_PHYSICAL_UNITS_UNRESOLVED" or c.get("original_course_runnable") != false: return _error("Unexpected checkpoint coordinate contract")
 var ids := {}
 var total := 0
 for group in c.groups:
  if not group is Dictionary or not group.get("nodes") is Array or group.get("checkpoint_sequence") != null: return _error("Invalid original graph group")
  var indices := {}
  for node in group.nodes:
   if not node is Dictionary or not node.get("id") is String or ids.has(node.id) or not node.id.begins_with(SOURCE_HASH + ":"): return _error("Invalid checkpoint source identity")
   ids[node.id] = true
   indices[int(node.get("index",0))] = true
  if indices.size() != group.nodes.size() or not indices.has(int(group.get("marker_checkpoint_index",0))): return _error("Invalid checkpoint indices or marker")
  for node in group.nodes:
   if not _vector(node.get("preview_position")) or not _vector(node.get("preview_plane_point")) or not _vector(node.get("preview_plane_normal")): return _error("Invalid checkpoint geometry")
   if not node.get("slots") is Array or node.slots.size() != 4 or not node.get("preview_vertices") is Array: return _error("Invalid checkpoint slots or polygon")
   for vertex in node.preview_vertices:
    if not _vector(vertex): return _error("Invalid polygon vertex")
   for i in range(4):
    var slot = node.slots[i]
    if not slot is Dictionary or slot.get("slot") != i or (slot.get("target_index") != 0 and not indices.has(int(slot.get("target_index",0)))): return _error("Unresolved checkpoint graph edge")
   total += 1
 if total != 44: return _error("Checkpoint count differs")
 # Raw left-handed catalogue -> Godot axes once (shared/lh_to_godot.gd).
 for group in c.groups: LH.checkpoint_group(group)
 return {"ok":true,"error":"","catalog_path":catalog_path,"catalog_sha256":FileAccess.get_sha256(catalog_path),"manifest_sha256":FileAccess.get_sha256(resolved.manifest_path),"external_cache":resolved.external,"catalog":c,"original_course_runnable":false}
static func _vector(value) -> bool:
 if not value is Array or value.size() != 3: return false
 for x in value:
  if (typeof(x) != TYPE_INT and typeof(x) != TYPE_FLOAT) or not is_finite(float(x)): return false
 return true
static func _error(message: String) -> Dictionary:
 return {"ok":false,"error":message}
