# Explicit REBUILD objective, NOT an original lap/finish rule.
# Source graph slots establish legal edges; completing one closed traversal as a
# timed objective is a caller-facing Rebuild policy. No route geometry is invented.
extends RefCounted
const Progression=preload("res://gameplay/race/source_checkpoint_progression.gd")
const RULE_SCOPE="EXPLICIT_REBUILD_TRACK2_SINGLE_GRAPH_RETURN"
var _configured:=false
var _order:Array=[]
var _countdown:=0.0
var _remaining:=0.0
var _elapsed:=0.0
var _phase:="idle"
var _next:=0
var _generation:=0
var _result:Dictionary={}
var _requires_reset:=false
var _require_source_completion:=false
func configure(source_group:Variant,config:Variant)->Dictionary:
 if not config is Dictionary or not _finite(config.get("countdown_seconds")) or config.countdown_seconds<0:
  return _reply(false,"countdown_seconds requires an explicit finite nonnegative value",false,"invalid_configuration")
 var verifier=Progression.new()
 var verified:Dictionary=verifier.configure(source_group)
 if not verified.valid:return _reply(false,verified.error,false,"invalid_source_graph")
 var by_index:Dictionary={}
 for node:Dictionary in source_group.nodes:by_index[int(node.index)]=node
 var order:Array=[]
 var current:int=int(source_group.marker_checkpoint_index)
 var seen:Dictionary={}
 while not seen.has(current):
  if not by_index.has(current):return _reply(false,"unresolved source edge",false,"invalid_source_graph")
  seen[current]=true
  order.append(current)
  var targets:Array=[]
  for slot:Dictionary in by_index[current].slots:
   if int(slot.target_index)!=0:targets.append(int(slot.target_index))
  if targets.size()!=1:return _reply(false,"objective requires exactly one nonnull outgoing slot per node",false,"ambiguous_source_graph")
  current=targets[0]
 if current!=int(source_group.marker_checkpoint_index) or seen.size()!=by_index.size():
  return _reply(false,"source graph is not one closed cycle covering every node",false,"invalid_source_graph")
 order.append(current) # Actual final marker observation required; no inferred event.
 _order=order
 _countdown=float(config.countdown_seconds)
 _require_source_completion=config.get("require_source_completion",false)==true
 _configured=true
 return reset()
# Call together with SourceCheckpointProgression.reset(; source counts begin at 0.
# A reset starts a fresh Rebuild attempt: increment its generation and discard
# any terminal result so queued observations from the previous attempt are stale.
func reset()->Dictionary:
 if not _configured:return _reply(false,"objective is not configured",false,"unconfigured")
 _generation+=1
 _remaining=_countdown
 _elapsed=0.0
 _phase="countdown" if _remaining>0 else "racing"
 _next=0
 _requires_reset=false
 _result.clear()
 return _reply(true,"",true,"reset")
func tick(delta:Variant)->Dictionary:
 if not _configured:return _reply(false,"objective is not configured",false,"unconfigured")
 if not _finite(delta) or delta<0:return _reply(false,"delta must be finite and nonnegative",false,"invalid_delta")
 # Terminal phases are immutable until reset; tick cannot change the saved result.
 if _phase=="finished" or _phase=="blocked":return _reply(true,"",false,_phase)
 var advance:float=float(delta)
 if _phase=="countdown":advance=maxf(0.0,advance-_remaining)
 if not is_finite(_elapsed+advance):return _reply(false,"elapsed overflow",false,"invalid_delta")
 if _phase=="countdown":
  _remaining=maxf(0.0,_remaining-float(delta))
  if _remaining>0:return _reply(true,"",true,"countdown_advanced")
  _phase="racing"
 _elapsed+=advance
 return _reply(true,"",true,"advanced")
# Immediate source observations may omit generation. Queued observations must
# carry the generation captured when produced to reject delivery after reset.
func observe_progression(observation:Variant,generation:Variant=null)->Dictionary:
 if not _configured:return _reply(false,"objective is not configured",false,"unconfigured")
 if generation!=null and (typeof(generation)!=TYPE_INT or generation!=_generation):
  return _reply(false,"stale objective generation",false,"stale_generation")
 if not observation is Dictionary or observation.get("valid")!=true:
  return _reply(false,"valid source observation required",false,"invalid_observation")
 # Ignore late observations after finish/block; only reset opens another attempt.
 if _phase=="finished" or _phase=="blocked":return _reply(true,"",false,_phase)
 if observation.get("crossed",false)==false and observation.get("accepted",false)==false:
  return _reply(true,"",false,"no_crossing")
 if observation.get("crossed")!=true or observation.get("accepted")!=true:
  return _reply(false,"crossed and accepted must both be true",false,"invalid_observation")
 var state:Variant=observation.get("snapshot")
 if not state is Dictionary or state.get("configured")!=true or state.get("supervisor_name")!="CP Supervisor Track 2" or state.get("marker_index")!=_order[0]:
  return _reply(false,"source snapshot identity mismatch",false,"invalid_observation")
 var target:Variant=observation.get("target_index",observation.get("current_index"))
 var count:Variant=state.get("crossing_count")
 if typeof(target)!=TYPE_INT or typeof(count)!=TYPE_INT or state.get("current_index")!=target:
  return _reply(false,"source indices and count must be matching integers",false,"invalid_observation")
 if _phase=="countdown":
  _phase="blocked"
  _requires_reset=true
  return _reply(false,"crossing during countdown requires objective and source reset",false,"false_start")
 if count==_next and _next>0 and target==_order[_next-1]:return _reply(true,"",false,"duplicate_observation")
 if count!=_next+1:return _reply(false,"source count must advance by exactly one",false,"nonconsecutive_observation")
 if target!=_order[_next]:return _reply(false,"source target differs from graph traversal",false,"out_of_order")
 _next+=1
 if _next==_order.size():
  if _require_source_completion and not state.get("laps",{}).get("finished",false):
   _phase="blocked"
   _requires_reset=true
   return _reply(false,"source lap completion required",false,"source_finish_not_confirmed")
  _phase="finished"
  _result={"generation":_generation,"elapsed_seconds":_elapsed,"accepted_crossings":_next,"checkpoint_indices":_order.duplicate(),"rule_scope":RULE_SCOPE,"original_lap_semantics_verified":false}
 return _reply(true,"",true,"objective_finished" if _phase=="finished" else "checkpoint_accepted")
func snapshot()->Dictionary:
 return {"configured":_configured,"generation":_generation,"phase":_phase,"countdown_remaining_seconds":_remaining,"elapsed_seconds":_elapsed,"accepted_crossings":_next,"next_checkpoint_index":_order[_next] if _configured and _next<_order.size() else null,"checkpoint_indices":_order.duplicate(),"result_available":not _result.is_empty(),"requires_progression_reset":_requires_reset,"rule_scope":RULE_SCOPE,"original_lap_semantics_verified":false}
func result()->Dictionary:
 # The nested copy prevents callers from mutating the stored terminal snapshot.
 return {"valid":_configured,"available":not _result.is_empty(),"result":null if _result.is_empty() else _result.duplicate(true),"error":"" if _configured else "objective is not configured"}
func _reply(valid:bool,error:String,accepted:bool,reason:String)->Dictionary:
 return {"valid":valid,"accepted":accepted,"error":error,"reason":reason,"snapshot":snapshot()}
static func _finite(value:Variant)->bool:
 return (typeof(value)==TYPE_INT or typeof(value)==TYPE_FLOAT) and is_finite(float(value))
