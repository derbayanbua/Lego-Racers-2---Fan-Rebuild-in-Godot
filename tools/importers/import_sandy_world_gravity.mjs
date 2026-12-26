import fs from 'node:fs/promises';import path from 'node:path';import{fileURLToPath}from'node:url';
import{inspectWorld}from'./inspect_world.mjs';import{buildSandyTrack2Ambient,sha,WORLD_SHA,EXE_SHA}from'./import_sandy_track2_ambient.mjs';
const f=Math.fround;
export function buildSandyWorldGravity(world,exe){
 buildSandyTrack2Ambient(world,exe);const pe=exe.readUInt32LE(60),op=pe+24,base=exe.readUInt32LE(op+28),ss=op+exe.readUInt16LE(pe+20);
 const at=va=>{for(let i=0;i<exe.readUInt16LE(pe+6);i++){const s=ss+i*40,r=exe.readUInt32LE(s+12),n=exe.readUInt32LE(s+16);if(va-base>=r&&va-base<r+n)return exe.readUInt32LE(s+20)+va-base-r;}throw Error('Unmapped gravity consumer');};
 for(const[va,hex]of [[0x4a71b2,'8b473450e865eeffff'],[0x4a6020,'d9442404d8357c5353008b442404a3cc905700d91d18915700'],[0x4a668a,'d905cc905700d88920010000'],[0x4a669a,'d88100010000d99900010000'],[0x4a6859,'d88e00010000d886ac000000d99eac000000'],[0x4a64eb,'d88eac000000d99ec4000000']])if(exe.subarray(at(va),at(va)+hex.length/2).toString('hex')!==hex)throw Error('Gravity source differs '+va.toString(16));
 const records=inspectWorld(world).records.filter(r=>r.className==='cWorldProperties');if(records.length!==1||records[0].offset!==101608||records[0].payloadLength!==56)throw Error('Unsupported world properties');
 const r=records[0],g=world.readFloatLE(r.payloadOffset+52);if(!Number.isFinite(g)||g!==-19)throw Error('Unsupported source gravity');
 return {schema_version:1,status:'SOURCE_SANDY_WORLD_GRAVITY',source_world_sha256:WORLD_SHA,source_executable_sha256:EXE_SHA,source_record_offset:r.offset,source_payload_sha256:sha(world.subarray(r.payloadOffset,r.payloadOffset+56)),source_gravity:g,source_force_consumer_verified:true,source_damping_included:false,original_units_verified:false,scope:'Original signed gravity force component only. Rebuild axes, mass selection, velocity/time mapping, integration and magnitude override remain explicit; source gravity/331 damping and other forces excluded.'};
}
export function momentumGravityStep(velocity,g,delta,mass){
 if(![velocity,g,delta,mass].every(Number.isFinite)||delta<0||mass<=0)throw Error('Invalid gravity step');const m=f(mass),v=f(velocity),sg=f(g),dt=f(delta);if(m<=0||![m,v,sg,dt].every(Number.isFinite))throw Error('Unsupported f32 input');
 const inverse=f(1/m),momentum=f(v*m),force=f(sg*m),next=f(momentum+force*dt),out=f(next*inverse);if(![inverse,momentum,force,next,out].every(Number.isFinite))throw Error('Gravity arithmetic overflow');return {velocity_y:out,momentum_y:next,force_y:force,inverse_mass:inverse};
}
export async function importSandyWorldGravity(){
 const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../..'),data=buildSandyWorldGravity(await fs.readFile(path.join(root,'work/extracted/GAME DATA/SAVED WORLDS/SANDY.WRL')),await fs.readFile(path.join(root,'work/binary/LEGO Racers 2.exe'))),payload=Buffer.from(JSON.stringify(data,null,2)+'\n'),manifest={schema_version:1,status:data.status,source_world_sha256:WORLD_SHA,source_executable_sha256:EXE_SHA,files:[{name:'gravity.json',bytes:payload.length,sha256:sha(payload)}]},bytes=Buffer.from(JSON.stringify(manifest,null,2)+'\n');
 const out=path.join(root,'assets/imported_private/sandy-world-gravity-v1');await fs.mkdir(out);await fs.writeFile(path.join(out,'gravity.json'),payload,{flag:'wx'});await fs.writeFile(path.join(out,'manifest.json'),bytes,{flag:'wx'});return {manifest_sha256:sha(bytes),payload_sha256:sha(payload),...data};
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url))console.log(JSON.stringify(await importSandyWorldGravity()));
