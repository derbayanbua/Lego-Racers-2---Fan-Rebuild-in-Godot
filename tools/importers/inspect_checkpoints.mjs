import {createHash} from 'node:crypto';
import {inspectWorld} from './inspect_world.mjs';
// Evidence: FUN_004bbf60 copies payload+56 to runtime+104; all25 original parent counts agree.
export function inspectCheckpoints(data){
 const world=inspectWorld(data);const names=new Set();
 const readName=(r,offset)=>{if(r.payloadLength<offset+24)throw Error('Truncated name payload');const b=data.subarray(r.payloadOffset+offset,r.payloadOffset+offset+24);const end=b.indexOf(0);return b.toString('latin1',0,end<0?24:end);};
 const checkpoints=world.records.filter(r=>r.className==='cCheckPoint').map(r=>({recordOffset:r.offset,parentName:readName(r,28)}));
 const supervisors=world.records.filter(r=>r.className==='cCheckPointSupervisor').map(r=>{
  if(r.payloadLength<60)throw Error('Truncated supervisor payload');
  const name=readName(r,4);if(names.has(name))throw Error('Ambiguous duplicate supervisor name');names.add(name);
  const checkpointCount=data.readUInt32LE(r.payloadOffset+56);const linked=checkpoints.filter(cp=>cp.parentName===name);
  return {recordOffset:r.offset,payloadOffset:r.payloadOffset,payloadBytes:r.payloadLength,payload_sha256:createHash('sha256').update(data.subarray(r.payloadOffset,r.payloadOffset+r.payloadLength)).digest('hex'),stored_unknown_u32_0:data.readUInt32LE(r.payloadOffset),opaque_slot_28_hex:data.subarray(r.payloadOffset+28,r.payloadOffset+52).toString('hex'),opaque_tail_after60_hex:data.subarray(r.payloadOffset+60,r.payloadOffset+r.payloadLength).toString('hex'),marker_checkpoint_index:data.readUInt32LE(r.payloadOffset+52),name,unknown_u32_52:data.readUInt32LE(r.payloadOffset+52),checkpoint_count:checkpointCount,linked_checkpoint_count:linked.length,count_matches:checkpointCount===linked.length,checkpoint_record_offsets:linked.map(cp=>cp.recordOffset)};
 });
 return {world_sha256:world.sha256,supervisors,orphan_checkpoints:checkpoints.filter(cp=>!names.has(cp.parentName)),evidence:{count_field:'payload+56: original ctor FUN_004bbf60 plus25 original parent-count matches',marker_field:'payload+52: marker used by FUN_004bc1c0; unknown_u32_52 retained as a legacy raw alias'},limitations:'No lap count, checkpoint ordering, race finish rules, track IDs or positions inferred.'};
}
