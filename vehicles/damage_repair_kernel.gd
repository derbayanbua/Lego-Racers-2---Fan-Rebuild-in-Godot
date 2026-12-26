# Limited scalar/part contracts: 004447f0, 00444530, 00444580,
# 0043f4e0/0043f4a0/0043f560 and 0043f520/0043f710.
# See docs/DAMAGE_REPAIR_HANDOFF.json and RUN_21/22/23_RESULTS.json.
# No animation, impulses, child allocation, ambiguous detach argument, time units,
# automatic upper-region part thresholds or physical damage effects are inferred.
# Part methods project only status+1b0 and counter+70; callbacks are not executed.
extends RefCounted

static func hit(current: Variant, amount: Variant, threshold: Variant, repair_gate: Variant, source_stores: bool = false) -> Dictionary:
    if not _number(current) or not _number(amount) or not _nonnegative(threshold) or not _number(repair_gate):
        return _invalid("hit requires finite signed amount and nonnegative threshold")
    if source_stores:
        current = _source_f32(current)
        amount = _source_f32(amount)
        threshold = _source_f32(threshold)
        repair_gate = _source_f32(repair_gate)
        if not _number(current) or not _number(amount) or not _number(threshold) or not _number(repair_gate):
            return _invalid("source damage float32 input overflow")
    if float(current) <= 0.0 or float(repair_gate) != 0.0:
        return {"valid": true, "accepted": false, "current": float(current), "terminal": false, "effects": [], "upper_before_lower": float(current), "lower_amount": 0.0, "upper_parts_unresolved": false, "error": ""}
    var proposed: float = float(current) - float(amount)
    if source_stores:
        proposed = _source_f32(proposed) #00444836 FSTP stack before threshold comparison.
    if not is_finite(proposed):
        return _invalid("signed hit subtraction overflow")
    var upper: float = float(current)
    var lower_amount: float = float(amount)
    var upper_changed: bool = false
    if float(current) >= float(threshold):
        upper = maxf(proposed, float(threshold))
        lower_amount = float(threshold) - proposed if proposed < float(threshold) else 0.0
        if source_stores:
            lower_amount = _source_f32(lower_amount) #00444876
        upper_changed = upper != float(current)
    var result: Dictionary = {"valid": true, "current": upper, "terminal": false, "effects": [], "error": ""}
    if lower_amount != 0.0:
        result = lower_damage(upper, lower_amount, source_stores)
    if not result.valid:
        return result
    result.accepted = true
    result.upper_before_lower = upper
    result.lower_amount = lower_amount
    # Upper-part threshold dispatch is deliberately not simulated in this projection.
    result.upper_parts_unresolved = upper_changed
    return result


static func lower_damage(current: Variant, amount: Variant, source_stores: bool = false) -> Dictionary:
    if not _number(current) or not _number(amount):
        return _invalid("lower damage requires finite current and signed amount")
    var next: float = float(current) - float(amount)
    if not is_finite(next):
        return _invalid("lower damage overflow")
    if source_stores and not is_finite(_source_f32(next)):
        return _invalid("source lower damage float32 overflow")
    var terminal: bool = next <= 0.0
    var effects: Array = []
    if terminal:
        effects = [{"target": "0043f4a0", "receiver": "car+298", "argument": 5}, {"slot": 0x34, "receiver": "car+28c"}]
    return {"valid": true, "current": 0.0 if terminal else (_source_f32(next) if source_stores else next), "terminal": terminal, "effects": effects, "error": ""}


# 00444580 is addition without an upper clamp; the full pit/threshold driver is excluded.
static func add_repair_scalar(current: Variant, amount: Variant) -> Dictionary:
    if not _number(current) or not _nonnegative(amount):
        return _invalid("repair addition requires finite current and nonnegative amount")
    var next: float = float(current) + float(amount)
    if not is_finite(next):
        return _invalid("repair addition overflow")
    return {"valid": true, "current": next, "error": ""}


static func detach_one(flags: Array, count: Variant) -> Dictionary:
    if not _parts_valid(flags, count):
        return _invalid("parts require uint32 flags and integer counter")
    var next: Array = flags.duplicate()
    var selected: int = -1
    for index: int in range(next.size()):
        if (int(next[index]) & 1) != 0:
            selected = index
            next[index] = (int(next[index]) & 0xfffffffe) | 4
            break
    return {"valid": true, "flags": next, "count": int(count) - (1 if selected >= 0 else 0), "selected": selected, "error": ""}


static func restore_one(flags: Array, count: Variant, argument: Variant) -> Dictionary:
    if not _parts_valid(flags, count) or not _number(argument):
        return _invalid("restore requires uint32 flags, integer counter and finite argument")
    var next: Array = flags.duplicate()
    var selected: int = -1
    for index: int in range(next.size() - 1, -1, -1):
        if (int(next[index]) & 4) != 0:
            selected = index
            # 0043f710 first clears bit8, then clears4 and sets1 or2.
            next[index] = (int(next[index]) & 0xfffffff3) | (1 if float(argument) == 0.0 else 2)
            break
    return {"valid": true, "flags": next, "count": int(count) + (1 if selected >= 0 else 0), "selected": selected, "error": ""}


static func terminal_detach(flags: Array, count: Variant) -> Dictionary:
    if not _parts_valid(flags, count):
        return _invalid("parts require uint32 flags and integer counter")
    var next: Array = flags.duplicate()
    var selected: Array = []
    for index: int in range(next.size()):
        if (int(next[index]) & 12) == 0:
            next[index] = (int(next[index]) & 0xfffffffe) | 4
            selected.append(index)
    return {"valid": true, "flags": next, "count": int(count) - selected.size(), "selected": selected, "error": ""}


