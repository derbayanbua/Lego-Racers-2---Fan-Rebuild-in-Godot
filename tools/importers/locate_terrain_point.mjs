// Address algebra004cb680/004cb630 only; runtime seam patch004cb340 is NOT applied.
export function locateStoredTerrainPoint(data,layout,column,row){
 const {width_raw:width,depth_raw:depth}=layout.header;
 const {splitX,splitZ}=layout.constructor_inputs;
 if(!Number.isInteger(column)||!Number.isInteger(row)||column<0||row<0||column>=width||row>=depth)throw Error('Coordinate outside stored grid');
 const bx=Math.floor(splitX*column/width),bz=Math.floor(splitZ*row/depth),index=bx*splitZ+bz;
 const records=layout.sections.find(s=>s.kind==='records'),points=layout.sections.find(s=>s.kind==='point_mip'&&s.level===0);
 if(!records||!points||!Buffer.isBuffer(data))throw Error('Missing section');
 const at=records.offset+index*288;
 if(at<0||at+288>data.length)throw Error('Truncated record');
 const ox=data.readInt16LE(at+12),oz=data.readInt16LE(at+14),nx=data.readInt16LE(at+0x94),nz=data.readInt16LE(at+0x96);
 const x=column-ox,z=row-oz;
 if(nx<1||nz<1||x<0||z<0||x>=nx||z>=nz)throw Error('Coordinate outside chosen record');
 const offset=points.offset+data.readUInt32LE(at+0x90)+(nx*z+x)*8;
 if(offset<points.offset||offset+8>points.offset+points.bytes||offset+8>data.length)throw Error('Point outside section');
 return {record_index:index,block:[bx,bz],record_origin:[ox,oz],local:[x,z],file_offset:offset,height_u16:data.readUInt16LE(offset),runtime_edge_patch_applied:false};
}
