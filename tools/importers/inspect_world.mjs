import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
export function inspectWorld(data){
 if(!Buffer.isBuffer(data)||data.length<8||data.toString('ascii',0,4)!=='RC2W')throw Error('Invalid RC2W header');
 const version=data.readUInt32LE(4);if(version!==11)throw Error('Unsupported RC2W version '+version);
 const records=[];const classes={};let offset=8;
 while(offset<data.length){
  if(offset+36>data.length||data.toString('ascii',offset,offset+4)!=='OBMG')throw Error('Invalid/truncated OBMG at '+offset);
  const nameBytes=data.subarray(offset+4,offset+28);const zero=nameBytes.indexOf(0);if(zero<1)throw Error('Class name is not terminated');
  const className=nameBytes.toString('ascii',0,zero);if(!/^[A-Za-z_][A-Za-z0-9_]*$/.test(className))throw Error('Invalid class name');
  const unknownField28=data.readUInt32LE(offset+28),payloadLength=data.readUInt32LE(offset+32),end=offset+36+payloadLength;
  if(end>data.length)throw Error('Payload out of bounds');
  records.push({offset,className,unknownField28,payloadOffset:offset+36,payloadLength});
  classes[className]=(classes[className]??0)+1;offset=end;
 }
 return {format:'RC2W',version,bytes:data.length,sha256:crypto.createHash('sha256').update(data).digest('hex'),recordCount:records.length,classes,records,semantics:'Object record framing only. Payload field meanings, geometry and gameplay are not yet verified.'};
}
if(typeof process!=='undefined'&&process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 if(process.argv.length!==3)throw Error('Usage: node tools/importers/inspect_world.mjs FILE.wrl (JSON stdout)');
 console.log(JSON.stringify(inspectWorld(await fs.readFile(process.argv[2])),null,2));
}
