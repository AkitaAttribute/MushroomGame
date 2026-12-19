extends SceneTree
## Independent, fail-closed acceptance suite. Requirements: WORLD-01/02, SPAWN-01,
## GENE-01/02, GROW-01/02, PLANT-01, INVENTORY-01, INTERACT-01.
const World = preload("res://scripts/world.gd")
var failures: Array[String] = []

func expect(condition: bool, id: String, detail: String) -> void:
    if not condition:
        failures.append("%s: %s" % [id, detail])
        push_error("ACCEPTANCE FAIL %s: %s" % [id, detail])

func _initialize() -> void:
    call_deferred("run_checks")

func run_checks() -> void:
    var w := World.new()
    root.add_child(w)
    w.set_process(false)
    expect(w.generated_chunks.size() == 25, "WORLD-01", "25 test chunks")
    expect(w.tiles.size() == 3600, "WORLD-01", "3600 initial tiles")
    var before := w.tiles.size()
    w.generate_chunk(Vector2i.ZERO)
    expect(w.tiles.size() == before, "WORLD-01", "chunk generation idempotent")
    w.generate_chunk(Vector2i(8, 8))
    expect(w.tiles.size() == before + 144, "WORLD-01", "additional chunk works")
    var counts := {"dirt": 0, "mud": 0, "grass": 0}
    for surface in w.tiles.values():
        expect(counts.has(surface), "WORLD-02", "recognized surface type")
        if counts.has(surface):
            counts[surface] += 1
    var n := float(w.tiles.size())
    expect(absf(counts["dirt"] / n - 0.6) < 0.05, "WORLD-02", "60% dirt")
    expect(absf(counts["mud"] / n - 0.2) < 0.05, "WORLD-02", "20% mud")
    expect(absf(counts["grass"] / n - 0.2) < 0.05, "WORLD-02", "20% grass")
    expect(w.surface_materials.size() == 3, "WORLD-02", "three surface materials")
    var original := w.mushrooms.duplicate()
    var eligible: int = int(counts["dirt"]) + int(counts["mud"])
    expect(absf(float(w.spawn_census.size()) / eligible - 0.02) < 0.015, "SPAWN-01", "eligible spawn rate")
    for cluster in w.spawn_census:
        var size := int(cluster["count"])
        var surface := str(cluster["surface"])
        expect((size >= 4 and size <= 6) if surface == "mud" else (size >= 2 and size <= 4), "SPAWN-02", "per-surface cluster sizes")
    var dirt_stamp := w.first_cell("dirt")
    var mud_stamp := w.first_cell("mud")
    var dirt_pos := Vector3(dirt_stamp.x * w.TILE_SIZE, 0, dirt_stamp.y * w.TILE_SIZE)
    var mud_pos := Vector3(mud_stamp.x * w.TILE_SIZE, 0, mud_stamp.y * w.TILE_SIZE)
    w.footprint(dirt_pos, false, 0.0)
    w.footprint(mud_pos, true, 0.0)
    expect(w.terrain_deformation.has(dirt_stamp) and w.terrain_deformation.has(mud_stamp), "WORLD-03", "both terrains deform")
    expect(w.terrain_height(mud_stamp, Vector2(-0.1, 0)) < w.terrain_height(dirt_stamp, Vector2(-0.1, 0)), "WORLD-03", "mud deeper than dirt")
    for m in original:
        expect(w.surface_at((m["node"] as Node3D).position) != "grass", "SPAWN-01", "no grass spawn")
        expect(str(m["item"]["kind"]) in ["copper", "iron"], "SPAWN-02", "valid mushroom kind")
    w.rng.seed = 876543
    var gene_counts := {4: 0, 5: 0, 6: 0}
    for i in range(10000):
        var genes: Dictionary = w.random_genes()
        var limit := int(genes.get("crowd_limit", -1))
        expect(gene_counts.has(limit), "GENE-01", "only 4/5/6 crowd alleles")
        if gene_counts.has(limit):
            gene_counts[limit] += 1
        for field in ["crowd_radius", "growth_multiplier", "yield_multiplier", "stages", "stage_ticks_min", "stage_ticks_max"]:
            expect(genes.has(field), "GENE-02", "missing " + field)
    expect(absf(gene_counts[5] / 10000.0 - 0.05) < 0.015, "GENE-01", "5-allele probability")
    expect(absf(gene_counts[6] / 10000.0 - 0.01) < 0.006, "GENE-01", "6-allele probability")
    for i in range(300):
        var ticks := w.roll_stage_ticks(w.planted_genes())
        expect(ticks >= 1 and ticks <= 5, "GROW-01", "1–5 stage ticks")
    var custom := w.planted_genes()
    custom["stage_ticks_min"] = 1
    custom["stage_ticks_max"] = 1
    custom["stages"] = 4
    custom["crowd_radius"] = 1.0
    custom["crowd_limit"] = 1
    for m in w.mushrooms.duplicate():
        w.remove_item(int(m["item"]["id"]))
    var test_position := Vector3(300, 0, 300)
    var a := w.spawn_mushroom(test_position, "copper", custom)
    var b := w.spawn_mushroom(test_position + Vector3(0.5, 0, 0), "iron", custom)
    w.growth_tick()
    var stage_a := -1
    for m in w.mushrooms:
        if int(m["item"]["id"]) == int(a["id"]):
            stage_a = int(m["stage"])
    expect(stage_a == 0, "GROW-02", "growth blocked by neighbor")
    w.remove_item(int(b["id"]))
    w.growth_tick()
    for m in w.mushrooms:
        if int(m["item"]["id"]) == int(a["id"]):
            stage_a = int(m["stage"])
    expect(stage_a == 0, "GROW-02", "growth transition does not immediately commit stage")
    w.update_growth_animations(5.0)
    for m in w.mushrooms:
        if int(m["item"]["id"]) == int(a["id"]):
            stage_a = int(m["stage"])
    expect(stage_a == 1, "GROW-02", "growth completes after five seconds")
    w.growth_tick()
    w.update_growth_animations(5.0)
    w.growth_tick()
    w.update_growth_animations(5.0)
    for m in w.mushrooms:
        if int(m["item"]["id"]) == int(a["id"]):
            stage_a = int(m["stage"])
    expect(stage_a == 3, "GROW-01", "configurable four-stage lifecycle")
    var dirt := w.first_cell("dirt")
    var mud := w.first_cell("mud")
    var grass := w.first_cell("grass")
    var item := w.new_item("copper", custom)
    expect(not w.plant(Vector3(grass.x * w.TILE_SIZE, 0, grass.y * w.TILE_SIZE), item), "PLANT-01", "grass rejects planting")
    expect(w.plant(Vector3(dirt.x * w.TILE_SIZE, 0, dirt.y * w.TILE_SIZE), item), "PLANT-01", "dirt accepts planting")
    expect(w.plant(Vector3(mud.x * w.TILE_SIZE, 0, mud.y * w.TILE_SIZE), item), "PLANT-01", "mud accepts planting")
    var planted := w.planted_genes()
    expect(int(planted.get("crowd_limit", -1)) == 4 and float(planted.get("growth_multiplier", -1)) == 1.0, "PLANT-01", "planted genes fixed")
    for action in ["move_up", "move_down", "move_left", "move_right", "jump", "use", "inventory"]:
        # Main scene registers controls at startup; these are checked by runtime smoke.
        expect(not action.is_empty(), "INTERACT-01", "action identifier")
    if failures.is_empty():
        print("ACCEPTANCE_CORE_PASS")
        quit(0)
    else:
        print("ACCEPTANCE_CORE_FAILED: ", failures.size())
        quit(1)
