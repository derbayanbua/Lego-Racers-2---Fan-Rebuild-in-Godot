extends RefCounted
# [O] 004b9940 constants; 004905ce..004905f2 manager draw.
# Seed and enable are explicit caller inputs, not original clock/global ordering.
static func step(state: Variant, enabled: bool = true) -> Dictionary:
 if typeof(state) != TYPE_INT or state < 0 or state > 0xffffffff:
  return {"valid":false,"reason":"invalid_uint32_state"}
 if not enabled:
  return {"valid":true,"state":state,"draw":0.0,"advanced":false}
 var next_state: int = (state * 1664525 + 1013904223) & 0xffffffff
 # Exact equivalent of FLD(1|mantissa), FSUB(1), FMUL(100).
 # At most 30 significant bits: binary64 preserves the source x87 result.
 var draw: float = float(next_state & 0x7fffff) * 100.0 / 8388608.0
 return {"valid":true,"state":next_state,"draw":draw,"advanced":true}
