import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {snapshotTerrainRecord,sha256,verifySource} from './snapshot_terrain_record.mjs';
import {inspectTdfSections} from './inspect_tdf_sections.mjs';
import {terrainPreviewMesh} from './terrain_preview_mesh.mjs';
import {readContained} from './import_sandy_material_references.mjs';
export function snapshotTerrainNeighborhood(data,layout,indices){
 if(!Array.isArray(indices)||indices.length!==4||new Set(indices).size!==4)throw Error('Select four distinct records');
 const chunks=indices.map(index=>snapshotTerrainRecord(data,layout,index));
 if(chunks.some(c=>c.metadata.width!==17||c.metadata.depth!==17))throw Error('Expected 17 by 17 records');
 const xs=[...new Set(chunks.map(c=>c.metadata.origin[0]))].sort((a,b)=>a-b),zs=[...new Set(chunks.map(c=>c.metadata.origin[1]))].sort((a,b)=>a-b);
 if(xs.length!==2||zs.length!==2||xs[1]-xs[0]!==16||zs[1]-zs[0]!==16||new Set(chunks.map(c=>c.metadata.origin.join(','))).size!==4)throw Error('Records do not form adjacent two by two neighborhood');
 const origin=[xs[0],zs[0]],width=33,depth=33,heights=Buffer.alloc(width*depth*2),seen=new Uint8Array(width*depth),seams=[];
 for(const c of chunks){for(let z=0;z<17;z++)for(let x=0;x<17;x++){const i=(c.metadata.origin[1]-origin[1]+z)*width+c.metadata.origin[0]-origin[0]+x,h=c.heights.readUInt16LE((z*17+x)*2);if(seen[i]&&heights.readUInt16LE(i*2)!==h)throw Error('Stored height seam mismatch');heights.writeUInt16LE(h,i*2);seen[i]++;}}
 if(seen.some(v=>v===0))throw Error('Neighborhood contains a gap');
 for(let a=0;a<chunks.length;a++)for(let b=a+1;b<chunks.length;b++){
  let p=chunks[a],q=chunks[b],axis;
  if(p.metadata.origin[1]===q.metadata.origin[1]&&Math.abs(p.metadata.origin[0]-q.metadata.origin[0])===16)axis=0;
  else if(p.metadata.origin[0]===q.metadata.origin[0]&&Math.abs(p.metadata.origin[1]-q.metadata.origin[1])===16)axis=1;else continue;
  if(p.metadata.origin[axis]>q.metadata.origin[axis])[p,q]=[q,p];
  const first=Buffer.alloc(34),second=Buffer.alloc(34);let packedEqual=0;
  for(let i=0;i<17;i++){const pi=axis===0?i*17+16:16*17+i,qi=axis===0?i*17:i;first.writeUInt16LE(p.heights.readUInt16LE(pi*2),i*2);second.writeUInt16LE(q.heights.readUInt16LE(qi*2),i*2);if(p.packed.subarray(pi*8,pi*8+8).equals(q.packed.subarray(qi*8,qi*8+8)))packedEqual++;}
  if(!first.equals(second))throw Error('Stored height seam mismatch');
  seams.push({records:[p.metadata.record_index,q.metadata.record_index],axis:axis===0?'column':'row',height_comparisons:17,height_u16le_sha256:sha256(first),opposite_height_u16le_sha256:sha256(second),full_packed_samples_equal:packedEqual});
 }
 if(seams.length!==4)throw Error('Expected four shared edges');
 let min=65535,max=0;for(let i=0;i<width*depth;i++){const h=heights.readUInt16LE(i*2);min=Math.min(min,h);max=Math.max(max,h);}
 return {heights,metadata:{schema_version:1,origin,width,depth,unique_points:width*depth,duplicated_source_occurrences:seen.reduce((n,v)=>n+v-1,0),min,max,records:chunks.map(c=>c.metadata),seams,stored_heights_sha256:sha256(heights),runtime_edge_patch_applied:false,limitations:['Only height words are deduplicated; remaining packed point bytes retain record-specific semantics','Original Mip0 topology and material texture binding remain unresolved']}};
}
const inside=(r,p)=>{const v=path.relative(r,p);return v===''||(!v.startsWith('..'+path.sep)&&v!=='..'&&!path.isAbsolute(v));};
export async function importSandyNeighborhood(extractRoot,output){
 const project=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../..'),privateRoot=path.join(project,'assets/imported_private'),out=path.resolve(output),realProject=await fs.realpath(project),realPrivate=await fs.realpath(privateRoot),extract=await fs.realpath(extractRoot);
 if(!inside(realProject,realPrivate)||path.dirname(out)!==privateRoot||inside(extract,out))throw Error('Output must be a fresh direct child of private project root');
 const world=await readContained(extract,'GAME DATA/SAVED WORLDS/SANDY.WRL'),terrain=await readContained(extract,'GAME DATA/EDITOR GEN/TERRAIN/SANDY ISLAND/TERRDATA.TDF');
 verifySource(world.data,{bytes:496908,sha256:'5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'});verifySource(terrain.data,{bytes:4067360,sha256:'e91195a8d04cad58a9ba84e13f6b440d16cd3e89fef7f43b84fe1426b8dd08d2'});
 const layout=inspectTdfSections(terrain.data,{splitX:32,splitZ:32}),chunk=snapshotTerrainNeighborhood(terrain.data,layout,[528,529,560,561]),payload=world.data.subarray(182232,182232+356),quaternion=[64,68,72,76].map(o=>payload.readFloatLE(o));
 if(quaternion.some((v,i)=>v!==[0,0,0,1][i]))throw Error('Nonidentity source rotation unsupported');
 const scale=[payload.readFloatLE(224),Math.fround(payload.readFloatLE(228)*terrain.data.readFloatLE(16)),payload.readFloatLE(232)],translation=[52,56,60].map(o=>payload.readFloatLE(o));
 const mesh=terrainPreviewMesh({heights:chunk.heights,width:33,depth:33,origin:chunk.metadata.origin,grid:[layout.header.width_raw,layout.header.depth_raw],scale,translation});
 const metadata={...chunk.metadata,source_transform:{payload_offset:182232,payload_sha256:sha256(payload),translation,quaternion,scale,tdf_height_factor:terrain.data.readFloatLE(16),profile:mesh.profile,physical_units:'UNRESOLVED'},mesh_summary:{vertices:mesh.vertices.length,triangles:mesh.indices.length/3,winding:mesh.winding,topology:mesh.topology}};
 const files={'terrain-neighborhood.json':Buffer.from(JSON.stringify(metadata,null,2)+'\n'),'terrain-heights.u16le':chunk.heights,'mesh-data.json':Buffer.from(JSON.stringify(mesh)+'\n')};
 const manifest={schema_version:1,status:'ORIGINAL_STORED_HEIGHTS_PROVISIONAL_MESH',sources:[world.source,terrain.source],selected_records:[528,529,560,561],complete_world:false,original_topology_verified:false,original_material_verified:false,files:Object.entries(files).map(([name,b])=>({name,bytes:b.length,sha256:sha256(b)}))};
 await fs.mkdir(out);for(const[n,b]of Object.entries(files))await fs.writeFile(path.join(out,n),b,{flag:'wx'});await fs.writeFile(path.join(out,'manifest.json'),JSON.stringify(manifest,null,2)+'\n',{flag:'wx'});for(const f of manifest.files)verifySource(await fs.readFile(path.join(out,f.name)),f);return {manifest,metadata};
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){const a=process.argv.slice(2);if(a.length!==4||a[0]!=='--extract-root'||a[2]!=='--output')throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE');const r=await importSandyNeighborhood(a[1],a[3]);console.log(JSON.stringify({output:a[3],points:r.metadata.unique_points,seams:r.metadata.seams.length,...r.metadata.mesh_summary}));}
