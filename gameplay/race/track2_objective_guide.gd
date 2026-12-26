# Optional REBUILD presentation only: highlights the objective's next source gate.
# No collision, steering, waypoint route, original placement, metres or lap claim.
# Attach at identity in the same catalog-preview coordinate frame as the gates.
extends Node3D
const Progression=preload("res://gameplay/race/source_checkpoint_progression.gd")
const SCOPE="EXPLICIT_REBUILD_NEXT_GATE_GUIDE"
const OBJECTIVE_SCOPE="EXPLICIT_REBUILD_TRACK2_SINGLE_GRAPH_RETURN"
const BEARING_DEAD_ZONE:float=0.15 # Rebuild UI dead zone, not vehicle tuning.
const ACTIVE_TARGET_COLOR:=Color(0.2,1.0,0.35)
const COMPLETION_COLOR:=Color(1.0,0.78,0.16)
var _gates:Dictionary={}
var _outline:MeshInstance3D
var _label:Label3D
var _shown_index:int=0
var _last:Dictionary={"valid":false,"available":false,"target_index":null,"target_position":null,"distance_xz":null,"bearing_radians":null,"hint":"","phase":"unconfigured","scope":SCOPE,"route_navigation":false,"original_parity_verified":false,"error":"guide is not configured"}
func configure(source_group:Variant)->Dictionary:
 var verifier=Progression.new()
 var checked:Dictionary=verifier.configure(source_group)
 if not checked.valid:return {"valid":false,"error":checked.error}
 var gates:Dictionary={}
 for node:Dictionary in source_group.nodes:
  var vertices:Array=[]
  for vertex:Array in node.preview_vertices:
   var converted:Vector3=Vector3(float(vertex[0]),float(vertex[1]),float(vertex[2]))
   if not converted.is_finite():return {"valid":false,"error":"gate vertices exceed native Vector3 range"}
   vertices.append(converted)
  var point:Array=node.preview_plane_point
  var center:Vector3=Vector3(float(point[0]),float(point[1]),float(point[2]))
  if not center.is_finite():return {"valid":false,"error":"gate center exceeds native Vector3 range"}
  gates[int(node.index)]={"point":center,"vertices":vertices}
 _gates=gates
 _ensure_visuals()
 _hide_target()
 _last={"valid":true,"available":false,"target_index":null,"target_position":null,"distance_xz":null,"bearing_radians":null,"hint":"Enter: Rebuild-Ziellauf starten","phase":"idle","scope":SCOPE,"route_navigation":false,"original_parity_verified":false,"error":""}
 return {"valid":true,"error":"","gate_count":_gates.size(),"scope":SCOPE}
# heading_radians follows the existing Rebuild adapter: forward=-Z, up=+Y.
# distance is in preview units. Bearing points at the gate, not a safe drive path.
func update_objective(state:Variant,vehicle_position:Variant,heading_radians:Variant)->Dictionary:
 if _gates.is_empty():return _invalid("guide is not configured")
 if not state is Dictionary or not vehicle_position is Vector3 or not vehicle_position.is_finite() or not _number(heading_radians):
  return _invalid("finite vehicle pose and objective snapshot required")
 if typeof(state.get("configured",false))!=TYPE_BOOL:return _invalid("invalid configured flag")
 var phase:String="idle"
 if state.get("configured",false):
  if state.get("rule_scope")!=OBJECTIVE_SCOPE:return _invalid("unsupported objective scope")
  if typeof(state.get("phase"))!=TYPE_STRING:return _invalid("objective phase required")
  phase=state.phase
  if phase=="idle":return _invalid("configured objective cannot be idle")
 if phase not in ["idle","countdown","racing","finished","blocked"]:return _invalid("unsupported objective phase")
 if phase=="finished":
  _show_completion()
  _last={"valid":true,"available":false,"target_index":null,"target_position":null,"distance_xz":null,"bearing_radians":null,"hint":"Rebuild-Ziellauf abgeschlossen – Rückkehr zu Quellmarker 1. Enter: neuer Versuch · F4: zurück (Menü bei Menüstart)","phase":phase,"scope":SCOPE,"route_navigation":false,"original_parity_verified":false,"completion_marker_index":1,"error":""}
  return _last.duplicate(true)
 if phase=="blocked":
  _hide_target()
  _last={"valid":true,"available":false,"target_index":null,"target_position":null,"distance_xz":null,"bearing_radians":null,"hint":"Start abgebrochen – R: Ziellauf zurücksetzen","phase":phase,"scope":SCOPE,"route_navigation":false,"original_parity_verified":false,"error":""}
  return _last.duplicate(true)
 var target:Variant=state.get("next_checkpoint_index") if phase!="idle" else 1
 if typeof(target)!=TYPE_INT or not _gates.has(target):return _invalid("next objective gate is unresolved")
 var point:Vector3=_gates[target].point
 var delta:Vector3=point-vehicle_position
 var distance:float=Vector2(delta.x,delta.z).length()
 if not is_finite(distance):return _invalid("distance overflow")
 var bearing:float=0.0 if distance==0 else wrapf(atan2(-delta.x,-delta.z)-float(heading_radians),-PI,PI)
 var turn:String="geradeaus"
 if absf(bearing)>BEARING_DEAD_ZONE:turn="links" if bearing>0 else "rechts"
 if distance<1.0:turn="Tor durchqueren"
 var hint:String="Rebuild-Ziel %d: %.1f Versuchseinheiten, %s (Zielrichtung, kein Routennavi)" % [target,distance,turn]
 if phase=="idle":hint="Startmarker 1 – Enter: Ziellauf starten (Zielrichtung, kein Routennavi)"
 _show_target(int(target))
 _label.text="REBUILD – Ziel %d" % target
 _last={"valid":true,"available":true,"target_index":int(target),"target_position":point,"distance_xz":distance,"bearing_radians":bearing,"hint":hint,"phase":phase,"scope":SCOPE,"route_navigation":false,"original_parity_verified":false,"error":""}
 return _last.duplicate(true)
