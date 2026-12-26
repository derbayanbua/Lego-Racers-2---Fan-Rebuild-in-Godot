import crypto from 'node:crypto';
export const sha256=b=>crypto.createHash('sha256').update(b).digest('hex');
// Stored record snapshot, including duplicated boundary points; NOT canonical locator output.
export function snapshotTerrainRecord(data,layout,index){
 const records=layout.sections.find(s=>s.kind==='records');
 const points=layout.sections.find(s=>s.kind==='point_mip'&&s.level===0);
 if(!Buffer.isBuffer(data)||!records||!points||!Number.isInteger(index)||index<0||index>=records.count)throw Error('Invalid record selection');
 const at=records.offset+index*0x120;
 if(at<0||at+0x120>data.length||at+0x120>records.offset+records.bytes)throw Error('Record outside section');
 const width=data.readInt16LE(at+0x94),depth=data.readInt16LE(at+0x96),relative=data.readUInt32LE(at+0x90);
 if(width<1||depth<1)throw Error('Invalid record dimensions');
 const start=points.offset+relative,length=width*depth*8;
 if(start<points.offset||start+length>points.offset+points.bytes||start+length>data.length)throw Error('Points outside section');
 const packed=Buffer.from(data.subarray(start,start+length)),heights=Buffer.alloc(width*depth*2);let min=65535,max=0;
 for(let i=0;i<width*depth;i++){const h=packed.readUInt16LE(i*8);heights.writeUInt16LE(h,i*2);min=Math.min(min,h);max=Math.max(max,h);}
 return {packed,heights,metadata:{schema_version:1,record_index:index,origin:[data.readInt16LE(at+12),data.readInt16LE(at+14)],width,depth,storage_order:'row-major within selected record',source_record:{offset:at,bytes:0x120,sha256:sha256(data.subarray(at,at+0x120))},source_points:{offset:start,bytes:length,sha256:sha256(packed)},height_encoding:'u16le stored first word of each 8-byte point',min,max,runtime_edge_patch_applied:false,source_space:{axis_mapping:'UNRESOLVED',length_scale:'UNRESOLVED',converted_to_godot:false},limitations:['Record contains duplicated boundaries; not canonical global-grid ownership','No material, mesh, collision or original-world completeness claim']}};
}
export function verifySource(data,expected){if(!Buffer.isBuffer(data)||data.length!==expected.bytes||sha256(data)!==expected.sha256)throw Error('Source integrity mismatch');}
