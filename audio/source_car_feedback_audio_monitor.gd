extends 'res://gameplay/native_item_audio_monitor.gd'
# [O] Car handles284/28c, exact PCM and sourcePlay triggers.
# [D] Reuses explicit nonspatial factor4/master1 diagnostic monitor; no hearing parity.
const CarBank=preload('res://audio/source_car_feedback_audio_bank.gd')
const CAR_PATHS={'car+284':'GAME DATA/SOUNDS/FRONT END/NEWBRICK.VAG','car+28c':'GAME DATA/SOUNDS/FRONT END/DELETE.VAG'}
func _init()->void:
 bank=CarBank.new()
func consume(events: Array)->Dictionary:
 var accepted: Array=[]
 var teardown: int=0
 var rejected: int=0
 for value in events:
  if not value is Dictionary:
   rejected+=1
   continue
  var event: Dictionary=value
  var owner: String=str(event.get('owner',''))
  var action: String=str(event.get('action',''))
  if action=='stop_owner':
   if not owner.is_empty() and event.get('host_teardown',false):
    stop_owner(owner)
    _record(event,true)
    teardown+=1
   else:
    _record(event,false)
    rejected+=1
   continue
  var handle: String=str(event.get('handle',''))
  var path: String=str(event.get('path','')).replace('\\','/').to_upper()
  if owner.is_empty() or not CAR_PATHS.has(handle) or path!=CAR_PATHS[handle] or action not in ['play','stop'] or event.has('pool_index') or event.has('instance_token'):
   _record(event,false)
   rejected+=1
   continue
  if action=='play':
   var numeric_valid: bool=true
   for field in ['first_gain','second_gain','rate_multiplier']:
    var number=event.get(field)
    if not (number is int or number is float) or not is_finite(float(number)):
     numeric_valid=false
   if not numeric_valid:
    _record(event,false)
    rejected+=1
    continue
   if event.get('flags')!=0x180 or event.get('loop_verified')!=true or event.get('loop')!=false or float(event.get('first_gain',-1))!=0.8999999761581421 or float(event.get('second_gain',-1))!=0.8999999761581421 or float(event.get('rate_multiplier',-1))!=1.0:
    _record(event,false)
    rejected+=1
    continue
  accepted.append(event)
 var result: Dictionary=super.consume(accepted)
 result['owner_teardowns']=teardown
 result['rejected']=rejected
 return result
