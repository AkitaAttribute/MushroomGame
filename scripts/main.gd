extends Node

const WorldScript = preload("res://scripts/world.gd")
const SPEED := 5.0
const JUMP := 5.2
const GRAVITY := 16.0
var world: Node3D
var player: CharacterBody3D
var visual: Node3D
var camera: Camera3D
var inventory: Array = []
var selected := 0
var inventory_open := false
var inventory_panel: PanelContainer
var hotbar: HBoxContainer
var slots: Array[Button] = []
var tooltip: Label
var status: Label
var walk_clock := 0.0
var footprint_distance := 0.0
var last_position := Vector3.ZERO
var use_animation := 0.0
var yaw := 0.0
var pitch := -0.28
var avatar: Node3D
var arm: Node3D
var updater: Node

func _ready() -> void:
    updater = preload("res://scripts/update_bridge.gd").attach(self)
    for pair in [["move_forward",KEY_W],["move_back",KEY_S],["move_left",KEY_A],["move_right",KEY_D],["jump",KEY_SPACE],["use",KEY_E],["inventory",KEY_TAB]]:
        var action := StringName(pair[0])
        InputMap.add_action(action)
        var event := InputEventKey.new()
        event.physical_keycode = pair[1]
        InputMap.action_add_event(action,event)
    for i in range(9):
        InputMap.add_action("slot_%d" % (i+1))
        var key := InputEventKey.new()
        key.physical_keycode = KEY_1+i
        InputMap.action_add_event("slot_%d" % (i+1),key)
    for i in range(45):
        inventory.append([])
    build_scene()
    build_ui()
    refresh_ui()
    if "--mushroom-smoke" in OS.get_cmdline_user_args():
        call_deferred("smoke_test")

func build_scene() -> void:
    world = WorldScript.new()
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48,25,0)
    sun.light_energy = 1.2
    add_child(sun)
    var env := WorldEnvironment.new()
    var resource := Environment.new()
    resource.background_mode = Environment.BG_COLOR
    resource.background_color = Color(0.55,0.72,0.86)
    resource.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    resource.ambient_light_color = Color(0.7,0.75,0.8)
    resource.ambient_light_energy = 0.7
    env.environment = resource
    add_child(env)
    player = CharacterBody3D.new()
    player.position = Vector3(0,1.1,0)
    add_child(player)
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.27
    capsule.height = 1.7
    collision.shape = capsule
    player.add_child(collision)
    visual = Node3D.new()
    visual.position.y = -0.85
    player.add_child(visual)
    var avatar_scene := load("res://assets/shino.glb") as PackedScene
    if avatar_scene != null:
        avatar = avatar_scene.instantiate() as Node3D
        visual.add_child(avatar)
        avatar.scale = Vector3.ONE
    else:
        avatar = Node3D.new()
        visual.add_child(avatar)
        var body := CapsuleMesh.new()
        body.radius = 0.27
        body.height = 1.3
        var mesh := MeshInstance3D.new()
        mesh.mesh = body
        avatar.add_child(mesh)
    arm = Node3D.new()
    visual.add_child(arm)
    var hand := MeshInstance3D.new()
    var hand_mesh := BoxMesh.new()
    hand_mesh.size = Vector3(0.12,0.42,0.12)
    hand.mesh = hand_mesh
    hand.position = Vector3(0.32,1.15,-0.2)
    arm.add_child(hand)
    camera = Camera3D.new()
    camera.current = true
    add_child(camera)
    last_position = player.position
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func build_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    var overlay := Control.new()
    overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(overlay)
    status = Label.new()
    status.position = Vector2(14,12)
    status.text = "WASD move | Space jump | E harvest/plant | Click consume | Tab inventory"
    overlay.add_child(status)
    tooltip = Label.new()
    tooltip.position = Vector2(14,45)
    tooltip.add_theme_color_override("font_color",Color(1,0.92,0.7))
    overlay.add_child(tooltip)
    hotbar = HBoxContainer.new()
    hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
    hotbar.position = Vector2(-315,-64)
    overlay.add_child(hotbar)
    for i in range(9):
        var button := Button.new()
        button.custom_minimum_size = Vector2(68,54)
        hotbar.add_child(button)
        slots.append(button)
        var index := i
        button.pressed.connect(func(): selected=index; refresh_ui())
    inventory_panel = PanelContainer.new()
    inventory_panel.set_anchors_preset(Control.PRESET_CENTER)
    inventory_panel.position = Vector2(-315,-195)
    overlay.add_child(inventory_panel)
    var grid := GridContainer.new()
    grid.columns = 9
    inventory_panel.add_child(grid)
    for i in range(45):
        var button := Button.new()
        button.custom_minimum_size = Vector2(68,54)
        grid.add_child(button)
        var index := i
        button.pressed.connect(func(): selected=index; refresh_ui())
        if i>=9:
            slots.append(button)
    inventory_panel.visible = false

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        yaw -= event.relative.x*0.003
        pitch = clampf(pitch-event.relative.y*0.003,-1.1,0.25)
    if event.is_action_pressed("inventory"):
        inventory_open = not inventory_open
        inventory_panel.visible = inventory_open
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if inventory_open else Input.MOUSE_MODE_CAPTURED
    if event.is_action_pressed("use") and not inventory_open:
        use_animation = 0.35
        var item: Dictionary = world.pick_nearest(player.global_position)
        if not item.is_empty():
            add_item(item)
        elif not inventory[selected].is_empty():
            var planted: Dictionary = inventory[selected][0]
            var ahead := player.global_position + Vector3(-sin(yaw),0,-cos(yaw))*1.4
            if world.plant(ahead,planted):
                inventory[selected].pop_front()
                refresh_ui()
    if event is InputEventMouseButton and event.pressed and not inventory_open:
        if event.button_index == MOUSE_BUTTON_LEFT:
            consume()
        elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
            selected = (selected+8)%9
            refresh_ui()
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            selected = (selected+1)%9
            refresh_ui()
    for i in range(9):
        if event.is_action_pressed("slot_%d" % (i+1)):
            selected=i
            refresh_ui()

