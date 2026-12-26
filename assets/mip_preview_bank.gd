extends RefCounted
const BASE = 'res://assets/imported_private/sandy-mip-sources-v1/'
var _catalog: Array[Dictionary] = []
var _images: Dictionary = {}
var _textures: Dictionary = {}
func _error(message: String) -> Dictionary: return {'ok':false,'error':message,'catalog':[]}
func _read_verified(entry: Dictionary) -> PackedByteArray:
 var filename:=str(entry.get('file',''))
 if filename.is_empty() or filename.get_file()!=filename or filename.contains(':') or filename.contains('..') or filename.contains('\\'): return PackedByteArray()
 var bytes:=FileAccess.get_file_as_bytes(BASE+filename)
 if bytes.size()!=int(entry.get('bytes',-1)) or FileAccess.get_sha256(BASE+filename)!=entry.get('sha256',''): return PackedByteArray()
 return bytes
func load_bank() -> Dictionary:
 var manifest_path := BASE + 'manifest.json'
 if not FileAccess.file_exists(manifest_path):
  return _error('Optional private source MIP manifest is missing; MIP preview data may be excluded from the export')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
 if not manifest is Dictionary or manifest.get('status')!='SOURCE_AIF1_TGA1_PIXELS_DECODED_RENDER_BINDING_UNVERIFIED' or manifest.get('original_material_verified',true): return _error('Invalid source MIP manifest')
 var sources=manifest.get('textures',[])
 if not sources is Array or sources.size()!=2: return _error('Expected two source textures')
 var catalog: Array[Dictionary]=[]
 var images: Dictionary={}
 for source in sources:
  if not source is Dictionary: return _error('Invalid texture')
  var id:=str(source.get('id',''))
  var levels=source.get('levels',[])
  if id.is_empty() or images.has(id) or not levels is Array or levels.size()!=9 or source.get('binding')!='UNASSIGNED_SOURCE_TEXTURE_ONLY': return _error('Invalid source identity/levels')
  var level_images: Array[Image]=[]
  var descriptions: Array[Dictionary]=[]
  for index in range(levels.size()):
   var level=levels[index]
   if not level is Dictionary or int(level.get('level',-1))!=index: return _error('Invalid mip index')
   var width:=int(level.get('width',0))
   var height:=int(level.get('height',0))
   if width!=(256>>index) or height!=(256>>index): return _error('Unexpected mip dimensions')
   var png=_read_verified(level.get('png',{}))
   var rgba=_read_verified(level.get('rgba8',{}))
   if png.is_empty() or rgba.size()!=width*height*4: return _error('Mip hash/size mismatch')
   var image:=Image.new()
   if image.load_png_from_buffer(png)!=OK: return _error('PNG decode failed')
   image.convert(Image.FORMAT_RGBA8)
   if image.get_width()!=width or image.get_height()!=height or image.get_data()!=rgba: return _error('PNG differs from source palette decode')
   level_images.append(image)
   descriptions.append({'level':index,'width':width,'height':height,'png_path':BASE+str(level.png.file)})
  images[id]=level_images
  catalog.append({'id':id,'label':str(source.get('label','')),'source_filename':str(source.get('source_filename','')),'source_kind':'ORIGINAL_MIP_AIF1_TGA1','width':256,'height':256,'mip_count':9,'levels':descriptions,'binding':'UNASSIGNED_SOURCE_TEXTURE_ONLY'})
 catalog.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return str(a.id)<str(b.id))
 _catalog=catalog
 _images=images
 _textures.clear()
 return {'ok':true,'error':'','catalog':get_preview_catalog()}
func get_preview_catalog() -> Array[Dictionary]: return _catalog.duplicate(true)
func get_preview_image(id: String,level: int=0) -> Image:
 if not _images.has(id) or level<0 or level>=_images[id].size(): return null
 return _images[id][level].duplicate()
func get_preview_texture(id: String,level: int=0) -> Texture2D:
 if not _images.has(id) or level<0 or level>=_images[id].size(): return null
 var key:=id+':'+str(level)
 if not _textures.has(key): _textures[key]=ImageTexture.create_from_image(_images[id][level])
 return _textures[key]
