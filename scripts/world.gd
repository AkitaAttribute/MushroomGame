extends Node3D
class_name MushroomWorld

# Generation is per chunk: increase TEST_RADIUS or request generate_chunk()
# for additional coordinates without modifying world/inventory/gameplay logic.
const CHUNK_SIZE := 12
const TILE_SIZE := 2.0
const TEST_RADIUS := 2
const CLUSTER_CHANCE := 0.02
const TICK_SECONDS := 1.0
const STAGES := 3
const STAGE_TICKS_MIN := 1
const STAGE_TICKS_MAX := 5
const CROWD_RADIUS := 1.65
const DEFAULT_CROWD_LIMIT := 4
const GRASS_COLOR := Color(0.19, 0.39, 0.13)
const DIRT_COLOR := Color(0.38, 0.24, 0.13)
const MUD_COLOR := Color(0.22, 0.16, 0.13)
var rng := RandomNumberGenerator.new()
var tiles: Dictionary = {}
var mushrooms: Array[Dictionary] = []
var footprints: Array[Node3D] = []
var generated_chunks: Dictionary = {}
var growth_timer: Timer
var pending_growth: Array[Dictionary] = []
var growth_cursor := 0
const GROWTH_BUDGET := 24
var next_id := 1
var terrain_root: Node3D
var fungus_root: Node3D
var surface_materials: Dictionary = {}
var grass_material: StandardMaterial3D
var spawn_census: Array[Dictionary] = []
var terrain_deformation: Dictionary = {}
var terrain_batches: Dictionary = {}
const SPREAD_TICKS_MIN := 2
const SPREAD_TICKS_MAX := 8
const SPREAD_MIN_RADIUS := 0.30
const SPREAD_RADIUS := 0.72
const SPREAD_ATTEMPTS := 32
const MIN_MUSHROOM_DISTANCE := 0.48
const STAGE_TRANSITION_SECONDS := 5.0
const SPATIAL_CELL_SIZE := 1.0
var spatial_buckets: Dictionary = {}
var active_growth: Array[Dictionary] = []
# Scheduled by individual mushroom ID; no population-wide timer sweep.
var simulation_tick := 0
var scheduled_events: Dictionary = {}
var scheduled_ids: Dictionary = {}
var diagnostics: Array[String] = []
const LOG_LIMIT := 240
var diag_seconds := 0.0
var diag_counters := {"scheduled": 0, "processed": 0, "neighbor_queries": 0, "spread_checks": 0, "spawned": 0, "harvested": 0, "slow_frames": 0, "max_batch": 0}
var diag_peak_frame_ms := 0.0

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_PAUSABLE
    rng.randomize()
    for kind in ["dirt", "mud", "grass"]:
        surface_materials[kind] = material(DIRT_COLOR if kind == "dirt" else (MUD_COLOR if kind == "mud" else GRASS_COLOR))
    grass_material = material(GRASS_COLOR.lightened(0.15))
    growth_timer = Timer.new()
    growth_timer.wait_time = TICK_SECONDS
    growth_timer.autostart = true
    growth_timer.timeout.connect(on_growth_timeout)
    add_child(growth_timer)
    terrain_root = Node3D.new()
    terrain_root.name = "Terrain"
    add_child(terrain_root)
    fungus_root = Node3D.new()
    fungus_root.name = "Mushrooms"
    add_child(fungus_root)
    for x in range(-TEST_RADIUS, TEST_RADIUS + 1):
        for z in range(-TEST_RADIUS, TEST_RADIUS + 1):
            generate_chunk(Vector2i(x, z))

func _process(delta: float) -> void:
    var start_usec := Time.get_ticks_usec()
    update_growth_animations(delta)
    process_growth_batch()
    var elapsed_ms := float(Time.get_ticks_usec() - start_usec) / 1000.0
    diag_peak_frame_ms = maxf(diag_peak_frame_ms, elapsed_ms)
    if delta > 0.05 or elapsed_ms > 12.0:
        diag_counters["slow_frames"] += 1
    diag_seconds += delta
    if diag_seconds >= 1.0:
        diag_seconds -= 1.0
        record_diagnostics()

