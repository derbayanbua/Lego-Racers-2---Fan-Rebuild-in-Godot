class_name ItemWeightPolicy
extends RefCounted

# Original 004906f0 / 004905a0. Numeric type IDs only; no public item-name mapping.
# Pure reference: no RNG, pool mutation, owner binding or original float32 parity claim.
const TABLE_SMALL = [
 [0,0,20,7,45,5,23], [18,6,11,11,26,22,6],
 [10,15,15,15,20,15,10], [4,20,25,20,13,5,13]
]
const TABLE_MEDIUM = [
 [0,0,20,7,45,5,23], [0,0,20,10,40,5,25],
 [18,6,11,11,26,22,6], [10,15,15,15,20,15,10],
 [5,18,18,15,15,15,14], [0,27,24,18,13,5,13]
]
const TABLE_LARGE = [
 [0,0,20,7,45,5,23], [0,0,20,10,40,5,25],
 [18,6,11,11,26,22,6], [17,11,11,11,22,17,11],
 [10,15,15,15,20,15,10], [5,18,18,15,15,15,14],
 [4,22,22,17,13,9,13], [0,27,24,18,13,5,13]
]

static func weights(mode: Variant, count: Variant, rank: Variant, input_type: Variant) -> Dictionary:
 if typeof(mode) != TYPE_INT:
  return _weight_error("mode must be an integer")
 # These original branches do not read owner/count/rank/input type.
 if mode == 3:
  return {"valid":true,"weights":[20.0,0.0,0.0,25.0,30.0,15.0,10.0],"error":""}
 if mode == 5:
  return {"valid":true,"weights":[0.0,0.0,0.0,100.0,0.0,0.0,0.0],"error":""}
 if typeof(count) != TYPE_INT or count < 1:
  return _weight_error("count must be a positive integer")
 if typeof(rank) != TYPE_INT:
  return _weight_error("rank must be an integer")
 if typeof(input_type) != TYPE_INT:
  return _weight_error("input_type must be an integer")
 var table: Array = TABLE_SMALL if count < 5 else (TABLE_MEDIUM if count < 7 else TABLE_LARGE)
 # Source-backed table bounds, not a claim that original code guarded these reads.
 if rank < 1 or rank > table.size():
  return _weight_error("rank outside source-backed table rows")
 var result: Array = []
 for value in table[rank - 1]:
  result.append(float(value))
 if input_type == 2:
  result[3] += result[1]
  result[1] = 0.0
 return {"valid":true,"weights":result,"error":""}

# entries: ordered Array of {type:int,state:int}. selected_index is zero-based.
# checks counts candidate-type visits, not individual pool entries examined.
static func choose(values: Variant, draw: Variant, entries: Variant) -> Dictionary:
 if not values is Array or values.size() != 7:
  return _choice_error("weights must contain seven numbers")
 for value in values:
  if not _finite_number(value) or value < 0:
   return _choice_error("weights must be finite and nonnegative")
 if not _finite_number(draw) or draw < 0:
  return _choice_error("draw must be finite and nonnegative")
 if not entries is Array:
  return _choice_error("entries must be an Array")
 for entry in entries:
  if not entry is Dictionary or not entry.has("type") or not entry.has("state"):
   return _choice_error("pool entry must contain type and state")
  if typeof(entry["type"]) != TYPE_INT or typeof(entry["state"]) != TYPE_INT:
   return _choice_error("pool type and state must be integers")
 var remainder: float = float(draw)
 for check in range(21):
  var candidate: int = check % 7
  var weight: float = float(values[candidate])
  if remainder < weight and weight != 0.0:
   for index in range(entries.size()):
    if entries[index]["type"] == candidate + 1 and entries[index]["state"] == 0:
     return {"valid":true,"selected_index":index,"checks":check + 1,"error":""}
  # Original subtracts even when a matching candidate has no free pooled object.
  remainder -= weight
 return {"valid":true,"selected_index":null,"checks":21,"error":""}

static func _finite_number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))

static func _weight_error(message: String) -> Dictionary:
 return {"valid":false,"weights":[],"error":message}

static func _choice_error(message: String) -> Dictionary:
 return {"valid":false,"selected_index":null,"checks":0,"error":message}
