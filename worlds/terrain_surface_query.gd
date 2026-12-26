extends RefCounted
# Query the validated preview mesh, not the unresolved original triangle topology.
var _vertices:=PackedVector3Array()
var _width:=0
var _depth:=0
var _origin:=Vector2.ZERO
var _step:=Vector2.ZERO
var _maximum:=Vector2.ZERO
func configure(vertices: PackedVector3Array,width: int,depth: int)->Dictionary:
 if _width!=0: return {'ok':false,'error':'Surface already configured'}
 if width<2 or depth<2 or width>513 or depth>513 or vertices.size()!=width*depth: return {'ok':false,'error':'Invalid surface dimensions'}
 var origin:=Vector2(vertices[0].x,vertices[0].z)
 var step:=Vector2(vertices[1].x-origin.x,vertices[width].z-origin.y)
 if not is_finite(step.x) or not is_finite(step.y) or step.x<=0 or step.y<=0: return {'ok':false,'error':'Invalid grid spacing'}
 for i in range(vertices.size()):
  var p:=vertices[i]
  if not is_finite(p.x) or not is_finite(p.y) or not is_finite(p.z): return {'ok':false,'error':'Nonfinite surface vertex'}
  var expected:=origin+Vector2(i%width,int(i/width))*step
  if absf(p.x-expected.x)>.00001 or absf(p.z-expected.y)>.00001: return {'ok':false,'error':'Nonregular surface grid'}
 _vertices=vertices.duplicate()
 _width=width
 _depth=depth
 _origin=origin
 _step=step
 _maximum=origin+Vector2(width-1,depth-1)*step
 return {'ok':true,'error':''}
func surface_at_preview_xz(point: Vector2)->Dictionary:
 if _width==0: return {'ok':false,'error':'Surface not configured'}
 if not is_finite(point.x) or not is_finite(point.y): return {'ok':false,'error':'Nonfinite query'}
 if point.x<_origin.x or point.y<_origin.y or point.x>_maximum.x or point.y>_maximum.y: return {'ok':false,'error':'Query outside region'}
 var grid: Vector2=(point-_origin)/_step
 var column:=mini(int(floor(grid.x)),_width-2)
 var row:=mini(int(floor(grid.y)),_depth-2)
 var u: float=grid.x-column
 var v: float=grid.y-row
 var a:=row*_width+column
 var indices: PackedInt32Array
 var weights: Vector3
 var triangle:=0
 if u+v<=1.0:
  indices=PackedInt32Array([a,a+1,a+_width])
  weights=Vector3(1-u-v,u,v)
 else:
  triangle=1
  indices=PackedInt32Array([a+1,a+_width+1,a+_width])
  weights=Vector3(1-v,u+v-1,1-u)
 var p:=_vertices[indices[0]]
 var q:=_vertices[indices[1]]
 var r:=_vertices[indices[2]]
 var position: Vector3=p*weights.x+q*weights.y+r*weights.z
 var normal: Vector3=(r-p).cross(q-p).normalized()
 return {'ok':true,'error':'','local_position':position,'height':position.y,'local_normal':normal,'grid_cell':Vector2i(column,row),'triangle':triangle,'triangle_indices':indices,'triangle_weights':weights,'on_shared_edge':minf(weights.x,minf(weights.y,weights.z))<=.000001,'coordinate_space':'region_local_preview','original_topology_verified':false}
