import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {snapshotTerrainRecord,sha256,verifySource} from './snapshot_terrain_record.mjs';
import {inspectTdfSections} from './inspect_tdf_sections.mjs';
import {terrainPreviewMesh} from './terrain_preview_mesh.mjs';
import {readContained} from './import_sandy_material_references.mjs';
export function snapshotTerrainRegion(data,layout,{startRecordRow,startRecordColumn,recordWidth,recordHeight}){
 const {splitX,splitZ}=layout.constructor_inputs;
 if(![startRecordRow,startRecordColumn,recordWidth,recordHeight,splitX,splitZ].every(Number.isSafeInteger)||startRecordRow<0||startRecordColumn<0||recordWidth<2||recordHeight<2||recordWidth>32||recordHeight>32||startRecordRow+recordHeight>splitZ||startRecordColumn+recordWidth>splitX)throw Error('Invalid rectangular physical-record selection');
 const chunks=[];
 for(let x=0;x<recordWidth;x++)for(let z=0;z<recordHeight;z++){
  const column=startRecordColumn+x,row=startRecordRow+z,index=column*splitZ+row,c=snapshotTerrainRecord(data,layout,index);
  if(c.metadata.width!==17||c.metadata.depth!==17||c.metadata.origin[0]!==column*16||c.metadata.origin[1]!==row*16)throw Error('Physical record grid/origin mismatch');
  c.metadata.record_order_table_slots=(layout.order??[]).filter(o=>o.record_index===index).map(o=>o.slot);chunks.push(c);
 }
 const origin=[startRecordColumn*16,startRecordRow*16],width=recordWidth*16+1,depth=recordHeight*16+1,heights=Buffer.alloc(width*depth*2),seen=new Uint8Array(width*depth),seams=[];
 for(const c of chunks)for(let z=0;z<17;z++)for(let x=0;x<17;x++){
  const i=(c.metadata.origin[1]-origin[1]+z)*width+c.metadata.origin[0]-origin[0]+x,h=c.heights.readUInt16LE((z*17+x)*2);
  if(seen[i]&&heights.readUInt16LE(i*2)!==h)throw Error('Stored height seam mismatch');heights.writeUInt16LE(h,i*2);seen[i]++;
 }
 if(seen.some(v=>v===0))throw Error('Region contains a gap');
 for(let a=0;a<chunks.length;a++)for(let b=a+1;b<chunks.length;b++){
  let p=chunks[a],q=chunks[b],axis;
  if(p.metadata.origin[1]===q.metadata.origin[1]&&Math.abs(p.metadata.origin[0]-q.metadata.origin[0])===16)axis=0;
  else if(p.metadata.origin[0]===q.metadata.origin[0]&&Math.abs(p.metadata.origin[1]-q.metadata.origin[1])===16)axis=1;else continue;
  if(p.metadata.origin[axis]>q.metadata.origin[axis])[p,q]=[q,p];
  const first=Buffer.alloc(34),second=Buffer.alloc(34);let packedEqual=0;
  for(let i=0;i<17;i++){const pi=axis===0?i*17+16:16*17+i,qi=axis===0?i*17:i;first.writeUInt16LE(p.heights.readUInt16LE(pi*2),i*2);second.writeUInt16LE(q.heights.readUInt16LE(qi*2),i*2);if(p.packed.subarray(pi*8,pi*8+8).equals(q.packed.subarray(qi*8,qi*8+8)))packedEqual++;}
  if(!first.equals(second))throw Error('Stored height seam mismatch');seams.push({records:[p.metadata.record_index,q.metadata.record_index],axis:axis===0?'column':'row',height_comparisons:17,height_u16le_sha256:sha256(first),opposite_height_u16le_sha256:sha256(second),full_packed_samples_equal:packedEqual});
 }
 if(seams.length!==(recordWidth-1)*recordHeight+(recordHeight-1)*recordWidth)throw Error('Missing shared edge');
 let min=65535,max=0;for(let i=0;i<width*depth;i++){const h=heights.readUInt16LE(i*2);min=Math.min(min,h);max=Math.max(max,h);}
 return {heights,packed_records:chunks,metadata:{schema_version:1,selection:{kind:'physical_record_grid',startRecordRow,startRecordColumn,recordWidth,recordHeight,index_formula:'column * splitZ + row; each stored origin independently checked'},origin,global_source_sample_origin:origin,width,depth,unique_points:width*depth,duplicated_source_occurrences:seen.reduce((n,v)=>n+v-1,0),min,max,records:chunks.map(c=>c.metadata),seams,stored_heights_sha256:sha256(heights),runtime_edge_patch_applied:false,limitations:['Only stored u16 heights deduplicated; full packed 8-byte records are preserved separately per physical record without merge','Physical records, not record_order runtime ownership','Original topology/materials and original runtime seam patch remain unresolved']}};
}
export function buildPackedTerrainRecordOutputs(records){
 if(!Array.isArray(records)||records.length===0)throw Error('Missing packed terrain records');
 const files={},pointRecords=[];
 for(const record of records){
  const m=record?.metadata,packed=record?.packed;
  if(!m||!Buffer.isBuffer(packed)||!Number.isInteger(m.record_index)||!Array.isArray(m.origin)||m.origin.length!==2||!Number.isInteger(m.width)||!Number.isInteger(m.depth)||!m.source_points||packed.length!==m.width*m.depth*8||m.source_points.bytes!==packed.length||sha256(packed)!==m.source_points.sha256)throw Error('Invalid packed terrain record');
  const name=`terrain-record-${m.record_index}-points8.bin`;
  if(files[name])throw Error('Duplicate packed terrain record');
  files[name]=Buffer.from(packed);
  pointRecords.push({record_index:m.record_index,origin:[...m.origin],point_count:m.width*m.depth,point_stride_bytes:8,source_file_range:{offset:m.source_points.offset,bytes:m.source_points.bytes},source_sha256:m.source_points.sha256,output:{name,bytes:packed.length,sha256:sha256(files[name])}});
 }
 return {files,point_records:pointRecords};
}
export async function importSandyRegion(extractRoot,output,selection){
 const project=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../..'),privateRoot=path.join(project,'assets/imported_private'),out=path.resolve(output),realProject=await fs.realpath(project),realPrivate=await fs.realpath(privateRoot),extract=await fs.realpath(extractRoot);
 const contained=(r,p)=>{const v=path.relative(r,p);return v===''||(!v.startsWith('..'+path.sep)&&v!=='..'&&!path.isAbsolute(v));};
 if(!contained(realProject,realPrivate)||path.dirname(out)!==privateRoot||contained(extract,out))throw Error('Output must be a fresh direct child of private project root');
 const world=await readContained(extract,'GAME DATA/SAVED WORLDS/SANDY.WRL'),terrain=await readContained(extract,'GAME DATA/EDITOR GEN/TERRAIN/SANDY ISLAND/TERRDATA.TDF');
 verifySource(world.data,{bytes:496908,sha256:'5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'});verifySource(terrain.data,{bytes:4067360,sha256:'e91195a8d04cad58a9ba84e13f6b440d16cd3e89fef7f43b84fe1426b8dd08d2'});
 const layout=inspectTdfSections(terrain.data,{splitX:32,splitZ:32}),chunk=snapshotTerrainRegion(terrain.data,layout,selection),payload=world.data.subarray(182232,182588),quaternion=[64,68,72,76].map(o=>payload.readFloatLE(o));
 if(quaternion.some((v,i)=>v!==[0,0,0,1][i]))throw Error('Nonidentity source rotation unsupported');
 const scale=[payload.readFloatLE(224),Math.fround(payload.readFloatLE(228)*terrain.data.readFloatLE(16)),payload.readFloatLE(232)],translation=[52,56,60].map(o=>payload.readFloatLE(o));
 const mesh=terrainPreviewMesh({heights:chunk.heights,width:chunk.metadata.width,depth:chunk.metadata.depth,origin:chunk.metadata.origin,grid:[layout.header.width_raw,layout.header.depth_raw],scale,translation});
 const bounds=mesh.vertices.reduce((b,v)=>({min:v.map((n,i)=>Math.min(n,b.min[i])),max:v.map((n,i)=>Math.max(n,b.max[i]))}),{min:[Infinity,Infinity,Infinity],max:[-Infinity,-Infinity,-Infinity]});
 const mapping={profile:mesh.profile,physical_units:'UNRESOLVED',source_axes_to_preview:'identity diagnostic profile; original Godot axis parity unverified',global_source_sample_origin:chunk.metadata.origin,region_origin_subtracted:false,grid_center_sample:[256,256],formula:'preview=( (globalSampleX-256)*scale.x+translation.x, storedU16*scale.y+translation.y, (globalSampleZ-256)*scale.z+translation.z )',scale,translation,quaternion,provenance:{world_payload_offset:182232,world_payload_bytes:356,world_payload_sha256:sha256(payload),translation_offsets:[52,56,60],quaternion_offsets:[64,68,72,76],terrain_scale_offsets:[224,228,232],tdf_height_factor_offset:16,tdf_height_factor:terrain.data.readFloatLE(16),y_scale_product:'float32(payload+228 * TDF+16)'}};
 const metadata={...chunk.metadata,source_transform:mapping,source_sample_bounds:{min:chunk.metadata.origin,max:[chunk.metadata.origin[0]+chunk.metadata.width-1,chunk.metadata.origin[1]+chunk.metadata.depth-1],stored_height_range:[chunk.metadata.min,chunk.metadata.max]},preview_aabb:bounds,mesh_summary:{vertices:mesh.vertices.length,triangles:mesh.indices.length/3,winding:mesh.winding,topology:mesh.topology}};
 const files={'terrain-region.json':Buffer.from(JSON.stringify(metadata,null,2)+'\n'),'terrain-heights.u16le':chunk.heights,'mesh-data.json':Buffer.from(JSON.stringify(mesh)+'\n')};
  const packed=buildPackedTerrainRecordOutputs(chunk.packed_records);Object.assign(files,packed.files);
 const manifest={schema_version:1,status:'ORIGINAL_STORED_HEIGHTS_PROVISIONAL_REGION_MESH',sources:[world.source,terrain.source],selection:metadata.selection,source_sample_bounds:metadata.source_sample_bounds,preview_mapping:mapping,preview_aabb:bounds,complete_world:false,original_topology_verified:false,original_material_verified:false,point_records:packed.point_records,files:Object.entries(files).map(([name,b])=>({name,bytes:b.length,sha256:sha256(b)}))};
 await fs.mkdir(out);for(const[n,b]of Object.entries(files))await fs.writeFile(path.join(out,n),b,{flag:'wx'});await fs.writeFile(path.join(out,'manifest.json'),JSON.stringify(manifest,null,2)+'\n',{flag:'wx'});for(const f of manifest.files)verifySource(await fs.readFile(path.join(out,f.name)),f);return{manifest,metadata};
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const a=process.argv.slice(2),keys=['--extract-root','--output','--start-row','--start-column','--width','--height'];if(a.length!==12||keys.some((k,i)=>a[i*2]!==k)||a.slice(5).filter((_,i)=>i%2===0).some(v=>!/^\d+$/.test(v)))throw Error('Usage: --extract-root PATH --output PATH --start-row N --start-column N --width 2..32 --height 2..32');
 const r=await importSandyRegion(a[1],a[3],{startRecordRow:Number(a[5]),startRecordColumn:Number(a[7]),recordWidth:Number(a[9]),recordHeight:Number(a[11])});console.log(JSON.stringify({points:r.metadata.unique_points,seams:r.metadata.seams.length,...r.metadata.mesh_summary,aabb:r.metadata.preview_aabb}));
}
