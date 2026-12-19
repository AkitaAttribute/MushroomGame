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
var tick_clock := 0.0
var next_id := 1
var terrain_root: Node3D
var fungus_root: Node3D
var surface_materials: Dictionary = {}
var grass_material: StandardMaterial3D

func _ready() -> void:
    rng.randomize()
    for kind in ["dirt", "mud", "grass"]:
        surface_materials[kind] = material(DIRT_COLOR if kind == "dirt" else (MUD_COLOR if kind == "mud" else GRASS_COLOR))
    grass_material = material(GRASS_COLOR.lightened(0.15))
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
    tick_clock += delta
    while tick_clock >= TICK_SECONDS:
        tick_clock -= TICK_SECONDS
        growth_tick()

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
            for i in range(count):
                var position := Vector3(cell.x * TILE_SIZE + rng.randf_range(-0.75, 0.75), 0.0, cell.y * TILE_SIZE + rng.randf_range(-0.75, 0.75))
                spawn_mushroom(position, mushroom_kind, random_genes(), rng.randi_range(0, STAGES - 1))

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

func spawn_mushroom(at: Vector3, kind: String, genes: Dictionary, stage: int = 0) -> Dictionary:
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
    var data := {"item": item, "node": root, "stage": clampi(stage, 0, stage_count - 1), "ticks": 0, "next_ticks": roll_stage_ticks(genes)}
    mushrooms.append(data)
    resize_mushroom(data)
    return item

func roll_stage_ticks(genes: Dictionary) -> int:
    var low := maxi(1, int(genes.get("stage_ticks_min", STAGE_TICKS_MIN)))
    var high := maxi(low, int(genes.get("stage_ticks_max", STAGE_TICKS_MAX)))
    return rng.randi_range(low, high)

func resize_mushroom(data: Dictionary) -> void:
    var genes: Dictionary = data["item"]["genes"]
    var stages := maxi(1, int(genes.get("stages", STAGES)))
    var progress := float(data["stage"]) / float(maxi(1, stages - 1))
    (data["node"] as Node3D).scale = Vector3.ONE * lerpf(0.45, 1.0, progress)

func growth_tick() -> void:
    for data in mushrooms:
        var genes: Dictionary = data["item"]["genes"]
        if int(data["stage"]) >= int(genes.get("stages", STAGES)) - 1:
            continue
        var crowd := 0
        var radius := float(genes.get("crowd_radius", CROWD_RADIUS))
        for other in mushrooms:
            if other == data:
                continue
            if (other["node"] as Node3D).position.distance_to((data["node"] as Node3D).position) <= radius:
                crowd += 1
        if crowd >= int(genes.get("crowd_limit", DEFAULT_CROWD_LIMIT)):
            continue
        data["ticks"] = int(data["ticks"]) + 1
        var multiplier := maxf(0.05, float(genes.get("growth_multiplier", 1.0)))
        if int(data["ticks"]) >= maxi(1, ceili(float(data["next_ticks"]) / multiplier)):
            data["stage"] = int(data["stage"]) + 1
            data["ticks"] = 0
            data["next_ticks"] = roll_stage_ticks(genes)
            resize_mushroom(data)

func cell_at(position: Vector3) -> Vector2i:
    return Vector2i(roundi(position.x / TILE_SIZE), roundi(position.z / TILE_SIZE))

func surface_at(position: Vector3) -> String:
    return str(tiles.get(cell_at(position), "none"))

func first_cell(surface: String) -> Vector2i:
    for cell in tiles:
        if tiles[cell] == surface:
            return cell
    return Vector2i.ZERO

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
            mushrooms.erase(data)
            (data["node"] as Node3D).queue_free()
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

func footprint(at: Vector3, mud: bool, facing: float) -> void:
    var root := Node3D.new()
    root.position = Vector3(at.x, 0.012, at.z)
    root.rotation.y = facing
    add_child(root)
    for side in [-0.10, 0.10]:
        var imprint := SphereMesh.new()
        imprint.radius = 0.12 if mud else 0.105
        imprint.height = 0.025 if mud else 0.012
        imprint.radial_segments = 7
        imprint.rings = 2
        primitive(root, imprint, MUD_COLOR.darkened(0.4) if mud else DIRT_COLOR.darkened(0.23), Vector3(side, 0, 0))
        # A raised rim around the darker mud depression communicates depth.
        if mud:
            var rim := TorusMesh.new()
            rim.inner_radius = 0.107
            rim.outer_radius = 0.125
            rim.rings = 6
            rim.ring_segments = 8
            primitive(root, rim, MUD_COLOR.lightened(0.1), Vector3(side, 0.007, 0))
    footprints.append(root)
    if footprints.size() > 240:
        footprints.pop_front().queue_free()