func eligible_for_tick(data: Dictionary) -> bool:
    if bool(data.get("growing", false)) or bool(data.get("spread_dormant", false)):
        return false
    var genes: Dictionary = data["item"]["genes"]
    return not (bool(data.get("generated", false)) and int(data["stage"]) >= int(genes.get("stages", STAGES)) - 1)

func schedule_mushroom(data: Dictionary, delay_ticks: int = 1) -> void:
    if not eligible_for_tick(data):
        return
    var id := int(data["item"]["id"])
    if scheduled_ids.has(id):
        return
    var due := simulation_tick + maxi(1, delay_ticks)
    if not scheduled_events.has(due):
        scheduled_events[due] = []
    scheduled_events[due].append(data)
    scheduled_ids[id] = due
    diag_counters["scheduled"] += 1

func schedule_next_growth(data: Dictionary) -> void:
    schedule_mushroom(data)

func schedule_woken_neighbors(position: Vector3) -> void:
    for data in neighbors_at(position, CROWD_RADIUS + SPREAD_RADIUS + 0.1):
        if bool(data.get("spread_dormant", false)):
            data["spread_dormant"] = false
            data["spread_ticks"] = 0
        schedule_mushroom(data)

func on_growth_timeout() -> void:
    simulation_tick += 1
    # Fetch only the IDs scheduled for this second; no full mushroom scan.
    var due: Array = scheduled_events.get(simulation_tick, [])
    scheduled_events.erase(simulation_tick)
    for data in due:
        var id := int(data["item"]["id"])
        scheduled_ids.erase(id)
        if mushrooms.has(data) and eligible_for_tick(data):
            pending_growth.append(data)

func process_growth_batch() -> void:
    var budget := GROWTH_BUDGET
    while budget > 0 and growth_cursor < pending_growth.size():
        var data: Dictionary = pending_growth[growth_cursor]
        growth_cursor += 1
        budget -= 1
        if mushrooms.has(data) and eligible_for_tick(data):
            advance_mushroom(data)
            diag_counters["processed"] += 1
            schedule_next_growth(data)
    diag_counters["max_batch"] = maxi(int(diag_counters["max_batch"]), GROWTH_BUDGET - budget)
    if growth_cursor >= pending_growth.size():
        pending_growth.clear()
        growth_cursor = 0

func material(color: Color) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.roughness = 1.0
    return mat

func primitive(parent: Node3D, mesh: Mesh, color: Color, at: Vector3) -> MeshInstance3D:
    var instance := MeshInstance3D.new()
    instance.mesh = mesh
    instance.material_override = material(color)
    instance.position = at
    parent.add_child(instance)
    return instance

func make_instances(parent: Node3D, mesh: Mesh, transforms: Array, surface: Material) -> void:
    if transforms.is_empty():
        return
    var multi := MultiMesh.new()
    multi.transform_format = MultiMesh.TRANSFORM_3D
    multi.mesh = mesh
    multi.instance_count = transforms.size()
    for index in range(transforms.size()):
        multi.set_instance_transform(index, transforms[index])
    var node := MultiMeshInstance3D.new()
    node.multimesh = multi
    node.material_override = surface
    parent.add_child(node)

