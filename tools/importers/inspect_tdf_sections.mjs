import {resolveTdfRecordOrder} from './resolve_tdf_records.mjs';
// Mirrors read sizes in004cc300; caller supplies constructor inputs+ec/+f0.
export function inspectTdfSections(data,{splitX,splitZ}){
 if(!Buffer.isBuffer(data)||data.length<32||data.toString('ascii',0,4)!=='TDF1')throw Error('Invalid TDF1');
 for(const n of [splitX,splitZ])if(!Number.isSafeInteger(n)||n<1||n>65536)throw Error('Invalid constructor dimensions');
 const count=splitX*splitZ,width=data.readUInt32LE(8),depth=data.readUInt32LE(12),pointLevels=data.readUInt32LE(20),edgeLevels=data.readUInt32LE(24);
 if(!width||!depth||width>0x7fffffff||depth>0x7fffffff||pointLevels<1||pointLevels>4||edgeLevels<1||edgeLevels>4||edgeLevels>pointLevels)throw Error('Unsupported dimensions or levels');
 const sections=[];let offset=32;
 const add=(kind,level,bytes,dimensions)=>{if(!Number.isSafeInteger(bytes)||bytes<0||offset+bytes>data.length)throw Error('Truncated section');const s={kind,level,offset,bytes,...dimensions};sections.push(s);offset+=bytes;return s;};
 let x=Math.floor(width/splitX)+1,z=Math.floor(depth/splitZ)+1;
 for(let level=0;level<pointLevels;level++){add('point_mip',level,count*x*z*8,{x,z,stride:8});x=Math.floor((x-1)/2)+1;z=Math.floor((z-1)/2)+1;}
 x=Math.floor(width/splitX);z=Math.floor(depth/splitZ);
 for(let level=1;level<edgeLevels;level++){add('edge_mip',level,(x+z+2)*count*4,{x,z,stride:4});x=Math.floor(x/2);z=Math.floor(z/2);}
 const records=add('records',null,count*0x120,{count,stride:0x120});
 const table=add('record_order',null,count*4,{count,stride:4});
 const order=resolveTdfRecordOrder(data,{recordsOffset:records.offset,recordCount:count,tableOffset:table.offset});
 return {constructor_inputs:{splitX,splitZ},header:{width_raw:width,depth_raw:depth,point_levels:pointLevels,edge_levels:edgeLevels},record_count:count,sections,order,loader_end:offset,unconsumed_tail:{offset,bytes:data.length-offset},limitations:'Section byte layout only. Point/edge labels follow original diagnostic strings; sample packing, geometry, axes and tail attribute consumers unresolved.'};
}