func _physics_process(delta: float) -> void:
    if player == null:
        return
    var direction := Vector2.ZERO
    if not inventory_open:
        direction = Input.get_vector("move_left","move_right","move_forward","move_back")
    var desired := Basis(Vector3.UP,yaw)*Vector3(direction.x,0,direction.y)
    player.velocity.x = desired.x*SPEED
    player.velocity.z = desired.z*SPEED
    player.velocity.y -= GRAVITY*delta
    if not inventory_open and Input.is_action_just_pressed("jump") and player.is_on_floor():
        player.velocity.y = JUMP
    player.move_and_slide()
    if direction.length()>0.01:
        visual.rotation.y = lerp_angle(visual.rotation.y,atan2(-desired.x,-desired.z),minf(1,delta*12))
    walk_clock += delta*10*direction.length()
    visual.position.y = -0.85 + sin(walk_clock)*0.035*direction.length()
    use_animation = maxf(0,use_animation-delta)
    arm.rotation.x = -sin((1.0-use_animation/0.35)*PI)*0.9 if use_animation>0 else sin(walk_clock)*0.15*direction.length()
    var moved := Vector2(player.position.x-last_position.x,player.position.z-last_position.z).length()
    last_position = player.position
    if player.is_on_floor() and direction.length()>0.05:
        footprint_distance += moved
        if footprint_distance>=0.72:
            footprint_distance=0
            var surface: String = world.surface_at(player.position)
            if surface in ["dirt","mud"]:
                world.footprint(player.position,surface=="mud",visual.rotation.y)
    camera.position = player.position + Vector3(sin(yaw)*4.3,2.3+sin(pitch)*3.0,cos(yaw)*4.3)
    camera.look_at(player.position+Vector3(0,0.65,0))

func add_item(item: Dictionary) -> void:
    for index in range(45):
        if inventory[index].is_empty() or str(inventory[index][0]["kind"])==str(item["kind"]):
            inventory[index].append(item)
            refresh_ui()
            return
    status.text = "Inventory full"

func consume() -> void:
    if inventory[selected].is_empty():
        return
    var item: Dictionary = inventory[selected].pop_front()
    var genes: Dictionary = item["genes"]
    var kind: String = item["kind"]
    var chance := (1.0/20.0 if kind=="copper" else 1.0/50.0)*float(genes.get("yield_multiplier",1.0))
    if randf()<chance:
        add_item({"id":-1,"kind":kind+"_nugget","genes":{}})
        status.text = "Obtained %s nugget" % kind
    else:
        status.text = "Consumed %s mushroom (no nugget)" % kind
    refresh_ui()

func refresh_ui() -> void:
    for i in range(45):
        var label := "%d" % (i+1) if i<9 else ""
        if not inventory[i].is_empty():
            label += "\n%s x%d" % [str(inventory[i][0]["kind"]),inventory[i].size()]
        slots[i].text=label
        slots[i].modulate=Color(1,0.85,0.45) if i==selected else Color.WHITE
    tooltip.text = ""
    if not inventory[selected].is_empty():
        var item: Dictionary = inventory[selected][0]
        var genes: Dictionary = item["genes"]
        tooltip.text = "%s | Instance #%d | crowd %s within %.2fm | growth x%.2f | yield x%.2f | stage ticks %s-%s" % [str(item["kind"]),int(item["id"]),str(genes.get("crowd_limit","-")),float(genes.get("crowd_radius",0)),float(genes.get("growth_multiplier",1)),float(genes.get("yield_multiplier",1)),str(genes.get("stage_ticks_min","-")),str(genes.get("stage_ticks_max","-"))]

func smoke_test() -> void:
    assert(world.tiles.size()>100)
    var item: Dictionary = world.new_item("copper",world.random_genes())
    add_item(item)
    assert(inventory[0].size()==1)
    assert(world.plant(Vector3(0,0,0),item) == (world.surface_at(Vector3.ZERO) in ["dirt","mud"]))
    print("MUSHROOM_SMOKE_PASS")
    get_tree().quit()
