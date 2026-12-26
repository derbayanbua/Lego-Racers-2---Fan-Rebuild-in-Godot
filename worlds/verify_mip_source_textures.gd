extends SceneTree
const Bank=preload('res://assets/mip_preview_bank.gd')
var checks:=0
var failed:=false
func check(condition: bool,message: String) -> void:
 checks+=1
 if not condition:
  failed=true
  push_error(message)
func _initialize() -> void: call_deferred('run')
func run() -> void:
 var bank=Bank.new()
 var loaded: Dictionary=bank.load_bank()
 check(loaded.get('ok',false),str(loaded.get('error','load')))
 if not loaded.get('ok',false): quit(1); return
 var catalog: Array=bank.get_preview_catalog()
 check(catalog.size()==2,'two source textures')
 check(catalog[0].id=='source.texture1' and catalog[1].id=='source.texture4','sorted source IDs')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(Bank.BASE+'manifest.json'))
 for source in manifest.textures:
  var id:=str(source.id)
  check(source.binding=='UNASSIGNED_SOURCE_TEXTURE_ONLY','unassigned source')
  for level in source.levels:
   var index:=int(level.level)
   var image: Image=bank.get_preview_image(id,index)
   check(image!=null,'level image loaded')
   if image==null: continue
   var rgba:=FileAccess.get_file_as_bytes(Bank.BASE+str(level.rgba8.file))
   check(image.get_data()==rgba,'exact bank source RGBA')
   check(image.get_width()==int(level.width) and image.get_height()==int(level.height),'level dimensions')
   var tga_bytes:=FileAccess.get_file_as_bytes(Bank.BASE+str(level.tga.file))
   # Godot supports only24-bit palettes; bridge opaque attributes without color/index changes.
   var bridge:=tga_bytes.slice(0,18)
   bridge[7]=24
   var all_opaque:=true
   for palette_index in range(256):
    var palette_offset:=18+palette_index*4
    all_opaque=all_opaque and tga_bytes[palette_offset+3]==255
    bridge.append_array(tga_bytes.slice(palette_offset,palette_offset+3))
   check(all_opaque,'24bit bridge is lossless only for opaque palette attributes')
   bridge.append_array(tga_bytes.slice(1042))
   var tga:=Image.new()
   check(tga.load_tga_from_buffer(bridge)==OK,'independent TGA24-palette decode')
   tga.convert(Image.FORMAT_RGBA8)
   check(tga.get_data()==rgba,'independent native palette/origin equality')
   var png:=Image.new()
   check(png.load_png_from_buffer(image.save_png_to_buffer())==OK,'native PNG roundtrip')
   png.convert(Image.FORMAT_RGBA8)
   check(png.get_data()==rgba,'native PNG exact RGBA')
   var texture: Texture2D=bank.get_preview_texture(id,index)
   check(texture is ImageTexture and texture.get_width()==int(level.width) and texture.get_height()==int(level.height),'ImageTexture dimensions')
   check(texture.get_image().get_data()==rgba,'ImageTexture exact readback')
   image.fill(Color.MAGENTA)
   check(bank.get_preview_image(id,index).get_data()==rgba,'caller image isolation')
 check(bank.get_preview_texture('missing')==null,'unknown ID')
 check(bank.get_preview_image('source.texture1',-1)==null and bank.get_preview_texture('source.texture4',9)==null,'bounds invalid levels')
 catalog[0].levels[0].width=1
 check(bank.get_preview_catalog()[0].levels[0].width==256,'catalog deep copy')
 bank=null
 await process_frame
 if failed: quit(1); return
 print('MIP_SOURCE_TEXTURE_TESTS_OK checks=%d sources=2 levels=18 material_binding_verified=false' % checks)
 quit(0)
