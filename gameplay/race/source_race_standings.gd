extends RefCounted
# [O]004bc225..266 constructs previous-rank order;004bc3f3..48b performs
# ONE forward adjacent comparison pass, descending lap2c+progress34. This is
# not a full sort. Equal scores preserve previous order; finished prefix stays.
static func project(participants: Variant) -> Dictionary:
 if not participants is Array or participants.is_empty() or participants.size() > 8:
  return _error("explicit registered source roster of one to eight required")
 var count: int = participants.size()
 var roster: Array = []
 var order: Array = []
 order.resize(count)
 order.fill(-1)
 var owners: Dictionary = {}
 var finished_prefix: int = 0
 for index in range(count):
  var entry: Variant = participants[index]
  if not entry is Dictionary or typeof(entry.get("owner")) != TYPE_STRING or entry.owner.strip_edges().is_empty() or owners.has(entry.owner):
   return _error("unique explicit participant owners required")
  for key: String in ["lap_2c","lap_limit_30","rank_3c"]:
   if typeof(entry.get(key)) != TYPE_INT:
    return _error("integer source lap, limit and previous rank required")
  if entry.lap_2c < 0 or entry.lap_2c > 0x7fffffff or entry.lap_limit_30 < 1 or entry.lap_limit_30 > 0x7fffffff or entry.rank_3c < 0 or entry.rank_3c > count:
   return _error("source participant fields outside supported domain")
  if not _number(entry.get("progress_34")):
   return _error("finite source progress required")
  var progress: float = PackedFloat32Array([float(entry.progress_34)])[0]
  if not is_finite(progress):
   return _error("source progress float32 overflow")
  var next: Dictionary = entry.duplicate(true)
  next.progress_34 = progress
  var finished: bool = next.lap_2c > next.lap_limit_30
  if finished and next.rank_3c == 0:
   return _error("finished participant requires existing rank")
  var previous_rank: int = next.rank_3c if next.rank_3c != 0 else index+1
  if order[previous_rank-1] != -1:
   return _error("previous source ranks must resolve a unique roster order")
  order[previous_rank-1] = index
  if finished:
   finished_prefix = maxi(finished_prefix,previous_rank)
  next.rank_3c = previous_rank
  owners[next.owner] = true
  roster.append(next)
 for position in range(finished_prefix,count-1):
  var left: int = order[position]
  var right: int = order[position+1]
  var left_score: float = float(roster[left].lap_2c)+roster[left].progress_34
  var right_score: float = float(roster[right].lap_2c)+roster[right].progress_34
  if left_score < right_score:
   order[position] = right
   order[position+1] = left
  roster[order[position]].rank_3c = position+1
 if finished_prefix < count:
  roster[order[count-1]].rank_3c = count
 var ranks: Dictionary = {}
 var owner_order: Array = []
 for index: int in order:
  owner_order.append(roster[index].owner)
  ranks[roster[index].owner] = roster[index].rank_3c
 return {"valid":true,"participants":roster,"ranks":ranks,"order":owner_order,"count":count,"finished_prefix":finished_prefix,"source_passes":1,"float80_parity_verified":false}

static func _number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))
static func _error(message: String) -> Dictionary:
 return {"valid":false,"error":message}