func snapshot()->Dictionary:
 return _last.duplicate(true)
func clear()->void:
 _hide_target()
 _last={"valid":true,"available":false,"target_index":null,"target_position":null,"distance_xz":null,"bearing_radians":null,"hint":"","phase":"cleared","scope":SCOPE,"route_navigation":false,"original_parity_verified":false,"error":""}
func _ensure_visuals()->void:
 if _outline!=null:return
 _outline=MeshInstance3D.new()
 _outline.name="RebuildNextGateOutline"
 _outline.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 var material=StandardMaterial3D.new()
 material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
 material.albedo_color=Color(0.2,1.0,0.35)
 _outline.material_override=material
 add_child(_outline)
 _label=Label3D.new()
 _label.name="RebuildNextGateLabel"
 _label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
 _label.font_size=36
 _label.pixel_size=0.02
 _label.modulate=Color(0.2,1.0,0.35)
 add_child(_label)
func _show_target(index:int)->void:
 if _shown_index!=index:
  var wire=ImmediateMesh.new()
  wire.surface_begin(Mesh.PRIMITIVE_LINES)
  var vertices:Array=_gates[index].vertices
  for i in range(vertices.size()):
   wire.surface_add_vertex(vertices[i])
   wire.surface_add_vertex(vertices[(i+1)%vertices.size()])
  wire.surface_end()
  _outline.mesh=wire
  _label.position=_gates[index].point+Vector3.UP*4.0 # Rebuild label offset only.
  _shown_index=index
 _set_visual_color(ACTIVE_TARGET_COLOR)
 _label.text="REBUILD – Ziel %d" % index
 _outline.show()
 _label.show()
func _show_completion()->void:
 # The objective returns to source marker 1; this is a Rebuild cue, not an original finish object.
 _show_target(1)
 _set_visual_color(COMPLETION_COLOR)
 _label.text="REBUILD – ZIEL ERREICHT\nQUELLMARKER 1"
func _set_visual_color(color:Color)->void:
 var material:=_outline.material_override as StandardMaterial3D
 if material!=null:material.albedo_color=color
 _label.modulate=color
func _hide_target()->void:
 _shown_index=0
 if _outline!=null:_outline.hide()
 if _label!=null:_label.hide()
func _invalid(error:String)->Dictionary:
 _hide_target()
 _last={"valid":false,"available":false,"target_index":null,"target_position":null,"distance_xz":null,"bearing_radians":null,"hint":"","phase":"invalid","error":error,"scope":SCOPE,"route_navigation":false,"original_parity_verified":false}
 return _last.duplicate(true)
static func _number(value:Variant)->bool:
 return (typeof(value)==TYPE_INT or typeof(value)==TYPE_FLOAT) and is_finite(float(value))
