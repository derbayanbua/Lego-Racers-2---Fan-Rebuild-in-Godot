extends SceneTree
const BASE='res://assets/imported_private/original-textures-v1/'
var checks:=0
var failed:=false
func check(value: bool,message: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(message)
func sha256_bytes(bytes: PackedByteArray)->String:
 var context:=HashingContext.new()
 if context.start(HashingContext.HASH_SHA256)!=OK: return ''
 context.update(bytes)
 return context.finish().hex_encode()
func _initialize()->void: call_deferred('run')
func independent_tga(original: PackedByteArray,entry: Dictionary,level: Dictionary,rgba: PackedByteArray)->bool:
 var header:=original.slice(0,18)
 header[0]=0
 var palette_bits:=int(original[7])
 var indexed:=original[2]==1
 var bytes:=header
 if indexed:
  var palette_at:=int(entry.metadata.palette_offset)
  if palette_bits==32:
   bytes[7]=24
   for i in range(256): bytes.append_array(original.slice(palette_at+i*4,palette_at+i*4+3))
  else: bytes.append_array(original.slice(palette_at,palette_at+int(entry.metadata.palette_bytes)))
 bytes.append_array(original.slice(int(level.source_offset),int(level.source_offset)+int(level.source_bytes)))
 var decoded:=Image.new()
 if decoded.load_tga_from_buffer(bytes)!=OK: return false
 decoded.convert(Image.FORMAT_RGBA8)
 var native:=decoded.get_data()
 if indexed and palette_bits==32:
  # Godot only accepts24-bit palettes. Preserve original attributes separately from native RGB proof.
  var width:=int(level.width)
  var height:=int(level.height)
  var top: bool=(int(original[17])&32)!=0
  var right: bool=(int(original[17])&16)!=0
  for y in range(height):
   for x in range(width):
    var sy:=y if top else height-1-y
    var sx:=width-1-x if right else x
    var index:=int(original[int(level.source_offset)+sy*width+sx])
    native[(y*width+x)*4+3]=original[int(entry.metadata.palette_offset)+index*4+3]
 return native==rgba
func run()->void:
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(BASE+'manifest.json'))
 if not manifest is Dictionary:
  check(false,'missing corpus manifest');quit(1);return
 check(manifest.status=='ORIGINAL_TEXTURE_CORPUS_RASTER_MIGRATION','manifest status')
 check(manifest.entries.size()==3507 and manifest.counts.mip_sources==3504 and manifest.counts.tga_sources==3,'all original texture sources')
 check(manifest.counts.originals_preserved==3507 and manifest.counts.pixel_decoded==3507 and manifest.counts.unknown==0 and manifest.unknown.is_empty(),'complete raster migration without unknowns')
 var levels:=0
 var representatives: Dictionary={}
 for entry in manifest.entries:
  check(entry.decode_status=='LOSSLESS_RASTER_DECODED','supported source '+str(entry.source.path))
  var original_path: String=BASE+str(entry.original.file)
  check(FileAccess.get_sha256(original_path)==entry.source.sha256 and entry.original.bytes==entry.source.bytes,'exact private original copy')
  check(FileAccess.get_sha256('res://work/extracted/'+str(entry.source.path))==entry.source.sha256,'original source hash linkage')
  var representative_key: String=str(entry.metadata.family)
  var original:=PackedByteArray()
  if str(entry.kind)=='TGA': representative_key=str(entry.source.path)
  elif int(entry.metadata.palette_bytes)>0:
   original=FileAccess.get_file_as_bytes(original_path)
   var classification:='opaque'
   for i in range(256):
    var alpha:=int(original[int(entry.metadata.palette_offset)+i*4+3])
    if alpha>0 and alpha<255: classification='nonbinary';break
    if alpha==0: classification='binary'
   representative_key+=':'+classification
  var independent_needed: bool=not representatives.has(representative_key)
  for level in entry.levels:
   var png_path: String=BASE+str(level.png.file)
   var rgba_path: String=BASE+str(level.rgba8.file)
   var png_bytes:=FileAccess.get_file_as_bytes(png_path)
   var rgba:=FileAccess.get_file_as_bytes(rgba_path)
   check(png_bytes.size()==int(level.png.bytes) and sha256_bytes(png_bytes)==level.png.sha256,'PNG bytes and hash')
   check(rgba.size()==int(level.width)*int(level.height)*4 and rgba.size()==int(level.rgba8.bytes) and sha256_bytes(rgba)==level.rgba8.sha256,'RGBA bytes and hash')
   var image:=Image.new()
   check(image.load_png_from_buffer(png_bytes)==OK,'native PNG decode')
   image.convert(Image.FORMAT_RGBA8)
   check(image.get_width()==int(level.width) and image.get_height()==int(level.height) and image.get_data()==rgba,'native PNG exact migrated raster')
   if independent_needed and int(level.level)==0:
    if original.is_empty(): original=FileAccess.get_file_as_bytes(original_path)
    check(independent_tga(original,entry,level,rgba),'independent TGA source interpretation '+representative_key)
    var native_png:=Image.new()
    check(native_png.load_png_from_buffer(image.save_png_to_buffer())==OK,'native PNG reencode')
    native_png.convert(Image.FORMAT_RGBA8)
    check(native_png.get_data()==rgba,'native PNG roundtrip exact')
    var texture:=ImageTexture.create_from_image(image)
    check(texture.get_image().get_data()==rgba,'native ImageTexture exact readback')
    representatives[representative_key]=true
   levels+=1
   if failed: quit(1);return
 check(levels==int(manifest.counts.decoded_levels),'every declared mip raster checked')
 await process_frame
 print('ORIGINAL_TEXTURE_CORPUS_TESTS_OK checks=%d sources=3507 mip_sources=3504 tga_sources=3 levels=%d independent_families=%d original_material_binding=false' % [checks,levels,representatives.size()])
 quit(0)
