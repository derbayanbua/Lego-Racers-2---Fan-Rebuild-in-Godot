import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {inspectWorld} from './inspect_world.mjs';
const hash=b=>crypto.createHash('sha256').update(b).digest('hex');
export function safeRelativeReference(value){
 if(typeof value!=='string'||!value||value.includes('\0')||value.includes(':')||value.startsWith('/')||value.startsWith('\\'))throw Error('Unsafe relative reference');
 const parts=value.replaceAll('\\','/').split('/');
 if(parts.some(p=>!p||p==='.'||p==='..'))throw Error('Unsafe relative reference');
 return parts.join('/');
}
export function uniqueTextureCandidate(names,name){safeRelativeReference(name);if(name.includes('/')||name.includes('\\'))throw Error('Candidate must be a basename');const matches=names.filter(n=>n.toUpperCase()===name.toUpperCase());if(matches.length!==1)throw Error('Missing or ambiguous texture candidate');return matches[0];}
function text24(data,at){const end=data.indexOf(0,at);if(end<at||end>=at+24)throw Error('Unterminated name slot');const name=data.toString('ascii',at,end);if(!/^[\x20-\x7e]*$/.test(name))throw Error('Non-ASCII name slot');return name;}
export function terrainSurfaceReferences(terrainPayload,surfacePayload,record){
 if(!Buffer.isBuffer(terrainPayload)||terrainPayload.length!==356||!Buffer.isBuffer(surfacePayload)||surfacePayload.length!==2868||!Buffer.isBuffer(record)||record.length!==288)throw Error('Unsupported payload schema');
 const result=[];for(let slot=0;slot<4;slot++){
  const local=record.readInt8(0x118+slot);if(local===-1)break;
  if(local<0||local>=16)throw Error('Terrain material slot outside mapping');
  const surfaceId=terrainPayload.readUInt32LE(0x124+local*4);if(surfaceId>=64)throw Error('Surface ID outside name table');
  const nameOffset=1332+surfaceId*24,name=text24(surfacePayload,nameOffset);
  result.push({slot,local_material_index:local,surface_id:surfaceId,terrain_mapping_offset:0x124+local*4,surface_name_offset:nameOffset,surface_name:name,
   name_schema:'OBSERVED_64_X_24_BYTE_NAMES_AT_1332',
   texture_candidate:/^texture[0-9]+$/i.test(name)?name.toUpperCase()+'.MIP':null,
   texture_binding:'NAME_MATCH_CANDIDATE_NOT_LOADER_PROVEN'});
 }return result;
}
const inside=(root,p)=>{const r=path.relative(root,p);return r===''||(!r.startsWith('..'+path.sep)&&r!=='..'&&!path.isAbsolute(r));};
export async function readContained(root,relative){const normalized=safeRelativeReference(relative),realRoot=await fs.realpath(root),file=await fs.realpath(path.join(realRoot,normalized));if(!inside(realRoot,file))throw Error('Reference escapes extraction root');const data=await fs.readFile(file);return {data,source:{path:normalized,bytes:data.length,sha256:hash(data)}};}
export async function importSandyReferences(extractRoot,output){
 const project=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../..'),privateRoot=path.join(project,'assets/imported_private');
 const out=path.resolve(output),extract=await fs.realpath(extractRoot);
 if(!inside(privateRoot,out)||out===privateRoot||inside(extract,out))throw Error('Output must be a separate private project bundle');
 const world=await readContained(extract,'GAME DATA/SAVED WORLDS/SANDY.WRL'),terrain=await readContained(extract,'GAME DATA/EDITOR GEN/TERRAIN/SANDY ISLAND/TERRDATA.TDF');
 if(world.source.sha256!=='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'||terrain.source.sha256!=='e91195a8d04cad58a9ba84e13f6b440d16cd3e89fef7f43b84fe1426b8dd08d2')throw Error('Unsupported Sandy source hash');
 const index=inspectWorld(world.data),tr=index.records.filter(r=>r.className==='cLegoTerrain'),sr=index.records.filter(r=>r.className==='cSurfaceManager');
 if(tr.length!==1||sr.length!==1||tr[0].payloadOffset!==182232||sr[0].payloadOffset!==205644)throw Error('Sandy object framing differs');
 const tp=world.data.subarray(tr[0].payloadOffset,tr[0].payloadOffset+tr[0].payloadLength),sp=world.data.subarray(sr[0].payloadOffset,sr[0].payloadOffset+sr[0].payloadLength),recordOffset=3563552+528*288,record=terrain.data.subarray(recordOffset,recordOffset+288);
 const directory='GAME DATA/EDITOR GEN/TERRAIN/SANDY ISLAND',names=await fs.readdir(path.join(extract,directory));const refs=terrainSurfaceReferences(tp,sp,record);for(const ref of refs){if(ref.texture_candidate){const r=await readContained(extract,directory+'/'+uniqueTextureCandidate(names,ref.texture_candidate));ref.texture_source=r.source;ref.texture_source.header_hex=r.data.subarray(0,Math.min(32,r.data.length)).toString('hex');}}
 const manifest={schema_version:1,status:'SOURCE_REFERENCES_IMPORTED_PIXELS_NOT_DECODED',sources:[world.source,terrain.source],terrain_payload:{...tr[0],sha256:hash(tp)},surface_payload:{...sr[0],sha256:hash(sp)},terrain_record:{index:528,offset:recordOffset,bytes:288,sha256:hash(record)},references:refs,limitations:['Surface name layout observed; renderer binding not yet proven','No MIP pixel decoding, no original texture material rendered','No material physics attributes inferred from names']};
 const realPrivate=await fs.realpath(privateRoot),realProject=await fs.realpath(project);if(!inside(realProject,realPrivate)||path.dirname(out)!==privateRoot)throw Error('Output must be a direct child of private project root');
 await fs.mkdir(out);await fs.writeFile(path.join(out,'manifest.json'),JSON.stringify(manifest,null,2)+'\n',{flag:'wx'});return manifest;
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const args=process.argv.slice(2);if(args.length!==4||args[0]!=='--extract-root'||args[2]!=='--output')throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE');
 const result=await importSandyReferences(args[1],args[3]);console.log(JSON.stringify({references:result.references.length,pixels_decoded:false}));
}
