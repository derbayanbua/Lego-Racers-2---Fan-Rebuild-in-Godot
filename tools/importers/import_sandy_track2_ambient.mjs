import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {inspectWorld} from './inspect_world.mjs';
export const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420';
export const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8';
export const sha=b=>crypto.createHash('sha256').update(b).digest('hex');
export function buildSandyTrack2Ambient(world,exe){
 if(sha(world)!==WORLD_SHA||sha(exe)!==EXE_SHA)throw Error('Unsupported pinned ambient sources');
 const pe=exe.readUInt32LE(60),op=pe+24,base=exe.readUInt32LE(op+28),sections=op+exe.readUInt16LE(pe+20);
 const offset=va=>{for(let i=0;i<exe.readUInt16LE(pe+6);i++){const s=sections+i*40,rv=exe.readUInt32LE(s+12),len=exe.readUInt32LE(s+16);if(va-base>=rv&&va-base<rv+len)return exe.readUInt32LE(s+20)+va-base-rv;}throw Error('Unmapped source address');};
 const expect=(va,hex)=>{if(exe.subarray(offset(va),offset(va)+hex.length/2).toString('hex')!==hex)throw Error('Source consumer differs');};
 // Named Static/Track %d pushes, actual named-mask lookup, bit test, activation callback.
 expect(0x409a25,'6a016844e85300');expect(0x409a6b,'a1c0e35300');expect(0x409a74,'8b4810516838e85300');expect(0x409ab3,'6a0052');
 expect(0x49b45c,'8b3b8b4f08c1e90551');expect(0x49b472,'8b178bcfff5210');
 expect(0x50017e,'8d7b58b90e000000f3a5c70384055300');expect(0x4bedb7,'8a818c0000008a918d000000');expect(0x4dff70,'50688b0000008b1151ff92c8000000');
 const parsed=inspectWorld(world),layers=parsed.records.filter(r=>r.className==='cLayerManager');
 if(layers.length!==1||layers[0].payloadLength!==1320)throw Error('Unexpected layer manager');
 const lp=layers[0].payloadOffset;
 const scopes=['Static','Track 2'].map(name=>{
  const matches=[];
  for(let i=0;i<10;i++){const at=lp+0x438+i*24,raw=world.subarray(at,at+24),z=raw.indexOf(0);if(z<0)throw Error('Unterminated source scope');if(raw.toString('ascii',0,z)===name)matches.push(i);}
  if(matches.length!==1)throw Error('Ambiguous source scope');
  const at=lp+0x2f8+matches[0]*32;
  return {name,slot:matches[0],membership_bits:Array.from({length:256},(_,i)=>i).filter(i=>(world[at+(i>>>3)]&(1<<(i&7)))!==0)};
 });
 const accepted=new Set(scopes.flatMap(s=>s.membership_bits));
 const ambient=parsed.records.filter(r=>r.className==='cAmbientLight');
 const selected=ambient.filter(r=>accepted.has((world.readUInt32LE(r.payloadOffset)>>>5)&255));
 if(ambient.length!==7||selected.length!==1||selected[0].offset!==142652||selected[0].payloadLength!==56)throw Error('Unsupported ambient selection');
 const r=selected[0],rgba=Array.from(world.subarray(r.payloadOffset+52,r.payloadOffset+56));
 const scale=exe.readFloatLE(offset(0x53590c));
 return {schema_version:1,status:'SOURCE_TRACK2_AMBIENT_RGBA',source_world_sha256:WORLD_SHA,source_executable_sha256:EXE_SHA,source_layer_manager_record_offset:layers[0].offset,source_scopes:scopes,source_ambient_record_count:ambient.length,selected_record_count:1,source_record_offset:r.offset,source_payload_sha256:sha(world.subarray(r.payloadOffset,r.payloadOffset+r.payloadLength)),source_prefix_u32:world.readUInt32LE(r.payloadOffset),source_layer_index:(world.readUInt32LE(r.payloadOffset)>>>5)&255,source_rgba_bytes:rgba,source_rgba_f32:rgba.map(v=>Math.fround(v*scale)),source_activation_verified:true,original_shading_verified:false,scope:'Original Static + Track 2 named-layer ambient selection and RGB only; Godot shading, energy, IBL, tonemap and display parity are not established.'};
}
export async function importSandyTrack2Ambient(){
 const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../..');
 const result=buildSandyTrack2Ambient(await fs.readFile(path.join(root,'work/extracted/GAME DATA/SAVED WORLDS/SANDY.WRL')),await fs.readFile(path.join(root,'work/binary/LEGO Racers 2.exe')));
 const payload=Buffer.from(JSON.stringify(result,null,2)+'\n');
 const manifest={schema_version:1,status:'SOURCE_TRACK2_AMBIENT_RGBA',source_world_sha256:WORLD_SHA,source_executable_sha256:EXE_SHA,files:[{name:'ambient.json',bytes:payload.length,sha256:sha(payload)}]};
 const out=path.join(root,'assets/imported_private/sandy-track2-ambient-v1');
 await fs.mkdir(out); // Fresh cache only; never overwrite an earlier build's source cache.
 await fs.writeFile(path.join(out,'ambient.json'),payload,{flag:'wx'});
 const data=Buffer.from(JSON.stringify(manifest,null,2)+'\n');await fs.writeFile(path.join(out,'manifest.json'),data,{flag:'wx'});
 return {manifest_sha256:sha(data),payload_sha256:sha(payload),...result};
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url))console.log(JSON.stringify(await importSandyTrack2Ambient()));