func generate_chunk(coord: Vector2i) -> void:
    if generated_chunks.has(coord):
        return
    generated_chunks[coord] = true
    var chunk := Node3D.new()
    chunk.name = "Chunk_%d_%d" % [coord.x, coord.y]
    terrain_root.add_child(chunk)
    var batches := {"dirt": [], "mud": [], "grass": []}
    var batch_cells := {"dirt": [], "mud": [], "grass": []}
    var tufts: Array = []
    var eligible: Array[Vector2i] = []
    for ix in range(CHUNK_SIZE):
        for iz in range(CHUNK_SIZE):
            var cell := Vector2i(coord.x * CHUNK_SIZE + ix, coord.y * CHUNK_SIZE + iz)
            var roll := rng.randf()
            var kind := "dirt" if roll < 0.60 else ("mud" if roll < 0.80 else "grass")
            tiles[cell] = kind
            var center := Vector3(cell.x * TILE_SIZE, -0.1, cell.y * TILE_SIZE)
            batches[kind].append(Transform3D(Basis.IDENTITY, center))
            batch_cells[kind].append(cell)
            if kind == "grass":
                for blade in range(5):
                    var blade_scale := Vector3(rng.randf_range(0.75, 1.20), rng.randf_range(0.75, 1.50), rng.randf_range(0.75, 1.20))
                    var blade_pos := Vector3(cell.x * TILE_SIZE + rng.randf_range(-0.75, 0.75), 0.16, cell.y * TILE_SIZE + rng.randf_range(-0.75, 0.75))
                    var blade_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(blade_scale)
                    tufts.append(Transform3D(blade_basis, blade_pos))
            else:
                eligible.append(cell)
    var tile_mesh := BoxMesh.new()
    tile_mesh.size = Vector3(TILE_SIZE, 0.2, TILE_SIZE)
    for kind in batches:
        make_instances(chunk, tile_mesh, batches[kind], surface_materials[kind])
        if not batches[kind].is_empty():
            var batch: MultiMeshInstance3D = chunk.get_child(chunk.get_child_count() - 1)
            for i in range(batch_cells[kind].size()):
                terrain_batches[batch_cells[kind][i]] = {"batch": batch, "index": i, "transform": batches[kind][i], "kind": kind, "chunk": chunk}
    var grass_mesh := PrismMesh.new()
    grass_mesh.size = Vector3(0.11, 0.25, 0.10)
    make_instances(chunk, grass_mesh, tufts, grass_material)
    var body := StaticBody3D.new()
    chunk.add_child(body)
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(CHUNK_SIZE * TILE_SIZE, 0.4, CHUNK_SIZE * TILE_SIZE)
    collision.shape = shape
    collision.position = Vector3((coord.x * CHUNK_SIZE + (CHUNK_SIZE - 1) * 0.5) * TILE_SIZE, -0.2, (coord.y * CHUNK_SIZE + (CHUNK_SIZE - 1) * 0.5) * TILE_SIZE)
    body.add_child(collision)
    for cell in eligible:
        if rng.randf() < CLUSTER_CHANCE:
            var surface_kind: String = tiles[cell]
            var count := rng.randi_range(4, 6) if surface_kind == "mud" else rng.randi_range(2, 4)
            var mushroom_kind := "copper" if rng.randf() < 0.5 else "iron"
            spawn_census.append({"cell": cell, "surface": surface_kind, "count": count, "kind": mushroom_kind})
            for i in range(count):
                var position := Vector3(cell.x * TILE_SIZE + rng.randf_range(-0.75, 0.75), 0.0, cell.y * TILE_SIZE + rng.randf_range(-0.75, 0.75))
                spawn_mushroom(position, mushroom_kind, random_genes(), rng.randi_range(0, STAGES - 1), true)

func random_genes() -> Dictionary:
    # Independent alleles; even a six-member cluster can consist of four-limit individuals.
    var roll := rng.randf()
    var limit := 6 if roll < 0.01 else (5 if roll < 0.06 else DEFAULT_CROWD_LIMIT)
    return {"crowd_limit": limit, "crowd_radius": CROWD_RADIUS, "growth_multiplier": rng.randf_range(0.8, 1.2), "yield_multiplier": rng.randf_range(0.85, 1.15), "stage_ticks_min": STAGE_TICKS_MIN, "stage_ticks_max": STAGE_TICKS_MAX, "stages": STAGES}

