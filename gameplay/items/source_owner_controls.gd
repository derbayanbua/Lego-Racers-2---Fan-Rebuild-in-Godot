extends RefCounted
# [O]0044a4f0(owner,0); Native1/6 read selected packet byte+1 bit8.
# Numeric kind at Player+68 is NOT receiver handler type at Player+64.
static func resolve(state: Dictionary) -> Dictionary:
 for key: String in ["player_kind_68","primary_b0","alternate_c4"]:
  if typeof(state.get(key)) != TYPE_INT or state[key] < 0 or state[key] > 0xffffffff:
   return {"valid":false,"reason":"explicit_uint32_source_control_fields_required"}
 var primary: bool = state.player_kind_68 in [1,3]
 var word: int = state.primary_b0 if primary else state.alternate_c4
 return {"valid":true,"selected_packet_offset":0xb0 if primary else 0xc4,"selected_word":word,"fire_held":(word & 0x800) != 0,"source_accessor":"0044a4f0","source_accessor_argument":0}

# [O]0044a520 -> selected processed bank +4; Player00447787 bit8 fires.
# 004b92b0 swaps packet bytes;004b9353..61 computes (~old)&new.
# Evidence own notes. Analog fields omitted.
static func packet_step(state: Dictionary, primary: Variant, alternate: Variant, previous_primary: Variant, previous_alternate: Variant) -> Dictionary:
 var next: Dictionary = state.duplicate(true)
 next.primary_b0 = primary
 next.alternate_c4 = alternate
 var resolved: Dictionary = resolve(next)
 if not resolved.valid:
  return resolved
 for old: Variant in [previous_primary,previous_alternate]:
  if typeof(old) != TYPE_INT or old < 0 or old > 0xffff:
   return {"valid":false,"reason":"explicit_uint16_previous_processed_masks_required"}
 var current_primary: int = ((primary & 0xff) << 8) | ((primary >> 8) & 0xff)
 var current_alternate: int = ((alternate & 0xff) << 8) | ((alternate >> 8) & 0xff)
 var pressed_primary: int = ((~previous_primary) & current_primary) & 0xffff
 var pressed_alternate: int = ((~previous_alternate) & current_alternate) & 0xffff
 var use_primary: bool = next.player_kind_68 in [1,3]
 return {"valid":true,"state":next,"processed_primary_b4":current_primary,"processed_alternate_c8":current_alternate,"pressed_primary_b8":pressed_primary,"pressed_alternate_cc":pressed_alternate,"fire_requested":((pressed_primary if use_primary else pressed_alternate) & 8) != 0,"fire_held":resolved.fire_held,"selected_processed_offset":0xb4 if use_primary else 0xc8,"source_accessor":"0044a520","source_accessor_argument":0}
