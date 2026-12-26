extends RefCounted
# Actual participant registration004bc634..658 -> timer acquisition004c1be0.
# Computes capacities only; caller laplimit and timer units remain separate.
static func profile_for_lap_limit(lap_limit: Variant)->Dictionary:
 if typeof(lap_limit)!=TYPE_INT or lap_limit<0 or lap_limit>2147483647:
  return {'ok':false,'error':'Supported lap limit requires nonnegative signed32 integer','source_capacity_formula_verified':true}
 # Source CDQ/SUB/SAR implements truncation towardzero. In this supported
 # nonnegative domain an integer shift exactly reproduces the source result.
 var history: int=mini(int(lap_limit),9)
 var best: int=mini((int(lap_limit)>>1)+1,5)
 return {'ok':true,'error':'','lap_limit':lap_limit,'history_capacity':history,'best_capacity':best,'source_capacity_formula_verified':true,'source_registration_entry':'004bc5a0','source_capacity_entry':'004bc634','original_lap_default_verified':false,'supported_domain':'NONNEGATIVE_SIGNED32_LAP_LIMIT'}
