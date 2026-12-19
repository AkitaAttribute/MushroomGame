extends SceneTree
const World = preload("res://scripts/world.gd")
const Game = preload("res://scripts/main.gd")
var failures: Array[String] = []
func check(ok: bool, id: String) -> void:
    if not ok:
        failures.append(id)
        push_error("ITERATION5_FAIL " + id)
func _initialize() -> void:
    call_deferred("run")
func run() -> void:
    var w := World.new()
    root.add_child(w)
    w.set_process(false)
    w.growth_timer.stop()
    check(w.has_method("diagnostic_snapshot"), "CL5-01 diagnostics snapshot")
    check(w.has_method("diagnostic_text"), "CL5-01 copyable diagnostics")
    check(w.has_method("schedule_mushroom"), "CL5-02 per-mushroom event scheduler")
    check(w.has_method("schedule_woken_neighbors"), "CL5-02 harvest wake scheduler")
    check(w.has_method("schedule_next_growth"), "CL5-02 nonblocking scheduling")
    var g := Game.new()
    check(g.has_method("copy_diagnostic_logs"), "CL5-03 copy logs handler")
    check(g.has_method("set_simulation_paused"), "CL5-04 simulation pause")
    if failures.is_empty():
        print("ITERATION5_PASS")
        quit(0)
    else:
        print("ITERATION5_FAILED ", failures)
        quit(1)
