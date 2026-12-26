import fs from 'node:fs/promises';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
const sha256=b=>createHash('sha256').update(b).digest('hex');
export function decodeExtended80(b){
 if(b.length!==10)throw new Error('Extended80 needs 10 bytes');
 const word=b.readUInt16BE(0),exponent=word&0x7fff,mantissa=b.readBigUInt64BE(2);
 if(exponent===0x7fff)throw new Error('Nonfinite extended80');
 if(exponent===0 && mantissa===0n)return (word&0x8000)?-0:0;
 if(exponent!==0 && (mantissa>>63n)!==1n)throw new Error('Unnormal extended80');
 const value=Number(mantissa)*Math.pow(2,(exponent===0?1:exponent)-16383-63);
 return (word&0x8000)?-value:value;
}
export function parseAiff(input){
 if(!Buffer.isBuffer(input)||input.length<12)throw new Error('Truncated FORM header');
 if(input.toString('ascii',0,4)!=='FORM'||input.toString('ascii',8,12)!=='AIFF')throw new Error('Expected FORM AIFF');
 if(input.readUInt32BE(4)+8!==input.length)throw new Error('FORM length mismatch');
 let at=12,comm=null,ssnd=null;
 while(at<input.length){
  if(at+8>input.length)throw new Error('Truncated chunk header');
  const id=input.toString('ascii',at,at+4),size=input.readUInt32BE(at+4),end=at+8+size,paddedEnd=end+(size&1);
  if(end>input.length||paddedEnd>input.length)throw new Error('Chunk outside FORM');
  const body=input.subarray(at+8,end);
  if(id==='COMM'){if(comm)throw new Error('Duplicate COMM');comm=body;}
  if(id==='SSND'){if(ssnd)throw new Error('Duplicate SSND');ssnd=body;}
  at=paddedEnd;
 }
 if(!comm||!ssnd)throw new Error('Missing COMM or SSND');
 if(comm.length!==18)throw new Error('Expected 18-byte AIFF COMM');
 if(ssnd.length<8)throw new Error('Truncated SSND');
 const channels=comm.readUInt16BE(0),frames=comm.readUInt32BE(2),bitsPerSample=comm.readUInt16BE(6),sampleRate=decodeExtended80(comm.subarray(8,18));
 if(channels<1||channels>32)throw new Error('Unsupported channel count');
 if(bitsPerSample!==16)throw new Error('Only PCM16 supported');
 const rateExponent=(comm.readUInt16BE(8)&0x7fff)-16383,rateMantissa=comm.readBigUInt64BE(10);
 if(rateExponent>=0 && rateExponent<63 && (rateMantissa&((1n<<BigInt(63-rateExponent))-1n))!==0n)throw new Error('Fractional sample rate');
 if(!Number.isInteger(sampleRate)||sampleRate<1||sampleRate>0xffffffff)throw new Error('Invalid integral sample rate');
 const blockAlign=channels*2,byteRate=sampleRate*blockAlign;
 if(byteRate>0xffffffff)throw new Error('WAV byte rate overflow');
 const offset=ssnd.readUInt32BE(0),blockSize=ssnd.readUInt32BE(4);
 if(offset>ssnd.length-8)throw new Error('SSND offset outside chunk');
 const pcm=ssnd.subarray(8+offset);
 if(pcm.length!==frames*blockAlign)throw new Error('PCM frame length mismatch');
 if(pcm.length+36>0xffffffff)throw new Error('RIFF size overflow');
 return {channels,frames,bitsPerSample,sampleRate,blockAlign,byteRate,blockSize,offset,pcm};
}
export function convertAiff(input){
 const info=parseAiff(input),wav=Buffer.alloc(44+info.pcm.length);
 wav.write('RIFF',0);wav.writeUInt32LE(wav.length-8,4);wav.write('WAVEfmt ',8);wav.writeUInt32LE(16,16);wav.writeUInt16LE(1,20);wav.writeUInt16LE(info.channels,22);wav.writeUInt32LE(info.sampleRate,24);wav.writeUInt32LE(info.byteRate,28);wav.writeUInt16LE(info.blockAlign,32);wav.writeUInt16LE(16,34);wav.write('data',36);wav.writeUInt32LE(info.pcm.length,40);
 for(let i=0;i<info.pcm.length;i+=2){wav[44+i]=info.pcm[i+1];wav[45+i]=info.pcm[i];}
 for(let i=0;i<info.pcm.length;i+=2)if(info.pcm.readInt16BE(i)!==wav.readInt16LE(44+i))throw new Error('Sample verification failed');
 const {pcm,...metadata}=info;
 return {wav,metadata:{...metadata,pcmBytes:pcm.length,samples:pcm.length/2,durationSeconds:info.frames/info.sampleRate,sampleEqualityVerified:true}};
}
const inside=(a,b)=>{const r=path.relative(a,b);return !r||(!r.startsWith('..'+path.sep)&&r!=='..'&&!path.isAbsolute(r));};
export async function convertDirectory({source,output,expectCount}){
 if(!source||!output)throw new Error('source and output required');
 const root=await fs.realpath(source),target=path.resolve(output);
 if(inside(root,target))throw new Error('Output must be outside source');
 const parent=await fs.realpath(path.dirname(target)),destination=path.join(parent,path.basename(target));
 if(inside(root,destination))throw new Error('Output resolves inside source');
 const inputs=[];
 async function walk(dir){for(const e of await fs.readdir(dir,{withFileTypes:true})){const p=path.join(dir,e.name);if(e.isSymbolicLink())throw new Error('Symlink in source not supported');if(e.isDirectory())await walk(p);else if(e.isFile()&&/\.aiff?$/i.test(e.name))inputs.push(p);}}
 await walk(root);inputs.sort();
 if(expectCount!==undefined&&inputs.length!==expectCount)throw new Error('Unexpected AIFF count: '+inputs.length);
 if(!inputs.length)throw new Error('No AIFF files');
 const converted=[],names=new Set();
 for(const filename of inputs){const original=await fs.readFile(filename),{wav,metadata}=convertAiff(original),relative=path.relative(root,filename),outputRelative=relative.replace(/\.aiff?$/i,'.wav');if(names.has(outputRelative.toLowerCase()))throw new Error('Duplicate output path');names.add(outputRelative.toLowerCase());converted.push({wav,record:{sourceRelative:relative.replaceAll(path.sep,'/'),outputRelative:outputRelative.replaceAll(path.sep,'/'),sourceSha256:sha256(original),outputSha256:sha256(wav),sourceBytes:original.length,outputBytes:wav.length,...metadata}});}
 await fs.mkdir(destination);
 for(const {wav,record} of converted){const p=path.resolve(destination,...record.outputRelative.split('/'));if(!inside(destination,p))throw new Error('Output traversal');await fs.mkdir(path.dirname(p),{recursive:true});await fs.writeFile(p,wav,{flag:'wx'});const saved=await fs.readFile(p);if(sha256(saved)!==record.outputSha256)throw new Error('Written WAV mismatch');}
 const manifest={schemaVersion:1,conversion:'AIFF PCM16BE to WAV PCM16LE',sourceDirectory:root,outputDirectory:destination,losslessSampleComparison:true,count:converted.length,files:converted.map(x=>x.record)};
 await fs.writeFile(path.join(destination,'conversion-manifest.json'),JSON.stringify(manifest,null,2)+'\n',{flag:'wx'});return manifest;
}
export async function main(args=process.argv.slice(2)){const options={};for(let i=0;i<args.length;i+=2){if(!['--source','--output','--expect-count'].includes(args[i])||!args[i+1])throw new Error('Usage: --source AIFF_DIRECTORY --output NEW_DIRECTORY --expect-count 325');const key=args[i].slice(2);if(options[key]!==undefined)throw new Error('Duplicate option');options[key]=args[i+1];}const expectCount=options['expect-count']===undefined?undefined:Number(options['expect-count']);if(expectCount!==undefined&&(!Number.isInteger(expectCount)||expectCount<1))throw new Error('Invalid expected count');const m=await convertDirectory({source:options.source,output:options.output,expectCount});process.stdout.write(JSON.stringify({count:m.count,output:m.outputDirectory})+'\n');}
if(typeof process!=='undefined'&&process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url))main().catch(e=>{process.stderr.write(String(e.stack)+'\n');process.exitCode=1;});
