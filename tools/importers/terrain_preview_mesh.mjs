// Preview topology over measured source-space heights. Not original TDF triangulation.
// diagonal 'original': Zelle (x,z)-(x+1,z+1) wie FUN_004c4200 (Hoehenabfrage), sonst Altbestand.
export function terrainPreviewMesh({heights,width,depth,origin,grid,scale,translation,diagonal}){
 if(!Buffer.isBuffer(heights)||![width,depth,...origin,...grid].every(Number.isInteger)||width<2||depth<2||heights.length!==width*depth*2||origin.some(x=>x<0)||origin[0]+width>grid[0]||origin[1]+depth>grid[1])throw Error('Invalid terrain grid');
 if(![...scale,...translation].every(Number.isFinite)||scale.length!==3||translation.length!==3||scale.some(x=>x<=0))throw Error('Unsupported scale/translation');
 const vertices=[],indices=[],normals=Array.from({length:width*depth},()=>[0,0,0]);
 for(let z=0;z<depth;z++)for(let x=0;x<width;x++)vertices.push([(origin[0]+x-(grid[0]>>1))*scale[0]+translation[0],heights.readUInt16LE((z*width+x)*2)*scale[1]+translation[1],(origin[1]+z-(grid[1]>>1))*scale[2]+translation[2]]);
 for(let z=0;z<depth-1;z++)for(let x=0;x<width-1;x++){const a=z*width+x,b=a+1,c=a+width,d=c+1;if(diagonal==='original')indices.push(a,c,d,a,d,b);else indices.push(a,c,b,b,c,d);}
 for(let i=0;i<indices.length;i+=3){const[a,b,c]=indices.slice(i,i+3),u=vertices[b].map((v,j)=>v-vertices[a][j]),v=vertices[c].map((v,j)=>v-vertices[a][j]);const n=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]];if(!(Math.hypot(...n)>0))throw Error('Degenerate triangle');for(const k of[a,b,c])n.forEach((v,j)=>normals[k][j]+=v);}
 for(const n of normals){const length=Math.hypot(...n);n.forEach((v,j)=>n[j]=v/length);}
 // Godot front faces are clockwise; keep upward lighting normals independent.
 for(let i=0;i<indices.length;i+=3)[indices[i+1],indices[i+2]]=[indices[i+2],indices[i+1]];
 return {vertices,indices,normals,winding:'godot_clockwise_top_surface',profile:'PREVIEW_IDENTITY_SOURCE_AXES_PHYSICAL_UNITS_UNRESOLVED',topology:diagonal==='original'?'original diagonal (x,z)-(x+1,z+1) per FUN_004c4200':'provisional regular-grid diagonal; original TDF topology unresolved',material:'neutral diagnostic, not original',source_transform:'translation and identity rotation only'};
}