func planted_genes() -> Dictionary:
    return {"crowd_limit": DEFAULT_CROWD_LIMIT, "crowd_radius": CROWD_RADIUS, "growth_multiplier": 1.0, "yield_multiplier": 1.0, "stage_ticks_min": STAGE_TICKS_MIN, "stage_ticks_max": STAGE_TICKS_MAX, "stages": STAGES}

func new_item(kind: String, genes: Dictionary) -> Dictionary:
    var item := {"id": next_id, "kind": kind, "genes": genes.duplicate(true)}
    next_id += 1
    return item

func spawn_mushroom(at: Vector3, kind: String, genes: Dictionary, stage: int = 0, generated: bool = false) -> Dictionary:
    var item := new_item(kind, genes)
    var root := Node3D.new()
    root.position = at
    fungus_root.add_child(root)
    var stalk := CylinderMesh.new()
    stalk.top_radius = 0.075
    stalk.bottom_radius = 0.105
    stalk.height = 0.42
    stalk.radial_segments = 7
    primitive(root, stalk, Color(0.79, 0.72, 0.60), Vector3(0, 0.21, 0))
    var cap := SphereMesh.new()
    cap.radial_segments = 7
    cap.rings = 3
    cap.radius = 0.30
    cap.height = 0.25
    primitive(root, cap, Color(0.74, 0.34, 0.10) if kind == "copper" else Color(0.72, 0.77, 0.82), Vector3(0, 0.44, 0))
    for i in range(4):
        var spot := SphereMesh.new()
        spot.radial_segments = 5
        spot.rings = 2
        spot.radius = 0.065
        spot.height = 0.045
        primitive(root, spot, Color(0.13, 0.48, 0.72) if kind == "copper" else Color(0.95, 0.46, 0.12), Vector3(rng.randf_range(-0.19, 0.19), 0.54, rng.randf_range(-0.19, 0.19)))
    var stage_count := maxi(1, int(genes.get("stages", STAGES)))
    var data := {"item": item, "node": root, "stage": clampi(stage, 0, stage_count - 1), "ticks": 0, "next_ticks": roll_stage_ticks(genes), "generated": generated, "spread_ticks": 0, "next_spread_ticks": rng.randi_range(SPREAD_TICKS_MIN, SPREAD_TICKS_MAX), "growing": false, "growth_elapsed": 0.0, "spread_dormant": false, "spread_searches": 0}
    mushrooms.append(data)
    spatial_insert(data)
    schedule_mushroom(data)
    diag_counters["spawned"] += 1
    resize_mushroom(data)
    return item

func roll_stage_ticks(genes: Dictionary) -> int:
    var low := maxi(1, int(genes.get("stage_ticks_min", STAGE_TICKS_MIN)))
    var high := maxi(low, int(genes.get("stage_ticks_max", STAGE_TICKS_MAX)))
    return rng.randi_range(low, high)

func stage_scale(stage: int, genes: Dictionary) -> float:
    var stages := maxi(1, int(genes.get("stages", STAGES)))
    return lerpf(0.45, 1.0, float(stage) / float(maxi(1, stages - 1)))

func resize_mushroom(data: Dictionary) -> void:
    var scale_value := stage_scale(int(data["stage"]), data["item"]["genes"])
    (data["node"] as Node3D).scale = Vector3.ONE * scale_value

