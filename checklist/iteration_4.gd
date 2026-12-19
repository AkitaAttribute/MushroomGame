extends SceneTree
const World = preload("res://scripts/world.gd")
var failures: Array[String] = []
func check(ok: bool, id: String) -> void:
    if not ok:
        failures.append(id)
        push_error("ITERATION4_FAIL " + id)
func _initialize() -> void:
    call_deferred("run")
func run() -> void:
    var w := World.new()
    root.add_child(w)
    w.set_process(false)
    w.growth_timer.stop()
    for m in w.mushrooms.duplicate():
        w.remove_item(int(m["item"]["id"]))
    var cell := w.first_cell("dirt")
    var center := Vector3(cell.x * w.TILE_SIZE, 0, cell.y * w.TILE_SIZE)
    var genes := w.planted_genes()
    genes["stage_ticks_min"] = 1
    genes["stage_ticks_max"] = 1
    genes["crowd_limit"] = 20
    genes["stages"] = 3
    var item := w.spawn_mushroom(center, "copper", genes)
    var parent: Dictionary = {}
    for data in w.mushrooms:
        if int(data["item"]["id"]) == int(item["id"]):
            parent = data
    check(w.SPREAD_RADIUS <= 0.72, "CL4-01 close spread radius")
    check(w.SPREAD_MIN_RADIUS >= 0.30, "CL4-01 minimum spread radius")
    check(w.MIN_MUSHROOM_DISTANCE >= 0.48, "CL6-01 minimum actual mushroom separation")
    var initial_scale: float = (parent["node"] as Node3D).scale.x
    w.advance_mushroom(parent)
    check(bool(parent.get("growing", false)), "CL4-02 growth starts transition")
    check(int(parent["stage"]) == 0, "CL4-02 stage not finalized immediately")
    w.advance_mushroom(parent)
    check(int(parent["ticks"]) == 0, "CL4-02 no new ticks during transition")
    w.update_growth_animations(2.5)
    var mid: float = (parent["node"] as Node3D).scale.x
    check(mid > initial_scale and mid < 0.725, "CL4-02 continuous half-scale")
    w.update_growth_animations(2.5)
    check(int(parent["stage"]) == 1 and not bool(parent.get("growing", false)), "CL4-02 stage completes at five seconds")
    check(absf((parent["node"] as Node3D).scale.x - 0.725) < 0.005, "CL4-02 final stage scale")
    parent["stage"] = 2
    w.resize_mushroom(parent)
    parent["next_spread_ticks"] = 1
    var n := w.mushrooms.size()
    for i in range(20):
        w.spread_tick(parent)
        if w.mushrooms.size() > n:
            break
    check(w.mushrooms.size() > n, "CL4-01 close reproduction")
    for child in w.mushrooms:
        if int(child["item"]["id"]) != int(item["id"]):
            var distance := (child["node"] as Node3D).position.distance_to(center)
            check(distance >= w.SPREAD_MIN_RADIUS - 0.001 and distance <= w.SPREAD_RADIUS + 0.001, "CL4-01 distance range")
            check(child["item"]["genes"] == genes, "CL4-01 genes inherited")
    # Force a completely blocked local neighborhood, then verify that repeated
    # ticks do no work until a harvest signals the nearby vacancy.
    for m in w.mushrooms.duplicate():
        if int(m["item"]["id"]) != int(item["id"]):
            w.remove_item(int(m["item"]["id"]))
    var blockers: Array[Dictionary] = []
    for i in range(16):
        var angle := TAU * float(i) / 16.0
        var position := center + Vector3(cos(angle) * 0.55, 0, sin(angle) * 0.55)
        var blocker := w.spawn_mushroom(position, "iron", genes, 2, true)
        blockers.append(blocker)
    # Force a reproduction attempt: normal intervening ticks now skip costly scans.
    parent["next_spread_ticks"] = 1
    parent["spread_ticks"] = 0
    w.spread_tick(parent)
    check(bool(parent.get("spread_dormant", false)), "CL4-03 no-target dormant state")
    w.pending_growth.clear()
    w.on_growth_timeout()
    check(not w.pending_growth.has(parent), "CL4-04 dormant omitted from event queue")
    var old_checks: int = int(parent.get("spread_searches", 0))
    for i in range(5):
        w.spread_tick(parent)
    check(int(parent.get("spread_searches", 0)) == old_checks, "CL4-03 dormant skips searches")
    w.remove_item(int(blockers[0]["id"]))
    check(not bool(parent.get("spread_dormant", false)), "CL4-03 nearby harvest wakes")
    w.pending_growth.clear()
    w.on_growth_timeout()
    check(w.pending_growth.has(parent), "CL4-04 awakened parent reenters queue")
    check(w.spatial_buckets.size() > 0, "CL4-04 spatial index exists")
    # CL6-02: An animation already in progress cannot finish while overcrowded.
    var blocked_genes := w.planted_genes()
    blocked_genes["crowd_limit"] = 1
    blocked_genes["stage_ticks_min"] = 1
    blocked_genes["stage_ticks_max"] = 1
    var blocked_item := w.spawn_mushroom(center + Vector3(4.0, 0, 0), "copper", blocked_genes)
    var blocked: Dictionary = {}
    for entry in w.mushrooms:
        if int(entry["item"]["id"]) == int(blocked_item["id"]):
            blocked = entry
    w.advance_mushroom(blocked)
    check(bool(blocked["growing"]), "CL6-02 transition begins")
    var obstructing := w.spawn_mushroom(center + Vector3(4.6, 0, 0), "iron", blocked_genes, 2, true)
    w.update_growth_animations(5.0)
    check(int(blocked["stage"]) == 0 and bool(blocked["growing"]), "CL6-02 no stage completion while crowded")
    w.remove_item(int(obstructing["id"]))
    w.update_growth_animations(5.0)
    check(int(blocked["stage"]) == 1 and not bool(blocked["growing"]), "CL6-02 growth resumes after harvest")
    if failures.is_empty():
        print("ITERATION4_PASS")
        quit(0)
    else:
        print("ITERATION4_FAILED ", failures)
        quit(1)