static func _parts_valid(flags: Array, count: Variant) -> bool:
    if typeof(count) != TYPE_INT or count < 0 or count > 0x7fffffff:
        return false
    for value: Variant in flags:
        if typeof(value) != TYPE_INT or value < 0 or value > 0xffffffff:
            return false
    return true


static func _number(value: Variant) -> bool:
    return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


static func _nonnegative(value: Variant) -> bool:
    return _number(value) and float(value) >= 0.0


static func _invalid(reason: String) -> Dictionary:
    return {"valid": false, "error": reason}

# [O]004447f0 upper threshold dispatch ->0043f4e0 first active child ->
# 0043f560 flag/count; lower terminal00444530 ->0043f4a0 all eligible.
# Evidence work/binary/hit-effects.c and docs/DAMAGE_REPAIR_HANDOFF.json. Explicit part profile only;
# no allocation, animation, random part impulse or driving modifier is inferred.
static func validate_part_profile(flags: Variant, count: Variant, step: Variant) -> bool:
    if not flags is Array or not _parts_valid(flags,count) or count > flags.size() or not _number(step) or float(step) <= 0.0:
        return false
    var active: int = 0
    for value: int in flags:
        if (value & 1) != 0 and (value & 12) == 0:
            active += 1
    # Do not assume every present part has bit1:0043f710 can restore as state2.
    # Every PRESENT bit1 child must fit the remaining counter. Detached bit2
    # can complete as flags6->5 via0043f430 without changing the counter; do
    # not count a combined detached/pending flag as an attached part.
    return active <= count

static func hit_with_parts(current: Variant, amount: Variant, threshold: Variant, repair_gate: Variant, flags: Variant, count: Variant, step: Variant, source_stores: bool = false) -> Dictionary:
    if not validate_part_profile(flags,count,step):
        return _invalid("explicit uint32 parts, consistent counter and positive step required")
    if source_stores:
        if not _number(current) or not _number(amount) or not _nonnegative(threshold) or not _number(repair_gate):
            return _invalid("source parts require finite scalars")
        current = _source_f32(current)
        amount = _source_f32(amount)
        threshold = _source_f32(threshold)
        repair_gate = _source_f32(repair_gate)
    var result: Dictionary = hit(current,amount,threshold,repair_gate,source_stores)
    if not result.valid:
        return result
    var next_flags: Array = flags.duplicate()
    var next_count: int = count
    var events: Array = []
    if result.accepted and float(current) >= float(threshold):
        var before_upper: float = float(current) - float(threshold)
        var after_upper: float = result.upper_before_lower - float(threshold)
        var boundary: float = float(next_count - 1) * float(step)
        if not is_finite(boundary):
            return _invalid("source part boundary overflow")
        if source_stores:
            before_upper = _source_f32(_source_f32(current) - _source_f32(threshold)) #0044488f
            after_upper = _source_f32(result.upper_before_lower - _source_f32(threshold)) #004448a2
            step = _source_f32(step)
            boundary = _source_f32(float(next_count - 1) * step) #004448b0
            if not _number(before_upper) or not _number(after_upper) or not _number(boundary) or not _number(step):
                return _invalid("source part float32 overflow")
        var iterations: int = 0
        while before_upper != after_upper:
            # Execution budget is a fail-closed projection safeguard, not an original
            # part/profile limit. No partial caller state is committed on error.
            if iterations >= 10000:
                return _invalid("source part dispatch exceeds bounded projection domain")
            var decrement: float = minf(before_upper - after_upper,float(step))
            var next_upper: float = _source_f32(before_upper - decrement) if source_stores else before_upper - decrement
            if not is_finite(next_upper) or next_upper == before_upper or decrement == 0.0:
                return _invalid("source part dispatch cannot progress in finite scalar domain")
            before_upper = next_upper
            if before_upper <= boundary:
                var detached: Dictionary = detach_one(next_flags,next_count)
                if not detached.valid or detached.count < 0:
                    return _invalid("source part dispatch counter underflow")
                next_flags = detached.flags
                next_count = detached.count
                if detached.selected >= 0:
                    events.append({"kind":"upper_detach","part_index":detached.selected,"argument":5.0,"source":"0043f4e0/0043f560"})
                boundary = _source_f32(boundary - float(step)) if source_stores else boundary - float(step)
            iterations += 1
    if result.accepted and result.terminal:
        var detached: Dictionary = terminal_detach(next_flags,next_count)
        if not detached.valid or detached.count < 0:
            return _invalid("terminal parts exceed explicit remaining counter")
        next_flags = detached.flags
        next_count = detached.count
        for index: int in detached.selected:
            events.append({"kind":"terminal_detach","part_index":index,"argument":5.0,"source":"0043f4a0/0043f560"})
    result.part_flags = next_flags
    result.part_count = next_count
    result.part_events = events
    result.upper_parts_unresolved = false
    result.parts_state_projected = true
    result.unresolved_part_effects = ["visual_detach","random_child_impulse","audio_and_animation","driving_feedback"]
    return result

# Source-only store projection. Legacy mathematical kernels keep binary64 behavior.
# F32 stores use the existing Rebuild nearest/even host policy; this is not x87
# startup/control-word or complete extended-intermediate parity verification.
static func source_hit(current: Variant, amount: Variant, threshold: Variant, repair_gate: Variant, flags: Variant = null, count: Variant = null, step: Variant = null) -> Dictionary:
 var result: Dictionary = hit(current,amount,threshold,repair_gate,true) if flags == null else hit_with_parts(current,amount,threshold,repair_gate,flags,count,step,true)
 if result.valid:
  result.source_float32_stores = true
  result.float32_rounding_policy = "rebuild_nearest_even"
 return result

static func _source_f32(value: float) -> float:
 return PackedFloat32Array([value])[0]