# CL4-02: No growth tick is consumed while an animation is in flight.
# Completion, not the initial successful tick, commits the new stage.
func update_growth_animations(delta: float) -> void:
    for data in active_growth.duplicate():
        if not mushrooms.has(data):
            active_growth.erase(data)
            continue
        # A transition must never commit a stage if crowding changes midway.
        # Keep the current visible size and resume from the same progress once
        # nearby space is available again; no additional growth ticks accrue.
        var genes: Dictionary = data["item"]["genes"]
        var center: Vector3 = (data["node"] as Node3D).position
        if crowd_count(center, float(genes.get("crowd_radius", CROWD_RADIUS)), int(data["item"]["id"])) >= int(genes.get("crowd_limit", DEFAULT_CROWD_LIMIT)):
            continue
        data["growth_elapsed"] = minf(STAGE_TRANSITION_SECONDS, float(data["growth_elapsed"]) + maxf(0.0, delta))
        var progress := float(data["growth_elapsed"]) / STAGE_TRANSITION_SECONDS
        var scale_value := lerpf(stage_scale(int(data["stage"]), genes), stage_scale(int(data["stage"]) + 1, genes), progress)
        (data["node"] as Node3D).scale = Vector3.ONE * scale_value
        if progress >= 1.0:
            data["stage"] = int(data["stage"]) + 1
            data["growing"] = false
            data["growth_elapsed"] = 0.0
            data["ticks"] = 0
            data["next_ticks"] = roll_stage_ticks(genes)
            active_growth.erase(data)
            schedule_next_growth(data)

func growth_tick() -> void:
    # Deterministic test helper. Runtime uses on_growth_timeout/process_growth_batch.
    for data in mushrooms.duplicate():
        if mushrooms.has(data):
            advance_mushroom(data)

func advance_mushroom(data: Dictionary) -> void:
    if bool(data.get("growing", false)):
        return
    var genes: Dictionary = data["item"]["genes"]
    if int(data["stage"]) >= int(genes.get("stages", STAGES)) - 1:
        if not bool(data.get("generated", false)) and not bool(data.get("spread_dormant", false)):
            spread_tick(data)
        return
    var center: Vector3 = (data["node"] as Node3D).position
    if crowd_count(center, float(genes.get("crowd_radius", CROWD_RADIUS)), int(data["item"]["id"])) >= int(genes.get("crowd_limit", DEFAULT_CROWD_LIMIT)):
        return
    data["ticks"] = int(data["ticks"]) + 1
    var multiplier := maxf(0.05, float(genes.get("growth_multiplier", 1.0)))
    if int(data["ticks"]) >= maxi(1, ceili(float(data["next_ticks"]) / multiplier)):
        data["growing"] = true
        data["growth_elapsed"] = 0.0
        data["ticks"] = 0
        active_growth.append(data)

# CL4-04: Position-indexed queries avoid repeated full-world mushroom scans.
func spatial_key(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / SPATIAL_CELL_SIZE), floori(position.z / SPATIAL_CELL_SIZE))

func spatial_insert(data: Dictionary) -> void:
    var key := spatial_key((data["node"] as Node3D).position)
    if not spatial_buckets.has(key):
        spatial_buckets[key] = []
    spatial_buckets[key].append(data)

func spatial_remove(data: Dictionary) -> void:
    var key := spatial_key((data["node"] as Node3D).position)
    if spatial_buckets.has(key):
        spatial_buckets[key].erase(data)
        if spatial_buckets[key].is_empty():
            spatial_buckets.erase(key)

func neighbors_at(position: Vector3, radius: float) -> Array[Dictionary]:
    diag_counters["neighbor_queries"] += 1
    var results: Array[Dictionary] = []
    var min_key := spatial_key(position - Vector3(radius, 0, radius))
    var max_key := spatial_key(position + Vector3(radius, 0, radius))
    var radius_squared := radius * radius
    for x in range(min_key.x, max_key.x + 1):
        for z in range(min_key.y, max_key.y + 1):
            for data in spatial_buckets.get(Vector2i(x, z), []):
                var delta: Vector3 = (data["node"] as Node3D).position - position
                if delta.length_squared() <= radius_squared:
                    results.append(data)
    return results

func crowd_count(position: Vector3, radius: float, excluded_id: int = -1) -> int:
    var count := 0
    for data in neighbors_at(position, radius):
        if int(data["item"]["id"]) != excluded_id:
            count += 1
    return count

