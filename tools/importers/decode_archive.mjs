import fs from 'node:fs/promises';
import path from 'node:path';
import {inspectBuffers} from './inspect_archive.mjs';
export const BLOCK_SIZE=0x20000;
// Port of locally inspected FUN_004e7bb0; loader FUN_004a4930.
export function decodePayload(input,maxOutput=BLOCK_SIZE){
  if(!Buffer.isBuffer(input))throw new Error('Expected Buffer');
  const output=Buffer.alloc(maxOutput);let pos=0,written=0,control=0,bits=0;
  const byte=()=>{if(pos>=input.length)throw new Error('Truncated payload');return input[pos++];};
  const u16=()=>byte()|(byte()<<8);
  const bit=()=>{if(!bits){if(pos+4>input.length)throw new Error('Truncated control word');control=input.readUInt32LE(pos);pos+=4;bits=32;}const b=control&1;control>>>=1;bits--;return b;};
  const copy=(distance,length)=>{if(distance>=0 || written+distance<0)throw new Error('Invalid backreference');if(written+length>maxOutput)throw new Error('Decoded output exceeds limit');for(let i=0;i<length;i++){output[written]=output[written+distance];written++;}};
  while(true){
    if(!bit()){if(written>=maxOutput)throw new Error('Decoded output exceeds limit');output[written++]=byte();continue;}
    if(!bit()){const distance=byte()-256;const length=2+2*bit()+bit();copy(distance,length);continue;}
    const word=u16();let distance=(word>>>3)-8192,length=word&7;
    if(length)length+=2;
    else{const extra=byte();if(extra&128)distance-=8192;const extended=extra&127;if(extended===1)return {data:output.subarray(0,written),consumed:pos};length=extended===0?u16():extended+2;}
    if(length)copy(distance,length);
  }
}
export function decodeArchive(filelist,compression,container){
  const report=inspectBuffers(filelist,compression,container);
  const decoded=[];
  for(const block of report.blocks){
    let data;
    if(block.paddedLength>=BLOCK_SIZE){if(block.physicalOffset+BLOCK_SIZE>container.length)throw new Error('Raw block truncated');data=container.subarray(block.physicalOffset,block.physicalOffset+BLOCK_SIZE);}
    else{
      const start=block.physicalOffset+block.paddedLength-block.payloadLength;
      data=decodePayload(container.subarray(start,start+block.payloadLength)).data;
    }
    if(block.index<report.blocks.length-1 && data.length!==BLOCK_SIZE)throw new Error('Unexpected decoded block size '+block.index+': '+data.length);
    decoded.push(data);
  }
  const data=Buffer.concat(decoded);
  if(data.length<report.summary.logicalExtent)throw new Error('Decoded data does not cover FILELIST ranges');
  return {data,report};
}
export async function extractArchive({source,destination,paths}){
  const root=await fs.realpath(source),target=path.resolve(destination);
  const inside=(a,b)=>{const r=path.relative(a,b);return !r||(!r.startsWith('..'+path.sep)&&r!=='..'&&!path.isAbsolute(r));};
  if(inside(root,target))throw new Error('Destination inside source');
  // Existing parent prevents following newly created source-pointing parent chains.
  const realParent=await fs.realpath(path.dirname(target));
  if(inside(root,realParent))throw new Error('Destination parent inside source');
  const resolvedTarget=path.join(realParent,path.basename(target));
  await fs.mkdir(resolvedTarget,{recursive:false}); // new exclusive directory; existing paths rejected
  const buffers=await Promise.all(['FILELIST.INF','COMPRESS.INF','GAMEDATA.GTC'].map(n=>fs.readFile(path.join(root,n))));
  const {data,report}=decodeArchive(...buffers);const extracted=[];
  for(const entry of report.entries){
    if(paths&&!paths.includes(entry.path))continue;
    const output=path.resolve(resolvedTarget,...entry.normalizedPath.split('/'));
    if(!inside(resolvedTarget,output))throw new Error('Extraction escaped destination');
    await fs.mkdir(path.dirname(output),{recursive:true});
    await fs.writeFile(output,data.subarray(entry.logicalOffset,entry.logicalEnd),{flag:'wx'});
    extracted.push({path:entry.path,bytes:entry.length});
  }
  return {decodedBytes:data.length,blocks:report.blocks.length,extracted};
}
