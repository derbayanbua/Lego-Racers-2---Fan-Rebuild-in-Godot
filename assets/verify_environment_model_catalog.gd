extends SceneTree
const Catalog=preload('res://assets/environment_model_catalog.gd')
const BASE='res://assets/imported_private/sandy-environment-models-v1/'
const TEST='res://work/run88-assets-tests/'
var checks:=0
var failed:=false
var baseline: Dictionary={}
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func write_bytes(file: String,bytes: PackedByteArray)->void:
 var output:=FileAccess.open(file,FileAccess.WRITE)
 output.store_buffer(bytes)
 output.close()
func fixture(name: String,manifest: Dictionary)->Dictionary:
 var directory: String=TEST+name+'/'
 DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
 for item in baseline.models[0].files: write_bytes(directory+item.name,FileAccess.get_file_as_bytes(BASE+item.name))
 var file: String=directory+'manifest.json'
 write_bytes(file,JSON.stringify(manifest).to_utf8_buffer())
 return {'path':file,'hash':FileAccess.get_sha256(file),'base':directory}
func _initialize()->void: call_deferred('run')
func run()->void:
 baseline=JSON.parse_string(FileAccess.get_file_as_string(BASE+'manifest.json'))
 var catalog=Catalog.new()
 check(not catalog.load_model('FSTATION.MD2').ok,'unloaded catalog rejected')
 check(catalog.load_catalog().ok,'pinned private manifest loaded')
 check(not catalog.load_catalog().ok,'duplicate catalog load rejected')
 var entries: Array=catalog.enumerate_sources()
 check(entries.size()==51,'supported and rejected sources exposed')
 var path: String=baseline.models[0].source.path
 var expected: String=baseline.models[0].source.sha256
 var first: Dictionary=catalog.load_model(path,expected)
 check(first.ok,str(first.get('error','model load')))
 if not first.ok: quit(1);return
 check(first.source.sha256==expected and first.mesh_data.source_sha256==expected,'exact source identity retained')
 check(not first.placement_verified and not first.materials_bound and not first.group_transforms_applied,'no scene/material/transform binding')
 check(catalog.load_model(path.to_lower().replace('\\','/'),expected).ok,'full-path separator/case normalization')
 check(not catalog.load_model(path.get_file()).ok,'basename guessing rejected')
 check(not catalog.load_model('GAME DATA/OTHER/'+path.get_file()).ok,'same basename at another full path rejected')
 check(not catalog.load_model('../'+path).ok,'path traversal rejected')
 check(not catalog.load_model(path,'0'.repeat(64)).ok,'expected source hash mismatch rejected')
 entries[0].source.path='changed'
 check(catalog.enumerate_sources()[0].source.path!='changed','catalog enumeration is defensive copy')
 first.mesh_data.meshes.clear()
 check(catalog.load_model(path).ok,'returned mesh mutation cannot poison later reads')
 var supported:=0
 var rejected:=0
 for item in catalog.enumerate_sources():
  var loaded: Dictionary=catalog.load_model(item.source.path,item.source.sha256)
  if item.supported:
   supported+=1
   check(loaded.ok and not loaded.mesh_data.meshes.is_empty(),'every supported source reads after artifact and span verification')
  else:
   rejected+=1
   check(not loaded.ok and loaded.get('status')=='UNSUPPORTED_PROFILE','unsupported sources remain explicitly rejected')
 check(supported==44 and rejected==7,'complete capability catalog')
 var hash_fixture: Dictionary=fixture('manifest-hash',baseline)
 var wrong=Catalog.new()
 check(not wrong.load_catalog(hash_fixture.path,'0'.repeat(64)).ok,'manifest hash mismatch fails closed')
 var ambiguous: Dictionary=baseline.duplicate(true)
 ambiguous.models[1].source=ambiguous.models[0].source.duplicate(true)
 var duplicate_fixture: Dictionary=fixture('ambiguous',ambiguous)
 check(not Catalog.new().load_catalog(duplicate_fixture.path,duplicate_fixture.hash).ok,'duplicate exact source path rejected')
 var bad_source: Dictionary=baseline.duplicate(true)
 bad_source.models[0].source.sha256='0'.repeat(64)
 var source_fixture: Dictionary=fixture('source-hash',bad_source)
 var source_catalog=Catalog.new()
 check(source_catalog.load_catalog(source_fixture.path,source_fixture.hash).ok,'isolated source mutation envelope is valid')
 check(not source_catalog.load_model(path).ok,'original source SHA linkage mismatch rejected')
 var artifact_fixture: Dictionary=fixture('artifact-hash',baseline)
 var artifact_catalog=Catalog.new()
 check(artifact_catalog.load_catalog(artifact_fixture.path,artifact_fixture.hash).ok,'isolated artifact test catalog')
 var artifact_path: String=artifact_fixture.base+baseline.models[0].files[1].name
 var bytes:=FileAccess.get_file_as_bytes(artifact_path)
 bytes[0]=bytes[0]^1
 write_bytes(artifact_path,bytes)
 check(not artifact_catalog.load_model(path).ok,'same-size artifact byte mutation rejected')
 var unsafe: Dictionary=baseline.duplicate(true)
 unsafe.models[0].files[0].name='../'+unsafe.models[0].files[0].name
 var unsafe_fixture: Dictionary=fixture('unsafe-file',unsafe)
 check(not Catalog.new().load_catalog(unsafe_fixture.path,unsafe_fixture.hash).ok,'unsafe manifest file path rejected')
 check(root.get_child_count()==0,'catalog data API creates no Nodes')
 if failed: quit(1);return
 print('ENVIRONMENT_MODEL_CATALOG_OK checks=%d supported=%d rejected=%d nodes_created=0 placement=false' % [checks,supported,rejected])
 quit(0)