func valid_spread_location(position: Vector3, parent: Dictionary) -> bool:
    diag_counters["spread_checks"] += 1
    if surface_at(position) not in ["dirt", "mud"]:
        return false
    var genes: Dictionary = parent["item"]["genes"]
    if crowd_count(position, MIN_MUSHROOM_DISTANCE) > 0:
        return false
    if crowd_count(position, float(genes.get("crowd_radius", CROWD_RADIUS))) >= int(genes.get("crowd_limit", DEFAULT_CROWD_LIMIT)):
        return false
    # Do not add a new mushroom that exceeds any existing neighbor's genes.
    for neighbor in neighbors_at(position, CROWD_RADIUS * 2.0):
        var other_genes: Dictionary = neighbor["item"]["genes"]
        var radius := float(other_genes.get("crowd_radius", CROWD_RADIUS))
        if (neighbor["node"] as Node3D).position.distance_to(position) <= radius:
            if crowd_count((neighbor["node"] as Node3D).position, radius, int(neighbor["item"]["id"])) >= int(other_genes.get("crowd_limit", DEFAULT_CROWD_LIMIT)):
                return false
    return true

# CL4-01/03: Compact colony placement and event-woken dormancy.
func spread_tick(parent: Dictionary) -> void:
    if bool(parent.get("spread_dormant", false)) or bool(parent.get("generated", false)):
        return
    var genes: Dictionary = parent["item"]["genes"]
    var center: Vector3 = (parent["node"] as Node3D).position
    parent["spread_searches"] = int(parent.get("spread_searches", 0)) + 1
    if crowd_count(center, float(genes.get("crowd_radius", CROWD_RADIUS)), int(parent["item"]["id"])) >= int(genes.get("crowd_limit", DEFAULT_CROWD_LIMIT)):
        parent["spread_dormant"] = true
        return
    # Most ticks do not reproduce: avoid 96 expensive placement checks
    # until this adult's reproduction interval actually elapses.
    parent["spread_ticks"] = int(parent["spread_ticks"]) + 1
    if int(parent["spread_ticks"]) < int(parent["next_spread_ticks"]):
        return
    var candidates: Array[Vector3] = []
    var offset := rng.randf_range(0.0, TAU)
    for attempt in range(SPREAD_ATTEMPTS):
        var angle := offset + TAU * float(attempt) / float(SPREAD_ATTEMPTS)
        for distance in [SPREAD_MIN_RADIUS, (SPREAD_MIN_RADIUS + SPREAD_RADIUS) * 0.5, SPREAD_RADIUS]:
            var candidate := center + Vector3(cos(angle) * float(distance), 0, sin(angle) * float(distance))
            if valid_spread_location(candidate, parent):
                candidates.append(candidate)
    if candidates.is_empty():
        parent["spread_dormant"] = true
        return
    parent["spread_ticks"] = 0
    parent["next_spread_ticks"] = rng.randi_range(SPREAD_TICKS_MIN, SPREAD_TICKS_MAX)
    spawn_mushroom(candidates[rng.randi_range(0, candidates.size() - 1)], str(parent["item"]["kind"]), genes.duplicate(true))

func wake_nearby_dormant(position: Vector3) -> void:
    # The next scheduled tick still validates adult crowding and placement.
    schedule_woken_neighbors(position)

func cell_at(position: Vector3) -> Vector2i:
    return Vector2i(roundi(position.x / TILE_SIZE), roundi(position.z / TILE_SIZE))

func surface_at(position: Vector3) -> String:
    return str(tiles.get(cell_at(position), "none"))

func first_cell(surface: String) -> Vector2i:
    for cell in tiles:
        if tiles[cell] == surface:
            return cell
    return Vector2i.ZERO

