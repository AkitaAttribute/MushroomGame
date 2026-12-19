extends SceneTree
const World = preload("res://scripts/world.gd")
var failures: Array[String] = []
func check(ok: bool, id: String) -> void:
    if not ok:
        failures.append(id)
        push_error("ITERATION2_FAIL " + id)
func _initialize() -> void:
    call_deferred("run")
func run() -> void:
    var w := World.new()
    root.add_child(w)
    w.set_process(false)
    var dirt := w.first_cell("dirt")
    var point := Vector3(dirt.x * w.TILE_SIZE, 0, dirt.y * w.TILE_SIZE)
    var batch: Dictionary = w.terrain_batches[dirt]
    var before: Transform3D = (batch["batch"] as MultiMeshInstance3D).multimesh.get_instance_transform(int(batch["index"]))
    w.footprint(point, false, 0)
    var after: Transform3D = (batch["batch"] as MultiMeshInstance3D).multimesh.get_instance_transform(int(batch["index"]))
    check(before == after, "CL-02 original tile retained")
    check(w.terrain_deformation[dirt]["mesh"] != null, "CL-02 overlay exists")
    var genes := w.planted_genes()
    genes["stages"] = 1
    genes["crowd_limit"] = 20
    genes["crowd_radius"] = 2.0
    var generated := w.spawn_mushroom(Vector3(400, 0, 400), "iron", genes, 0, true)
    var planted := w.spawn_mushroom(point, "copper", genes, 0, false)
    var data: Dictionary = {}
    for mushroom in w.mushrooms:
        if int(mushroom["item"]["id"]) == int(planted["id"]):
            data = mushroom
            break
    check(not data.is_empty(), "CL-07 planted parent")
    if not data.is_empty():
        data["next_spread_ticks"] = 1
        var before_count := w.mushrooms.size()
        for i in range(12):
            w.spread_tick(data)
            if w.mushrooms.size() > before_count:
                break
        check(w.mushrooms.size() > before_count, "CL-07 mature spread")
        var offspring_found := false
        for child in w.mushrooms:
            if int(child["item"]["id"]) != int(planted["id"]) and not bool(child["generated"]) and child["item"]["genes"] == genes:
                offspring_found = true
        check(offspring_found, "CL-07 inherited genes")
    var generated_data: Dictionary = {}
    for mushroom in w.mushrooms:
        if int(mushroom["item"]["id"]) == int(generated["id"]):
            generated_data = mushroom
    var n := w.mushrooms.size()
    w.growth_tick()
    check(w.mushrooms.size() >= n, "CL-07 generation stable")
    check(w.crosshair_target(point + Vector3(0, 0.32, 2), Vector3(0, 0, -1)).has("item"), "CL-05 crosshair picks target")
    if failures.is_empty():
        print("ITERATION2_PASS")
        quit(0)
    else:
        print("ITERATION2_FAILED ", failures)
        quit(1)
