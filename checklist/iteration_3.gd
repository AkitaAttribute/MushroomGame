extends SceneTree
const World = preload("res://scripts/world.gd")
var failures: Array[String] = []
func check(ok: bool, id: String) -> void:
    if not ok:
        failures.append(id)
        push_error(id)
func _initialize() -> void:
    call_deferred("run")
func run() -> void:
    var w := World.new()
    root.add_child(w)
    w.set_process(false)
    var cell := w.first_cell("dirt")
    var batch: Dictionary = w.terrain_batches[cell]
    var original_material: Material = (batch["batch"] as MultiMeshInstance3D).material_override
    var original_transform: Transform3D = (batch["batch"] as MultiMeshInstance3D).multimesh.get_instance_transform(int(batch["index"]))
    var point := Vector3(cell.x * w.TILE_SIZE, 0, cell.y * w.TILE_SIZE)
    w.footprint(point, false, 0.0)
    var overlay: MeshInstance3D = w.terrain_deformation[cell]["mesh"]
    check((batch["batch"] as MultiMeshInstance3D).material_override == original_material, "CL3-01 original tile material preserved")
    check((batch["batch"] as MultiMeshInstance3D).multimesh.get_instance_transform(int(batch["index"])) == original_transform, "CL3-01 original tile transform preserved")
    var overlay_vertices: PackedVector3Array = overlay.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
    check(overlay_vertices.size() < 100, "CL3-01 local footprint mesh")
    for vertex in overlay_vertices:
        check(absf(vertex.x) < 0.5 and absf(vertex.z) < 0.5, "CL3-01 no full tile overlay")
    check(w.growth_timer != null and w.growth_timer.wait_time == w.TICK_SECONDS, "CL3-02 event timer")
    w.on_growth_timeout()
    check(w.pending_growth.size() > 0, "CL3-02 event schedules work")
    var previous := w.growth_cursor
    w.process_growth_batch()
    check(w.growth_cursor <= previous + w.GROWTH_BUDGET, "CL3-02 bounded frame work")
    if failures.is_empty():
        print("ITERATION3_PASS")
        quit(0)
    else:
        print("ITERATION3_FAILED ", failures)
        quit(1)