func crosshair_target(origin: Vector3, direction: Vector3, reach: float = 4.5) -> Dictionary:
    var closest := {}
    var nearest := reach
    var forward := direction.normalized()
    for data in mushrooms:
        var point: Vector3 = (data["node"] as Node3D).global_position + Vector3.UP * 0.32
        var projection := (point - origin).dot(forward)
        if projection < 0.0 or projection > reach:
            continue
        var miss := (point - (origin + forward * projection)).length()
        if miss <= 0.40 and projection < nearest:
            nearest = projection
            closest = data
    return closest

func cell_at_crosshair(origin: Vector3, direction: Vector3, reach: float = 6.0) -> Vector3:
    if direction.y >= -0.01:
        return Vector3.INF
    var distance := -origin.y / direction.y
    if distance <= 0.0 or distance > reach:
        return Vector3.INF
    return origin + direction * distance

func peek_nearest(position: Vector3, facing: Vector3, reach: float = 2.1) -> Dictionary:
    var closest := {}
    var distance := reach
    for data in mushrooms:
        var to_mushroom: Vector3 = (data["node"] as Node3D).position + Vector3.UP * 0.35 - position
        var d := to_mushroom.length()
        if facing != Vector3.ZERO and to_mushroom.normalized().dot(facing.normalized()) < 0.15:
            continue
        if d < distance:
            closest = data
            distance = d
    return {} if closest.is_empty() else closest["item"]

func remove_item(item_id: int) -> bool:
    for data in mushrooms:
        if int(data["item"]["id"]) == item_id:
            var removed_position: Vector3 = (data["node"] as Node3D).position
            spatial_remove(data)
            active_growth.erase(data)
            scheduled_ids.erase(item_id)
            diag_counters["harvested"] += 1
            mushrooms.erase(data)
            (data["node"] as Node3D).queue_free()
            wake_nearby_dormant(removed_position)
            return true
    return false

func plant(position: Vector3, item: Dictionary) -> bool:
    if str(item.get("kind", "")) not in ["copper", "iron"]:
        return false
    if surface_at(position) not in ["dirt", "mud"]:
        return false
    var ground_position := Vector3(position.x, 0.0, position.z)
    for data in mushrooms:
        if (data["node"] as Node3D).position.distance_to(ground_position) < 0.45:
            return false
    spawn_mushroom(ground_position, str(item["kind"]), planted_genes())
    return true

# WORLD-03: Replace the instanced flat tile with a tessellated, physically
# depressed top surface. Mud stamps are deeper than dirt stamps.
func footprint_depth(mud: bool) -> float:
    return 0.065 if mud else 0.025

func footprint(at: Vector3, mud: bool, facing: float) -> void:
    var cell := cell_at(at)
    if not terrain_batches.has(cell):
        return
    var batch: Dictionary = terrain_batches[cell]
    if (mud and batch["kind"] != "mud") or (not mud and batch["kind"] != "dirt"):
        return
    if not terrain_deformation.has(cell):
        terrain_deformation[cell] = {"stamps": [], "mesh": null}
        # Preserve the underlying solid tile; never erase its MultiMesh instance.
    var data: Dictionary = terrain_deformation[cell]
    var local := Vector2(at.x - cell.x * TILE_SIZE, at.z - cell.y * TILE_SIZE)
    data["stamps"].append({"point": local, "facing": facing, "depth": footprint_depth(mud)})
    if data["stamps"].size() > 12:
        data["stamps"].pop_front()
    rebuild_deformed_tile(cell)

func terrain_height(cell: Vector2i, local: Vector2) -> float:
    if not terrain_deformation.has(cell):
        return 0.0
    var depth := 0.0
    for stamp in terrain_deformation[cell]["stamps"]:
        var point: Vector2 = stamp["point"]
        var delta := (local - point).rotated(-float(stamp["facing"]))
        for side in [-0.10, 0.10]:
            var x: float = (delta.x - float(side)) / 0.13
            var y: float = delta.y / 0.23
            var distance: float = x * x + y * y
            if distance < 1.0:
                depth = maxf(depth, float(stamp["depth"]) * pow(1.0 - distance, 2.0))
    return -depth

