import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {encodePngRgba} from './import_preview_images.mjs';
import {sha256,verifySource} from './snapshot_terrain_record.mjs';
import {readContained} from './import_sandy_material_references.mjs';
export function decodeTextureSource(data,kind){
 if(!Buffer.isBuffer(data)||data.length<18)throw Error('TRUNCATED_HEADER');
 if(!['MIP','TGA'].includes(kind))throw Error('UNSUPPORTED_SOURCE_KIND');
 const idLength=data[0],mapType=data[1],imageType=data[2],paletteFirst=data.readUInt16LE(3),paletteLength=data.readUInt16LE(5),paletteBits=data[7],width=data.readUInt16LE(12),height=data.readUInt16LE(14),pixelBits=data[16],descriptor=data[17];
 if(width<1||height<1||width>16384||height>16384||width*height>16777216)throw Error('DIMENSION_LIMIT');
 if((descriptor&192)!==0)throw Error('UNSUPPORTED_INTERLEAVE');
 const indexed=imageType===1&&mapType===1&&paletteFirst===0&&paletteLength===256&&[24,32].includes(paletteBits)&&pixelBits===8&&(descriptor&15)===0;
 const truecolor=imageType===2&&mapType===0&&paletteFirst===0&&paletteLength===0&&[24,32].includes(pixelBits)&&[0,32].includes(paletteBits)&&((descriptor&15)===0||(pixelBits===32&&(descriptor&15)===8));
 if(!indexed&&!truecolor)throw Error('UNSUPPORTED_TGA_RASTER_FAMILY');
 let count=1,idRawWords=null;
 if(kind==='MIP'){
  if(idLength!==20||data.length<38||data.toString('ascii',18,22)!=='AIF1')throw Error('UNSUPPORTED_AIF1_ID');
  if(descriptor!==0||indexed&&paletteBits!==32||truecolor&&paletteBits!==32)throw Error('UNOBSERVED_AIF1_FAMILY');
  count=data.readUInt32LE(22);idRawWords=[26,30,34].map(at=>data.readUInt32LE(at));
  if(count<1||count>16)throw Error('INVALID_DECLARED_MIP_COUNT');
 }
 const paletteOffset=18+idLength,paletteBytes=indexed?paletteLength*(paletteBits>>3):0,pixelOffset=paletteOffset+paletteBytes;
 if(pixelOffset>data.length)throw Error('TRUNCATED_PALETTE_OR_ID');
 const shape=[];let offset=pixelOffset,w=width,h=height;
 for(let level=0;level<count;level++){
  if(w<1||h<1)throw Error('DECLARED_MIPS_EXCEED_DIMENSIONS');
  const bytes=w*h*(pixelBits>>3);shape.push({level,width:w,height:h,source_offset:offset,source_bytes:bytes});offset+=bytes;w=Math.floor(w/2);h=Math.floor(h/2);
 }
 let footer=false;
 if(offset!==data.length){
  const rest=data.subarray(offset);
  if(kind!=='TGA'||rest.length!==26||rest.readUInt32LE(0)!==0||rest.readUInt32LE(4)!==0||rest.toString('ascii',8)!=='TRUEVISION-XFILE.\0')throw Error('TRUNCATED_OR_UNCLAIMED_RASTER_PAYLOAD');
  footer=true;
 }
 if(offset>data.length)throw Error('TRUNCATED_RASTER_PAYLOAD');
 const palette=indexed?data.subarray(paletteOffset,pixelOffset):null,levels=[];
 for(const item of shape){
  const rgba=Buffer.alloc(item.width*item.height*4),stride=pixelBits>>3;
  for(let y=0;y<item.height;y++)for(let x=0;x<item.width;x++){
   const sy=descriptor&32?y:item.height-1-y,sx=descriptor&16?item.width-1-x:x,at=item.source_offset+(sy*item.width+sx)*stride,to=(y*item.width+x)*4;
   const p=indexed?data[at]*(paletteBits>>3):at,bytes=indexed?palette:data;
   rgba[to]=bytes[p+2];rgba[to+1]=bytes[p+1];rgba[to+2]=bytes[p];rgba[to+3]=(indexed?paletteBits:pixelBits)===32?bytes[p+3]:255;
  }
  levels.push({...item,rgba});
 }
 return{metadata:{kind,family:indexed?'TGA1_PALETTE8_'+paletteBits:'TGA2_BGR'+pixelBits,width,height,declared_mip_count:count,id_raw_u32_at26_30_34:idRawWords,id_semantics:'UNINTERPRETED',descriptor,source_origin:(descriptor&32?'TOP':'BOTTOM')+'_'+(descriptor&16?'RIGHT':'LEFT'),palette_offset:indexed?paletteOffset:null,palette_bytes:paletteBytes,pixel_offset:pixelOffset,tga2_zero_pointer_footer:footer,decoded_order:'RGBA8_TOP_LEFT_ROW_MAJOR',attribute_semantics:'Fourth bytes preserved; original alpha/blend behavior unverified',terminal_level_dimensions:[shape.at(-1).width,shape.at(-1).height],unconsumed_bytes:0},levels};
}
export async function discoverTextureSources(root){
 const entries=await fs.readdir(root,{recursive:true,withFileTypes:true}),files=[];
 for(const entry of entries){if(!entry.isFile()||!/[.](MIP|TGA)$/i.test(entry.name))continue;const absolute=path.join(entry.parentPath??entry.path,entry.name),relative=path.relative(root,absolute).split(path.sep).join('/');files.push(relative);}
 files.sort((a,b)=>a<b?-1:a>b?1:0);
 if(new Set(files.map(p=>p.toUpperCase())).size!==files.length)throw Error('AMBIGUOUS_CASE_INSENSITIVE_SOURCE_PATH');return files;
}
export const inventoryDigest=entries=>sha256(Buffer.from(entries.map(e=>e.source.path+'\0'+e.source.bytes+'\0'+e.source.sha256+'\n').join('')));
export async function migrateOriginalTextures(extractRoot,output,{progress=()=>{}}={}){
 const project=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../..'),privateRoot=path.join(project,'assets/imported_private'),dest=path.resolve(output),realPrivate=await fs.realpath(privateRoot),realProject=await fs.realpath(project),extract=await fs.realpath(extractRoot);
 const inside=(r,p)=>{const v=path.relative(r,p);return v===''||(!v.startsWith('..'+path.sep)&&v!=='..'&&!path.isAbsolute(v));};
 if(!inside(realProject,realPrivate)||path.dirname(dest)!==privateRoot||inside(extract,dest))throw Error('Output must be a fresh direct private project bundle');
 const names=await discoverTextureSources(extract);if(!names.length)throw Error('NO_TEXTURE_SOURCES');
 await fs.mkdir(dest);await fs.mkdir(path.join(dest,'originals'));await fs.mkdir(path.join(dest,'pixels'));
 const written=new Map(),entries=[],families={},unknown=[],counts={discovered:names.length,originals_preserved:0,pixel_decoded:0,unknown:0,mip_sources:0,tga_sources:0,decoded_levels:0,source_bytes:0,unique_original_blobs:0,unique_rgba_blobs:0,unique_png_blobs:0};
 const save=async(name,bytes)=>{const expected={file:name,bytes:bytes.length,sha256:sha256(bytes)};if(written.has(name)){const previous=written.get(name);if(previous.sha256!==expected.sha256||previous.bytes!==expected.bytes)throw Error('CONTENT_ADDRESS_COLLISION');return previous;}await fs.writeFile(path.join(dest,name),bytes,{flag:'wx'});verifySource(await fs.readFile(path.join(dest,name)),expected);written.set(name,expected);return expected;};
 for(const relative of names){
  const {data,source}=await readContained(extract,relative),kind=path.extname(relative).slice(1).toUpperCase();counts.source_bytes+=data.length;counts[kind==='MIP'?'mip_sources':'tga_sources']++;
  const original=await save('originals/'+source.sha256+'.'+kind.toLowerCase(),data);counts.originals_preserved++;
  const entry={id:'source.'+sha256(Buffer.from(source.path)),source,kind,original,decode_status:'UNSUPPORTED',levels:[]};
  let decoded;try{decoded=decodeTextureSource(data,kind);}catch(error){entry.reason=error.message;unknown.push({path:source.path,sha256:source.sha256,bytes:source.bytes,reason:error.message});counts.unknown++;entries.push(entry);continue;}
  entry.decode_status='LOSSLESS_RASTER_DECODED';entry.metadata=decoded.metadata;
  families[decoded.metadata.family]=(families[decoded.metadata.family]??0)+1;
  for(const level of decoded.levels){const rgbaHash=sha256(level.rgba),stem=level.width+'x'+level.height+'-'+rgbaHash,rgba8=await save('pixels/'+stem+'.rgba8',level.rgba),pngName='pixels/'+stem+'.png';let png=written.get(pngName);if(!png)png=await save(pngName,encodePngRgba(level.rgba,level.width,level.height));entry.levels.push({level:level.level,width:level.width,height:level.height,source_offset:level.source_offset,source_bytes:level.source_bytes,rgba8,png});counts.decoded_levels++;}
  counts.pixel_decoded++;entries.push(entry);if(entries.length%100===0)progress({processed:entries.length,total:names.length,decoded:counts.pixel_decoded,unknown:counts.unknown});
 }
 counts.unique_original_blobs=[...written.keys()].filter(p=>p.startsWith('originals/')).length;counts.unique_rgba_blobs=[...written.keys()].filter(p=>p.endsWith('.rgba8')).length;counts.unique_png_blobs=[...written.keys()].filter(p=>p.endsWith('.png')).length;
 const manifest={schema_version:1,status:'ORIGINAL_TEXTURE_CORPUS_RASTER_MIGRATION',counts,families,source_inventory_sha256:inventoryDigest(entries),inventory_digest_contract:'SHA256 of ordinal-path-sorted UTF8(path+NUL+decimalBytes+NUL+sourceSHA256+LF)',pixel_contract:'Truevision TGA1/TGA2 channels and origin; AIF1 declares bounded stored mip rasters; no mip regeneration',specification:'https://swarm.workshop.perforce.com/files/guest/perforce_software/utils/image-plugins/src/TGAPlugins/TGA_File_Format_Spec.html',entries,unknown,original_material_binding_verified:false,original_renderer_parity_verified:false,limitations:['Original files copied without modification; content-addressed blobs may serve several source paths','All declared source mip rasters retained, including rectangular or partial chains','AIF1 ID words preserved as raw metadata, semantics not inferred','Raw attributes preserved; original blend/sampler/gamma/UV/material/engine row conventions unverified','Font atlas pixels migrated, no glyph metrics or UIFont binding'],previous_font_bundles:'Two Type2 font TGAs already had preview-image imports; retained unchanged; this corpus also includes PRINT_FONT.TGA'};
 await fs.writeFile(path.join(dest,'manifest.json'),JSON.stringify(manifest)+'\n',{flag:'wx'});await fs.writeFile(path.join(dest,'unknown.json'),JSON.stringify(unknown,null,2)+'\n',{flag:'wx'});await fs.writeFile(path.join(dest,'summary.json'),JSON.stringify({...manifest,entries:undefined,unknown:undefined},null,2)+'\n',{flag:'wx'});progress({complete:true,counts,source_inventory_sha256:manifest.source_inventory_sha256});return manifest;
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){const a=process.argv.slice(2);if(a.length!==4||a[0]!=='--extract-root'||a[2]!=='--output')throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE');await migrateOriginalTextures(a[1],a[3],{progress:value=>console.log(JSON.stringify(value))});}
