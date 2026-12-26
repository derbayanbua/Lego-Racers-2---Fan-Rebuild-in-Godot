import {createHash} from 'node:crypto';
import {inspectObjectBases,validateCheckpointIndices} from './inspect_object_bases.mjs';
import {inspectCheckpoints} from './inspect_checkpoints.mjs';
const sha=b=>createHash('sha256').update(b).digest('hex');
export function inspectCheckpointGraph(data){
 const bases=inspectObjectBases(data),schema=inspectCheckpoints(data);
 const invalid=validateCheckpointIndices(bases.objects).filter(g=>!g.complete_1_based_set);
 if(invalid.length)throw Error('Invalid checkpoint index set');
 if(schema.orphan_checkpoints.length||schema.supervisors.some(s=>!s.count_matches))throw Error('Checkpoint parent/count mismatch');
 const floats=(base,offset,n)=>Array.from({length:n},(_,i)=>{const x=data.readFloatLE(base+offset+4*i);if(!Number.isFinite(x))throw Error('Nonfinite checkpoint geometry/factor');return x;});
 const groups=schema.supervisors.map(supervisor=>{
  const objects=bases.objects.filter(o=>o.class_name==='cCheckPoint'&&o.parent_name===supervisor.name);
  const lookup=new Map(objects.map(o=>[o.stored_index_u32_at220,o]));
  const marker=supervisor.marker_checkpoint_index;
  if(objects.length && !lookup.has(marker))throw Error('Invalid supervisor marker index');
  const nodes=objects.map(o=>{
   const b=o.payload_offset,vertexCount=data.readUInt32LE(b+260);if(vertexCount>10)throw Error('Vertex count exceeds fixed payload storage');
   const factors=floats(b,240,4);
   const slots=o.stored_four_u32_at224.map((target,slot)=>{
    const resolved=target===0?null:lookup.get(target);if(target!==0&&!resolved)throw Error('Unresolved checkpoint target');
    return {slot,index_payload_offset:224+4*slot,target_index:target,factor_payload_offset:240+4*slot,factor_raw_u32:data.readUInt32LE(b+240+4*slot),factor:factors[slot],resolved_target_record_offset:resolved?.record_offset??null};
   });
   const active=slots.filter(s=>s.target_index!==0);
   return {name:o.name,index:o.stored_index_u32_at220,record_offset:o.record_offset,payload_offset:b,payload_sha256:sha(data.subarray(b,b+412)),slots,duplicate_targets:active.map(s=>s.target_index).filter((x,i,a)=>a.indexOf(x)!==i),progress_anchor:floats(b,256,1)[0],crossing_geometry:{vertex_count:vertexCount,vertices:Array.from({length:vertexCount},(_,i)=>floats(b,264+12*i,3)),plane_normal:floats(b,384,3),plane_point:floats(b,396,3),stored_distance_threshold:floats(b,408,1)[0]}};
  });
  const edges=nodes.flatMap(n=>n.slots.filter(s=>s.target_index!==0).map(s=>({source_index:n.index,target_index:s.target_index,slot:s.slot,factor:s.factor})));
  const reachable=reverse=>{if(!nodes.length)return new Set();const seen=new Set(),pending=[nodes[0].index];while(pending.length){const i=pending.pop();if(seen.has(i))continue;seen.add(i);for(const e of edges)if((reverse?e.target_index:e.source_index)===i)pending.push(reverse?e.source_index:e.target_index);}return seen;};
  return {supervisor_name:supervisor.name,supervisor_record_offset:supervisor.recordOffset,marker_checkpoint_index:marker,node_count:nodes.length,edge_count:edges.length,strongly_connected:nodes.length?reachable(false).size===nodes.length&&reachable(true).size===nodes.length:null,nodes,edges};
 });
 return {source_sha256:bases.world_sha256,groups,limitations:'Slots and vertex ordering preserved. No linear route, branch choice, lap threshold or Godot coordinate conversion inferred. Geometry fields have static consumers; runtime parity is not yet measured.'};
}
