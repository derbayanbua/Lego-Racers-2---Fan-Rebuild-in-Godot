import fs from 'node:fs/promises';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';

const hash = bytes => createHash('sha256').update(bytes).digest('hex');
export function validateArchivePath(value) {
  if (!value || /[\x00-\x1f\x7f:]/.test(value) || /^[\\/]/.test(value)) throw new Error('Unsafe archive path: '+JSON.stringify(value));
  const parts = value.split(/[\\/]/);
  if (parts.some(p => !p || p === '.' || p === '..' || /[. ]$/.test(p))) throw new Error('Unsafe archive path: '+JSON.stringify(value));
  return parts.join('/');
}
export function inspectBuffers(filelist, compression, container) {
  for (const [name, bytes] of [['FILELIST.INF',filelist],['COMPRESS.INF',compression],['GAMEDATA.GTC',container]]) {
    if (!Buffer.isBuffer(bytes) || !bytes.length) throw new Error(name+' must be a nonempty Buffer');
  }
  if(filelist.length % 136) throw new Error('FILELIST.INF has a partial 136-byte record');
  if(compression.length % 20) throw new Error('COMPRESS.INF has a partial 20-byte record');
  const entries=[];
  for(let at=0; at<filelist.length; at+=136){
    const bytes=filelist.subarray(at,at+128);
    const end=bytes.indexOf(0);
    const archivePath=bytes.subarray(0,end<0?128:end).toString('latin1');
    const normalizedPath=validateArchivePath(archivePath);
    const logicalOffset=filelist.readUInt32LE(at+128), length=filelist.readUInt32LE(at+132);
    if(logicalOffset+length>0x100000000) throw new Error('Logical range exceeds uint32 address space at record '+at/136);
    entries.push({index:at/136,path:archivePath,normalizedPath,logicalOffset,length,logicalEnd:logicalOffset+length});
  }
  const seen=new Set();
  for(const entry of entries){const key=entry.normalizedPath.toLowerCase();if(seen.has(key))throw new Error('Duplicate archive path: '+entry.path);seen.add(key);}
  const blocks=[];let expectedOffset=0;
  for(let at=0;at<compression.length;at+=20){
    const [physicalOffset,payloadLength,paddedLength,field3,field4]=[0,4,8,12,16].map(n=>compression.readUInt32LE(at+n));
    if(physicalOffset!==expectedOffset) throw new Error('Noncontiguous block interval at record '+at/20);
    if(!paddedLength || !payloadLength || payloadLength>paddedLength)throw new Error('Invalid block lengths at record '+at/20);
    const physicalEnd=physicalOffset+paddedLength;
    if(physicalEnd>container.length)throw new Error('Block outside GAMEDATA.GTC at record '+at/20);
    blocks.push({index:at/20,physicalOffset,payloadLength,paddedLength,physicalEnd,field3,field4});expectedOffset=physicalEnd;
  }
  if(expectedOffset!==container.length)throw new Error('Block intervals do not cover GAMEDATA.GTC');
  return {schemaVersion:1,mode:'index-inspection-only',decompressionPerformed:false,
    interpretation:{filelist:'128-byte path + uint32 LE logical offset + uint32 LE length',compression:'5 uint32 LE fields; first three validated as physical offset, payload length, padded length; field3/field4 semantics unknown',logicalRanges:'uint32 bounds checked; no logical-to-physical mapping or decoded content validation'},
    sources:Object.fromEntries([['FILELIST.INF',filelist],['COMPRESS.INF',compression],['GAMEDATA.GTC',container]].map(([name,bytes])=>[name,{bytes:bytes.length,sha256:hash(bytes)}])),
    summary:{entryCount:entries.length,blockCount:blocks.length,logicalExtent:Math.max(...entries.map(e=>e.logicalEnd)),physicalBytes:container.length},entries,blocks};
}
const within=(root,target)=>{const relative=path.relative(root,target);return !relative || (!relative.startsWith('..'+path.sep) && relative!=='..' && !path.isAbsolute(relative));};
export async function inspectArchive({source,output}){
  if(!source || !output)throw new Error('Both source and output are required');
  const sourcePath=await fs.realpath(source),outputPath=path.resolve(output);
  if(within(sourcePath,outputPath))throw new Error('Output must be outside source');
  // Parent must already exist: no directory mutation may follow a source-pointing symlink.
  const parent=await fs.realpath(path.dirname(outputPath));
  const destination=path.join(parent,path.basename(outputPath));
  if(within(sourcePath,destination))throw new Error('Output parent resolves inside source');
  const [filelist,compression,container]=await Promise.all(['FILELIST.INF','COMPRESS.INF','GAMEDATA.GTC'].map(name=>fs.readFile(path.join(sourcePath,name))));
  const report=inspectBuffers(filelist,compression,container);
  report.sourceDirectory=sourcePath;
  // Exclusive creation also rejects existing files, directories and symlinks.
  await fs.writeFile(destination,JSON.stringify(report,null,2)+'\n',{flag:'wx'});
  return report;
}
export async function main(args=process.argv.slice(2)){
  const options={};
  for(let i=0;i<args.length;i+=2){if(!['--source','--output'].includes(args[i]) || !args[i+1] || options[args[i].slice(2)])throw new Error('Usage: node inspect_archive.mjs --source ORIGINAL_DIRECTORY --output NEW_JSON_FILE');options[args[i].slice(2)]=args[i+1];}
  const report=await inspectArchive(options);
  process.stdout.write(JSON.stringify(report.summary)+'\n');
}
if(typeof process !== 'undefined' && process.argv[1] && path.resolve(process.argv[1])===fileURLToPath(import.meta.url)) main().catch(error=>{process.stderr.write(error.message+'\n');process.exitCode=1;});