# CL3-01: Footprints are small localized marks. Never overlay or recolor
# an entire tile; the original MultiMesh and surface material stay unchanged.
func rebuild_deformed_tile(cell: Vector2i) -> void:
    var batch: Dictionary = terrain_batches[cell]
    var data: Dictionary = terrain_deformation[cell]
    var previous: MeshInstance3D = data["mesh"]
    if is_instance_valid(previous):
        previous.queue_free()
    var mesh := ArrayMesh.new()
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var indices := PackedInt32Array()
    var color := DIRT_COLOR if batch["kind"] == "dirt" else MUD_COLOR
    var footprint_material := StandardMaterial3D.new()
    footprint_material.albedo_color = color.darkened(0.22)
    footprint_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    for stamp in data["stamps"]:
        var origin: Vector2 = stamp["point"]
        var angle: float = stamp["facing"]
        var depth: float = stamp["depth"]
        for side in [-0.10, 0.10]:
            var offset := vertices.size()
            var local_center := origin + Vector2(float(side), 0.0).rotated(angle)
            # A narrow imprint, not a full tile-sized mesh.
            vertices.append(Vector3(local_center.x, 0.012 - depth, local_center.y))
            normals.append(Vector3.UP)
            for k in range(17):
                var theta := TAU * float(k) / 16.0
                var local := local_center + Vector2(cos(theta) * 0.13, sin(theta) * 0.23).rotated(angle)
                vertices.append(Vector3(local.x, 0.012, local.y))
                normals.append(Vector3.UP)
            for k in range(16):
                indices.append_array(PackedInt32Array([offset, offset + k + 1, offset + k + 2]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_INDEX] = indices
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var instance := MeshInstance3D.new()
    instance.mesh = mesh
    instance.material_override = footprint_material
    instance.position = Vector3(cell.x * TILE_SIZE, 0.0, cell.y * TILE_SIZE)
    batch["chunk"].add_child(instance)
    data["mesh"] = instance

# CL5-01: Bounded once-per-second performance log. Clipboard export includes
# recent history and a current snapshot, with no per-mushroom log allocations.
func diagnostic_snapshot() -> String:
    var dormant := 0
    for data in mushrooms:
        if bool(data.get("spread_dormant", false)):
            dormant += 1
    return "t=%ds mushrooms=%d animating=%d dormant=%d scheduled=%d queue=%d processed=%d neighbor_queries=%d spread_checks=%d spawned=%d harvested=%d slow_frames=%d max_batch=%d peak_world_ms=%.2f" % [
        simulation_tick, mushrooms.size(), active_growth.size(), dormant,
        scheduled_ids.size(), pending_growth.size() - growth_cursor,
        int(diag_counters["processed"]), int(diag_counters["neighbor_queries"]),
        int(diag_counters["spread_checks"]), int(diag_counters["spawned"]),
        int(diag_counters["harvested"]), int(diag_counters["slow_frames"]),
        int(diag_counters["max_batch"]), diag_peak_frame_ms]

func record_diagnostics() -> void:
    diagnostics.append(diagnostic_snapshot())
    if diagnostics.size() > LOG_LIMIT:
        diagnostics.pop_front()
    for key in diag_counters:
        diag_counters[key] = 0
    diag_peak_frame_ms = 0.0

func diagnostic_text() -> String:
    var output := "MushroomGame performance diagnostics\nGodot %s | %s | %s\n" % [Engine.get_version_info().get("string", "unknown"), OS.get_name(), Time.get_datetime_string_from_system()]
    for line in diagnostics:
        output += line + "\n"
    return output + "CURRENT " + diagnostic_snapshot() + "\n"
