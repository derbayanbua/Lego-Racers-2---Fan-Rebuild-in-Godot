import {inspectWorld} from './inspect_world.mjs';
const sizes={cCheckPoint:412,cRaceStartPos:84};
export function inspectObjectBases(data){
 const world=inspectWorld(data);const objects=[];
 for(const r of world.records){if(!(r.className in sizes))continue;
  if(r.payloadLength!==sizes[r.className])throw Error('Unsupported payload size for '+r.className);
  const text=(offset,length=24)=>{const bytes=data.subarray(r.payloadOffset+offset,r.payloadOffset+offset+length);const zero=bytes.indexOf(0);if(zero<0)throw Error('Unterminated object text slot');return bytes.toString('latin1',0,zero);};
  const name=text(4),parentName=text(28);if(!name.length)throw Error('Empty object name');
  const readFloats=(offset,count)=>Array.from({length:count},(_,i)=>{const value=data.readFloatLE(r.payloadOffset+offset+i*4);if(!Number.isFinite(value))throw Error('Nonfinite stored object value');return value;});
  const vector=readFloats(52,3),four=readFloats(64,4);
  const checkpoint = r.className==='cCheckPoint' ? {model_reference:text(92,128),stored_index_u32_at220:data.readUInt32LE(r.payloadOffset+220),stored_four_u32_at224:Array.from({length:4},(_,i)=>data.readUInt32LE(r.payloadOffset+224+i*4)),stored_four_u32_at240:Array.from({length:4},(_,i)=>data.readUInt32LE(r.payloadOffset+240+i*4))} : {};
  objects.push({class_name:r.className,record_offset:r.offset,payload_offset:r.payloadOffset,payload_bytes:r.payloadLength,record_unknown_u32_28:r.unknownField28,payload_unknown_u32_0:data.readUInt32LE(r.payloadOffset),name,parent_name:parentName,stored_three_f32_at52:vector,stored_four_f32_at64:four,stored_quaternion_abcd:four.slice(),original_matrix_flat:quaternionToOriginalMatrix(four),four_norm_squared:four.reduce((sum,v)=>sum+v*v,0),payload_unknown_u32_80:data.readUInt32LE(r.payloadOffset+80),...checkpoint});
 }
 return {world_sha256:world.sha256,objects,limitations:'Stored arrays only. Quaternion algebra follows original FUN_004a4d30. Coordinate axes, units, Godot conversion and checkpoint traversal order remain unverified.'};
}

// Direct algebraic port of FUN_004a4d30. No normalization, unit or axis conversion.
export function quaternionToOriginalMatrix(q){
 if(!Array.isArray(q)||q.length!==4||q.some(v=>!Number.isFinite(v)))throw Error('Invalid quaternion components');
 const [a,b,c,d]=q;return [1-2*b*b-2*c*c,2*a*b-2*c*d,2*a*c+2*b*d,2*a*b+2*c*d,1-2*a*a-2*c*c,2*b*c-2*a*d,2*a*c-2*b*d,2*b*c+2*a*d,1-2*a*a-2*b*b];
}

export function validateCheckpointIndices(objects){
 const groups=new Map();
 for(const o of objects.filter(o=>o.class_name==='cCheckPoint')){const key=o.parent_name;if(!groups.has(key))groups.set(key,[]);groups.get(key).push(o.stored_index_u32_at220);}
 return Array.from(groups,([parent_name,indices])=>{const count=indices.length;const valid=indices.filter(v=>Number.isInteger(v)&&v>=1&&v<=count);const unique=new Set(valid);return {parent_name,count,stored_indices_in_file_order:indices,duplicate_indices:Array.from(new Set(valid.filter((v,i)=>valid.indexOf(v)!==i))),invalid_indices:indices.filter(v=>!Number.isInteger(v)||v<1||v>count),missing_indices:Array.from({length:count},(_,i)=>i+1).filter(i=>!unique.has(i)),complete_1_based_set:valid.length===count&&unique.size===count,file_order_is_1_to_n:indices.every((v,i)=>v===i+1)};});
}
