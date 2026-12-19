extends Node

# Ported verbatim from StorageGame: humanoid retargeter, natural-gait solver,
# secondary collision, camera obstruction, step-up, turning and animation blend.
const WorldScript = preload("res://scripts/world.gd")
const HumanoidRetarget = preload("res://scripts/humanoid_retarget.gd")
const NaturalGait = preload("res://scripts/natural_gait.gd")
const SecondaryCollision = preload("res://scripts/secondary_collision.gd")
const CHARACTER := "res://assets/locomotion.glb"
const DIRECTIONAL_CHARACTER := "res://assets/directional_walk.glb"
const AVATAR := "res://assets/shino.glb"
const SPEED := 3.4
const JUMP := 5.2
const TRAVEL_TURN_RATE := deg_to_rad(420.0)
const TRAVEL_TURN_RESPONSE := 12.0
const CHARACTER_HEIGHT := 1.7
const PLAYER_CAPSULE_HEIGHT := 1.65
const PLAYER_CAPSULE_RADIUS := 0.27
const STEP_HEIGHT := 0.44
const STEP_PRESENTATION_RATE := 1.8
const STEP_EDGE_REACH := 0.27
const STEP_MARGIN := 0.002
const CAMERA_DISTANCE := 3.0
const CAMERA_PITCH_LIMIT := deg_to_rad(89.5)
const CAMERA_COLLISION_RADIUS := 0.16
const CAMERA_COLLISION_MARGIN := 0.035
const CAMERA_MIN_DISTANCE := 0.06
const CAMERA_RETURN_RATE := 10.0
const CAMERA_TARGET_HEIGHT := 1.1
const CAMERA_SENSITIVITY := 0.004

var world: Node3D
var player: CharacterBody3D
var visual: Node3D
var avatar_model: Node3D
var avatar_base_y := 0.0
var animator: AnimationPlayer
var retargeter: HumanoidRetarget
var avatar_ready := false
var natural_gait: NaturalGait
var secondary_collision: SecondaryCollision
var directional_animator: AnimationPlayer
var directional_rig: HumanoidRetarget
var direction_clips: Dictionary = {}
var gait_clip: StringName = &""
var gait_directional := false
var gait_blend := 1.0
var gait_from: Dictionary = {}
var walk: StringName = &""
var idle: StringName = &""
var camera: Camera3D
var camera_yaw := 0.0
var camera_pitch := 0.5
var camera_target := Vector3.ZERO
var camera_distance := CAMERA_DISTANCE
var camera_probe := SphereShape3D.new()
var visual_step_offset := 0.0
var stepped_last_frame := false
var foot_offset := 0.0
var inventory: Array = []
var selected := 0
var inventory_open := false
var inventory_panel: PanelContainer
var hotbar_buttons: Array[Button] = []
var inventory_buttons: Array[Button] = []
var held_stack: Array = []
var held_source := -1
var stats_label: Label
var status_label: Label
var inventory_hint: Label
var tick_footprint_distance := 0.0
var use_animation := 0.0
var update_node: Node
var mobile := OS.get_name() == "Android"
var paused := false
var pause_panel: PanelContainer
var copy_logs_button: Button
var crosshair: Label
var placement_marker: MeshInstance3D
var highlighted: MeshInstance3D
var highlight_material: StandardMaterial3D

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    get_tree().paused = false
    update_node = preload("res://scripts/update_bridge.gd").attach(self)
    for pair in [["move_up", KEY_W], ["move_down", KEY_S], ["move_left", KEY_A], ["move_right", KEY_D], ["jump", KEY_SPACE], ["use", KEY_E], ["inventory", KEY_TAB], ["cycle_stack", KEY_R]]:
        var action := StringName(pair[0])
        if not InputMap.has_action(action):
            InputMap.add_action(action)
        var key := InputEventKey.new()
        key.physical_keycode = pair[1]
        InputMap.action_add_event(action, key)
    for i in range(9):
        var key_name := "slot_%d" % (i + 1)
        if not InputMap.has_action(key_name):
            InputMap.add_action(key_name)
        var key := InputEventKey.new()
        key.physical_keycode = KEY_1 + i
        InputMap.action_add_event(key_name, key)
    for i in range(45):
        inventory.append([])
    inventory[0].append({"id": -1, "kind": "harvest_tool", "genes": {}})
    build_scene()
    build_ui()
    refresh_ui()
    if "--mushroom-smoke" in OS.get_cmdline_user_args():
        call_deferred("smoke_test")

func model(path: String, parent: Node3D) -> Node3D:
    var scene := load(path) as PackedScene
    if scene == null:
        push_error("Missing imported asset: " + path + ". Run python tools/fetch_assets.py first.")
        return null
    var instance := scene.instantiate() as Node3D
    parent.add_child(instance)
    return instance

func animation_in(node: Node) -> AnimationPlayer:
    if node == null:
        return null
    if node is AnimationPlayer:
        return node
    for child in node.get_children():
        var found := animation_in(child)
        if found != null:
            return found
    return null

func named_animation(ap: AnimationPlayer, needle: String) -> StringName:
    if ap == null:
        return &""
    for clip in ap.get_animation_list():
        var lower := str(clip).to_lower().get_file()
        if lower == needle or lower.begins_with(needle + "_"):
            return clip
    for clip in ap.get_animation_list():
        if str(clip).to_lower().contains(needle):
            return clip
    return &""

func model_bounds(root: Node3D) -> AABB:
    var result := AABB()
    var first := true
    for child in root.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := child as MeshInstance3D
        if str(mesh_node.name).to_lower().begins_with("wardrobe") or mesh_node.mesh == null:
            continue
        var local := root.global_transform.affine_inverse() * mesh_node.global_transform
        var bounds: AABB = local * mesh_node.get_aabb()
        result = bounds if first else result.merge(bounds)
        first = false
    return result


func build_scene() -> void:
    world = WorldScript.new()
    world.name = "MushroomWorld"
    world.process_mode = Node.PROCESS_MODE_PAUSABLE
    add_child(world)
    var env := WorldEnvironment.new()
    env.environment = Environment.new()
    env.environment.background_mode = Environment.BG_COLOR
    env.environment.background_color = Color(0.55, 0.70, 0.82)
    env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.environment.ambient_light_color = Color(0.85, 0.89, 1.0)
    env.environment.ambient_light_energy = 0.8
    world.add_child(env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-55, -35, 0)
    sun.light_energy = 1.1
    sun.shadow_enabled = true
    world.add_child(sun)
    player = CharacterBody3D.new()
    player.name = "Player"
    player.collision_mask = 3
    player.floor_snap_length = STEP_HEIGHT + 0.04
    player.floor_max_angle = deg_to_rad(50.0)
    player.floor_constant_speed = true
    player.floor_stop_on_slope = true
    player.safe_margin = STEP_MARGIN
    player.position = Vector3(0.0, 0.1, 0.0)
    world.add_child(player)
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = PLAYER_CAPSULE_RADIUS
    capsule.height = PLAYER_CAPSULE_HEIGHT
    collision.shape = capsule
    collision.position.y = PLAYER_CAPSULE_HEIGHT * 0.5
    player.add_child(collision)
    visual = Node3D.new()
    visual.name = "CharacterVisual"
    player.add_child(visual)
    var donor := model(CHARACTER, visual)
    var avatar := model(AVATAR, visual)
    if donor == null or avatar == null:
        return
    avatar_model = avatar
    avatar.rotation.y = PI
    var bounds := model_bounds(avatar)
    if bounds.size.y > 0.01:
        var factor := CHARACTER_HEIGHT / bounds.size.y
        avatar.scale = Vector3.ONE * factor
        avatar.position.y = -bounds.position.y * factor
    avatar_base_y = avatar.position.y
    retargeter = HumanoidRetarget.new()
    avatar_ready = retargeter.setup(donor, avatar, visual)
    donor.visible = not avatar_ready
    avatar.visible = avatar_ready
    if not avatar_ready:
        push_error("Avatar retarget failed; showing the original animation donor.")
    animator = animation_in(donor)
    walk = named_animation(animator, "walk_loop")
    if walk == &"":
        walk = named_animation(animator, "walk")
    idle = named_animation(animator, "idle_loop")
    if idle == &"":
        idle = named_animation(animator, "idle")
    if animator != null:
        for clip in [walk, idle]:
            if clip != &"":
                animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
        if idle != &"":
            animator.play(idle)
        animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
        animator.advance(0.0)
        if avatar_ready:
            retargeter.apply_pose()
    if avatar_ready:
        natural_gait = NaturalGait.new()
        natural_gait.setup(retargeter, player, visual, avatar_model, avatar_base_y)
        secondary_collision = SecondaryCollision.new()
        secondary_collision.setup(retargeter, visual, avatar_model)
        secondary_collision.set_outfit("original", "original")
        natural_gait.skirt_half_width = secondary_collision.skirt_half_width
        var directional_donor := model(DIRECTIONAL_CHARACTER, visual)
        if directional_donor != null:
            directional_donor.visible = false
            directional_rig = HumanoidRetarget.new()
            if directional_rig.setup(directional_donor, avatar, visual):
                directional_animator = animation_in(directional_donor)
                if directional_animator != null:
                    directional_animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
                    for suffix in ["fwd", "fwd_l", "l", "bwd_l", "bwd", "bwd_r", "r", "fwd_r"]:
                        var expected := "walk" + str(suffix).replace("_", "")
                        for clip in directional_animator.get_animation_list():
                            var key := str(clip).get_file().to_lower().replace("_", "").replace("-", "").replace(" ", "").trim_suffix("loop")
                            if key == expected:
                                direction_clips[suffix] = clip
                                directional_animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
                                break
        natural_gait.prepare_arm_clip("idle", animator, idle, retargeter, false)
        natural_gait.prepare_arm_clip("walk", animator, walk, retargeter, true)
        if direction_clips.has("bwd"):
            natural_gait.prepare_arm_clip("backward", directional_animator, direction_clips["bwd"], directional_rig, true)
        if idle != &"":
            animator.play(idle)
            animator.seek(0.0, true)
            retargeter.apply_pose()
    camera = Camera3D.new()
    camera.fov = 65
    camera.near = 0.035
    camera_probe.radius = CAMERA_COLLISION_RADIUS
    world.add_child(camera)
    camera.current = true
    camera_target = player.position + Vector3.UP * CAMERA_TARGET_HEIGHT
    update_camera(0.0)
    if not mobile and DisplayServer.get_name() != "headless":
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func build_ui() -> void:
    var layer := CanvasLayer.new()
    layer.name = "GameUI"
    add_child(layer)
    var hud := Control.new()
    hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(hud)
    status_label = Label.new()
    status_label.position = Vector2(14, 12)
    status_label.text = "WASD Move | Space Jump | E Harvest (tool) / Plant (mushroom) | Left Click Consume | Tab Inventory"
    hud.add_child(status_label)
    var stats_background := PanelContainer.new()
    stats_background.position = Vector2(14, 42)
    stats_background.custom_minimum_size = Vector2(450, 72)
    stats_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud.add_child(stats_background)
    stats_label = Label.new()
    stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    stats_background.add_child(stats_label)
    hotbar_buttons.clear()
    var hotbar := HBoxContainer.new()
    hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
    hotbar.position = Vector2(-315, -65)
    hud.add_child(hotbar)
    for i in range(9):
        var button := Button.new()
        button.custom_minimum_size = Vector2(68, 54)
        hotbar.add_child(button)
        hotbar_buttons.append(button)
        var slot_index := i
        button.pressed.connect(func(): on_slot_pressed(slot_index))
    inventory_panel = PanelContainer.new()
    inventory_panel.set_anchors_preset(Control.PRESET_CENTER)
    inventory_panel.position = Vector2(-315, -198)
    hud.add_child(inventory_panel)
    var layout := VBoxContainer.new()
    inventory_panel.add_child(layout)
    inventory_hint = Label.new()
    inventory_hint.text = "Click a stack, then an empty slot to move it; click matching stacks to merge."
    layout.add_child(inventory_hint)
    var grid := GridContainer.new()
    grid.columns = 9
    layout.add_child(grid)
    for i in range(45):
        var button := Button.new()
        button.custom_minimum_size = Vector2(68, 52)
        grid.add_child(button)
        inventory_buttons.append(button)
        var index := i
        button.pressed.connect(func(): on_slot_pressed(index))
    inventory_panel.visible = false
    crosshair = Label.new()
    crosshair.text = "+"
    crosshair.add_theme_font_size_override("font_size", 26)
    crosshair.set_anchors_preset(Control.PRESET_CENTER)
    crosshair.position = Vector2(-8, -16)
    crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud.add_child(crosshair)
    pause_panel = PanelContainer.new()
    pause_panel.set_anchors_preset(Control.PRESET_CENTER)
    pause_panel.position = Vector2(-110, -100)
    pause_panel.custom_minimum_size = Vector2(220, 200)
    hud.add_child(pause_panel)
    var menu := VBoxContainer.new()
    pause_panel.add_child(menu)
    for title in ["Resume", "Copy Logs", "Check for Updates", "Quit"]:
        var button := Button.new()
        button.text = title
        menu.add_child(button)
        if title == "Resume":
            button.pressed.connect(toggle_pause)
        elif title == "Copy Logs":
            copy_logs_button = button
            button.pressed.connect(copy_diagnostic_logs)
        elif title == "Check for Updates":
            button.pressed.connect(func(): update_node.check_now())
        else:
            button.pressed.connect(func(): get_tree().quit())
    pause_panel.visible = false
    placement_marker = MeshInstance3D.new()
    var ring := TorusMesh.new()
    ring.inner_radius = 0.22
    ring.outer_radius = 0.245
    placement_marker.mesh = ring
    var marker_material := StandardMaterial3D.new()
    marker_material.albedo_color = Color(0.9, 0.85, 0.25)
    marker_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    placement_marker.material_override = marker_material
    placement_marker.visible = false
    world.add_child(placement_marker)
    highlight_material = StandardMaterial3D.new()
    highlight_material.albedo_color = Color(1.0, 0.94, 0.30, 0.4)
    highlight_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    highlight_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

func set_simulation_paused(value: bool) -> void:
    paused = value
    pause_panel.visible = paused
    # World and its timer/animation nodes use PROCESS_MODE_PAUSABLE.
    # This menu lives on an ALWAYS-processing parent, so it remains interactive.
    get_tree().paused = paused

func copy_diagnostic_logs() -> void:
    var logs := (world as MushroomWorld).diagnostic_text()
    DisplayServer.clipboard_set(logs)
    if copy_logs_button != null:
        copy_logs_button.text = "Logs Copied"

func toggle_pause() -> void:
    set_simulation_paused(not paused)
    if copy_logs_button != null:
        copy_logs_button.text = "Copy Logs"
    if paused:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    elif not mobile and DisplayServer.get_name() != "headless":
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if inventory_open else Input.MOUSE_MODE_CAPTURED

func aim_ray() -> Dictionary:
    var center := get_viewport().get_visible_rect().size * 0.5
    return {"origin": camera.project_ray_origin(center), "direction": camera.project_ray_normal(center)}

func update_aim() -> void:
    if highlighted != null and is_instance_valid(highlighted):
        highlighted.material_overlay = null
    highlighted = null
    placement_marker.visible = false
    if paused or inventory_open:
        return
    var ray := aim_ray()
    var target: Dictionary = world.crosshair_target(ray["origin"], ray["direction"])
    if not target.is_empty():
        var root: Node3D = target["node"]
        for child in root.get_children():
            if child is MeshInstance3D:
                highlighted = child
                highlighted.material_overlay = highlight_material
                break
        return
    if inventory[selected].is_empty() or str(inventory[selected][0]["kind"]) not in ["copper", "iron"]:
        return
    var point: Vector3 = world.cell_at_crosshair(ray["origin"], ray["direction"])
    if point.is_finite() and world.surface_at(point) in ["dirt", "mud"]:
        placement_marker.position = Vector3(point.x, 0.018, point.z)
        placement_marker.visible = true

func on_slot_pressed(index: int) -> void:
    if not inventory_open:
        if index < 9:
            selected = index
        refresh_ui()
        return
    if held_stack.is_empty():
        if inventory[index].is_empty():
            if index < 9:
                selected = index
        else:
            held_stack = inventory[index]
            inventory[index] = []
            held_source = index
    else:
        if inventory[index].is_empty():
            inventory[index] = held_stack
            held_stack = []
        elif str(inventory[index][0]["kind"]) == str(held_stack[0]["kind"]) and str(held_stack[0]["kind"]) != "harvest_tool":
            inventory[index].append_array(held_stack)
            held_stack = []
        else:
            var old: Array = inventory[index]
            inventory[index] = held_stack
            held_stack = old
        if held_stack.is_empty():
            held_source = -1
    refresh_ui()

func toggle_inventory() -> void:
    if inventory_open and not held_stack.is_empty():
        if held_source >= 0 and inventory[held_source].is_empty():
            inventory[held_source] = held_stack
            held_stack = []
        else:
            status_label.text = "Place the stack in a slot before closing the inventory."
            return
    inventory_open = not inventory_open
    inventory_panel.visible = inventory_open
    if not mobile and DisplayServer.get_name() != "headless":
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if inventory_open else Input.MOUSE_MODE_CAPTURED
    refresh_ui()

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
        toggle_pause()
        get_viewport().set_input_as_handled()
        return
    if paused:
        return
    if event.is_action_pressed("inventory") and not event.is_echo():
        toggle_inventory()
        get_viewport().set_input_as_handled()
        return
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        camera_yaw = wrapf(camera_yaw - event.relative.x * CAMERA_SENSITIVITY, -PI, PI)
        camera_pitch = clampf(camera_pitch + event.relative.y * CAMERA_SENSITIVITY, -CAMERA_PITCH_LIMIT, CAMERA_PITCH_LIMIT)
    if inventory_open:
        return
    if event.is_action_pressed("use") and not event.is_echo():
        interact()
    if event.is_action_pressed("cycle_stack") and not event.is_echo():
        if inventory[selected].size() > 1:
            inventory[selected].append(inventory[selected].pop_front())
            refresh_ui()
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            consume()
        elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
            selected = (selected + 8) % 9
            refresh_ui()
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            selected = (selected + 1) % 9
            refresh_ui()
    for i in range(9):
        if event.is_action_pressed("slot_%d" % (i + 1)) and not event.is_echo():
            selected = i
            refresh_ui()

func holding_harvest_tool() -> bool:
    return not inventory[selected].is_empty() and str(inventory[selected][0]["kind"]) == "harvest_tool"

func interact() -> void:
    var ray := aim_ray()
    var target_data: Dictionary = world.crosshair_target(ray["origin"], ray["direction"])
    var target: Dictionary = {} if target_data.is_empty() else target_data["item"]
    if not target.is_empty():
        if not holding_harvest_tool():
            status_label.text = "Equip the harvest tool to collect mushrooms."
            return
        if add_item(target):
            use_animation = 0.35
            world.remove_item(int(target["id"]))
            status_label.text = "Harvested %s mushroom" % str(target["kind"])
        else:
            status_label.text = "Inventory full."
        return
    if inventory[selected].is_empty():
        return
    var item: Dictionary = inventory[selected][0]
    if str(item["kind"]) not in ["copper", "iron"]:
        return
    var spot: Vector3 = world.cell_at_crosshair(ray["origin"], ray["direction"])
    if spot.is_finite() and world.plant(spot, item):
        use_animation = 0.35
        inventory[selected].pop_front()
        status_label.text = "Planted %s mushroom with baseline genes." % str(item["kind"])
        refresh_ui()

func _physics_process(delta: float) -> void:
    if not is_instance_valid(player):
        return
    update_aim()
    if paused:
        return
    var input := Vector2.ZERO if inventory_open else Input.get_vector("move_left", "move_right", "move_up", "move_down")
    var direction := Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, camera_yaw)
    if direction.length() > 0.05:
        var target_yaw := travel_yaw(direction)
        var turn_error := absf(angle_difference(visual.rotation.y, target_yaw))
        var alignment := clampf(cos(turn_error), 0.0, 1.0)
        direction *= lerpf(0.48, 1.0, alignment)
    var grounded := player.is_on_floor() or stepped_last_frame
    var previous_position := player.position
    player.velocity.x = direction.x * SPEED
    player.velocity.z = direction.z * SPEED
    if not grounded:
        player.velocity.y -= 18.0 * delta
    else:
        player.velocity.y = -0.1
    if not inventory_open and Input.is_action_just_pressed("jump") and player.is_on_floor():
        player.velocity.y = JUMP
        grounded = false
    var stepped := grounded and try_step_up(player, direction * SPEED * delta)
    if stepped:
        player.velocity.x = 0.0
        player.velocity.z = 0.0
        player.velocity.y = -0.1
    player.move_and_slide()
    if grounded and not player.is_on_floor() and player.velocity.y <= 0.0:
        player.apply_floor_snap()
    stepped_last_frame = stepped
    var height_change := player.position.y - previous_position.y
    if grounded and absf(height_change) > 0.025:
        visual_step_offset = clampf(visual_step_offset - height_change, -0.30, 0.30)
    visual_step_offset = move_toward(visual_step_offset, 0.0, STEP_PRESENTATION_RATE * delta)
    visual.position.y = visual_step_offset
    if player.position.y < -5:
        player.position = Vector3(0, 0.1, 0)
    if direction.length() > 0.05:
        visual.rotation.y = smooth_travel_turn(visual.rotation.y, travel_yaw(direction), delta)
    if animator != null and avatar_ready:
        var displacement := player.position - previous_position
        var ground_speed := Vector2(displacement.x, displacement.z).length() / maxf(delta, 0.001)
        var moving := ground_speed > 0.08 and direction.length() > 0.05
        var animation_velocity := displacement / maxf(delta, 0.001)
        animate_directional(delta, animation_velocity, moving)
        if natural_gait != null and natural_gait.ready:
            var arm_state := "idle" if not moving else ("backward" if gait_directional else "walk")
            var arm_player := directional_animator if gait_directional else animator
            var arm_phase := 0.0
            if arm_player != null and gait_clip != &"" and arm_player.has_animation(gait_clip):
                arm_phase = arm_player.current_animation_position / maxf(arm_player.get_animation(gait_clip).length, 0.001)
            natural_gait.tick(delta, animation_velocity, player.is_on_floor() or stepped_last_frame, false, arm_state, arm_phase)
        else:
            foot_offset = lerpf(foot_offset, retargeter.foot_ground_correction(), 1.0 - exp(-delta * 24.0))
            avatar_model.position.y = avatar_base_y + foot_offset
    if use_animation > 0.0 and avatar_ready:
        var progress := 1.0 - use_animation / 0.35
        var weight := sin(progress * PI) * 0.9
        var hand_goal: Vector3 = player.global_position + (aim_ray()["direction"] as Vector3) * 1.35 + Vector3.UP * 1.15
        retargeter.apply_force_pose(hand_goal, weight, "right")
    if secondary_collision != null and natural_gait != null:
        secondary_collision.tick(delta, natural_gait, use_animation > 0.0, "right")
    use_animation = maxf(0.0, use_animation - delta)
    var moved := Vector2(player.position.x - previous_position.x, player.position.z - previous_position.z).length()
    if player.is_on_floor() and direction.length() > 0.05:
        tick_footprint_distance += moved
        if tick_footprint_distance >= 0.72:
            tick_footprint_distance = 0.0
            var surface: String = world.surface_at(player.position)
            if surface in ["dirt", "mud"]:
                world.footprint(player.position, surface == "mud", visual.rotation.y)
    update_camera(delta)

func update_camera(delta: float) -> void:
    var target := player.position + Vector3.UP * (CAMERA_TARGET_HEIGHT + visual_step_offset)
    if delta <= 0.0:
        camera_target = target
    else:
        camera_target = camera_target.lerp(target, 1.0 - exp(-delta * 14.0))
    var offset := Vector3(0.0, sin(camera_pitch), cos(camera_pitch)).rotated(Vector3.UP, camera_yaw)
    # Never interpolate through an obstruction. Contract immediately and
    # ease outward only while the entire requested path remains clear.
    var allowed := camera_clear_distance(camera_target, offset)
    if delta <= 0.0 or allowed < camera_distance:
        camera_distance = allowed
    else:
        camera_distance = minf(allowed, lerpf(camera_distance, allowed, 1.0 - exp(-delta * CAMERA_RETURN_RATE)))
    camera.position = camera_target + offset * camera_distance
    camera.look_at(camera_target)

func camera_clear_distance(origin: Vector3, direction: Vector3) -> float:
    var space := player.get_world_3d().direct_space_state
    var motion := direction.normalized() * CAMERA_DISTANCE
    # A volume sweep accounts for near-plane clearance at wall edges,
    # unlike a ray alone. Ignore the player's own capsule and prop-only
    # perimeter boundaries, but include actual household props and walls.
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = camera_probe
    query.transform = Transform3D(Basis.IDENTITY, origin)
    query.motion = motion
    query.collision_mask = 3
    query.exclude = [player.get_rid()]
    query.margin = CAMERA_COLLISION_MARGIN
    var fractions := space.cast_motion(query)
    var allowed := CAMERA_DISTANCE
    if fractions.size() >= 2:
        allowed = CAMERA_DISTANCE * fractions[0]
    # cast_motion can ignore shapes that overlap the starting sphere.
    # A center ray also prevents passing through a solid in that case.
    var ray := PhysicsRayQueryParameters3D.create(origin, origin + motion, 3, [player.get_rid()])
    ray.hit_from_inside = true
    var hit := space.intersect_ray(ray)
    if not hit.is_empty():
        var hit_distance := origin.distance_to(Vector3(hit["position"]))
        allowed = minf(allowed, hit_distance - CAMERA_COLLISION_RADIUS - CAMERA_COLLISION_MARGIN)
    return clampf(allowed, CAMERA_MIN_DISTANCE, CAMERA_DISTANCE)

# Step up only when grounded, blocked by an obstacle, and a capsule sweep
# confirms clearance upward, forward, and a walkable landing below.
# This does not disable collision or let the player pass through tall walls.

func try_step_up(body: CharacterBody3D, motion: Vector3) -> bool:
    if motion.length_squared() < 0.000001:
        return false
    var start := body.global_transform
    var obstacle := KinematicCollision3D.new()
    if not body.test_move(start, motion, obstacle, STEP_MARGIN):
        return false
    if obstacle.get_normal().dot(Vector3.UP) >= cos(body.floor_max_angle):
        return false
    var rise := Vector3.UP * STEP_HEIGHT
    if body.test_move(start, rise, null, STEP_MARGIN):
        return false
    var raised := start
    raised.origin += rise
    # Advance exactly the requested movement, never a larger probe distance.
    if body.test_move(raised, motion, null, STEP_MARGIN):
        return false
    var ahead := raised
    ahead.origin += motion
    var landing := KinematicCollision3D.new()
    var down := -Vector3.UP * (STEP_HEIGHT + 0.08)
    var collided := body.test_move(ahead, down, landing, STEP_MARGIN)
    if not collided:
        return false
    var destination := ahead.origin + landing.get_travel()
    # A capsule meeting the edge of a tread may report an angled contact
    # instead of the actual horizontal landing. Probe the leading edge,
    # but do not move the body horizontally to that probe position.
    if landing.get_normal().dot(Vector3.UP) < cos(body.floor_max_angle):
        var edge := ahead.origin + motion.normalized() * STEP_EDGE_REACH
        var query := PhysicsRayQueryParameters3D.create(edge + Vector3.UP * 0.02, edge + down, body.collision_mask, [body.get_rid()])
        var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
        if hit.is_empty() or Vector3(hit["normal"]).dot(Vector3.UP) < cos(body.floor_max_angle):
            return false
        var surface: Vector3 = hit["position"]
        var target_y := surface.y + STEP_MARGIN
        var edge_descent := Vector3.UP * (target_y - ahead.origin.y)
        if edge_descent.y > 0.0:
            return false
        var clearance := KinematicCollision3D.new()
        if body.test_move(ahead, edge_descent, clearance, STEP_MARGIN):
            if clearance.get_travel().distance_to(edge_descent) > 0.012:
                return false
        destination = Vector3(ahead.origin.x, target_y, ahead.origin.z)
    var height := destination.y - start.origin.y
    if height <= 0.005 or height > STEP_HEIGHT + STEP_MARGIN:
        return false
    destination.x = ahead.origin.x
    destination.z = ahead.origin.z
    body.global_position = destination
    return true

func gait_suffix(local_velocity: Vector3) -> String:
    var left_sign := 1.0
    if avatar_ready:
        var left_bone: int = retargeter.target_keys["leftUpperLeg"]
        var right_bone: int = retargeter.target_keys["rightUpperLeg"]
        var left_axis: Vector3 = retargeter.target_basis * (retargeter.target.get_bone_global_rest(left_bone).origin - retargeter.target.get_bone_global_rest(right_bone).origin)
        left_sign = signf(left_axis.x)
    var heading := atan2(local_velocity.x * left_sign, local_velocity.z)
    var sector := posmod(roundi(heading / (PI / 4.0)), 8)
    return ["fwd", "fwd_l", "l", "bwd_l", "bwd", "bwd_r", "r", "fwd_r"][sector]

# Hysteresis prevents diagonal or jittering input from repeatedly
# switching the carry cycle. Rearward entry and exit have different limits.

func travel_yaw(direction: Vector3) -> float:
    return atan2(direction.x, direction.z)

func smooth_travel_turn(current: float, target: float, delta: float) -> float:
    var error := angle_difference(current, target)
    var step := clampf(error * (1.0 - exp(-delta * TRAVEL_TURN_RESPONSE)), -TRAVEL_TURN_RATE * delta, TRAVEL_TURN_RATE * delta)
    return wrapf(current + step, -PI, PI)

func animate_directional(delta: float, velocity: Vector3, moving: bool, requested_suffix: String = "") -> void:
    var suffix := gait_suffix(visual.global_transform.basis.inverse() * velocity) if moving else ""
    if moving and not requested_suffix.is_empty():
        suffix = requested_suffix
    var use_directional := moving and suffix == "bwd" and direction_clips.has("bwd")
    var ap := directional_animator if use_directional else animator
    var active_rig := directional_rig if use_directional else retargeter
    var clip: StringName = direction_clips[suffix] if use_directional else (walk if moving else idle)
    if clip == &"" or ap == null:
        return
    if clip != gait_clip or use_directional != gait_directional:
        var old_ap := directional_animator if gait_directional else animator
        var phase := 0.0
        if old_ap != null and gait_clip != &"" and old_ap.has_animation(gait_clip) and moving and gait_clip != idle:
            phase = fposmod(old_ap.current_animation_position / maxf(old_ap.get_animation(gait_clip).length, 0.001), 1.0)
        gait_from.clear()
        for bone in retargeter.target_keys.values():
            gait_from[bone] = retargeter.target.get_bone_pose_rotation(bone)
        gait_blend = 0.0
        gait_clip = clip
        gait_directional = use_directional
        ap.play(clip)
        ap.advance(0.0)
        if moving:
            ap.seek(phase * ap.get_animation(clip).length, true)
    var speed := Vector2(velocity.x, velocity.z).length()
    var playback := 1.0
    if moving:
        var cycle := lerpf(1.35, 1.02, clampf(speed / SPEED, 0.0, 1.0))
        if use_directional:
            cycle = lerpf(1.30, 1.05, clampf(speed / (SPEED * 0.68), 0.0, 1.0))
        playback = clampf(ap.get_animation(clip).length / cycle, 0.25, 1.15)
    ap.advance(delta * playback)
    active_rig.apply_pose()
    gait_blend = minf(1.0, gait_blend + delta / 0.12)
    if gait_blend < 1.0:
        var weight := smoothstep(0.0, 1.0, gait_blend)
        for bone in gait_from:
            var from_pose: Quaternion = gait_from[bone]
            retargeter.target.set_bone_pose_rotation(bone, from_pose.slerp(retargeter.target.get_bone_pose_rotation(bone), weight))
        retargeter.target.force_update_all_bone_transforms()


func add_item(item: Dictionary) -> bool:
    for index in range(45):
        if not inventory[index].is_empty() and str(inventory[index][0]["kind"]) == str(item["kind"]) and str(item["kind"]) != "harvest_tool":
            inventory[index].append(item)
            refresh_ui()
            return true
    for index in range(45):
        if inventory[index].is_empty():
            inventory[index].append(item)
            refresh_ui()
            return true
    return false

func nugget_chance(kind: String, genes: Dictionary) -> float:
    var base := 1.0 / 20.0 if kind == "copper" else 1.0 / 50.0 if kind == "iron" else 0.0
    return clampf(base * float(genes.get("yield_multiplier", 1.0)), 0.0, 1.0)

func consume() -> void:
    if inventory[selected].is_empty():
        return
    var item: Dictionary = inventory[selected][0]
    var kind: String = item["kind"]
    if kind not in ["copper", "iron"]:
        return
    inventory[selected].pop_front()
    var genes: Dictionary = item["genes"]
    var chance := nugget_chance(kind, genes)
    if randf() < chance:
        if add_item(world.new_item(kind + "_nugget", {})):
            status_label.text = "Obtained %s nugget!" % kind
        else:
            status_label.text = "Inventory full; nugget not collected."
    else:
        status_label.text = "Consumed %s mushroom; no nugget." % kind
    refresh_ui()

func refresh_ui() -> void:
    if stats_label == null:
        return
    for i in range(45):
        var caption := str(i + 1) if i < 9 else ""
        if not inventory[i].is_empty():
            var stack: Array = inventory[i]
            caption += "\n%s x%d" % [str(stack[0]["kind"]), stack.size()]
        if i < 9:
            hotbar_buttons[i].text = caption
            hotbar_buttons[i].modulate = Color(1.0, 0.84, 0.46) if i == selected else Color.WHITE
        inventory_buttons[i].text = caption
        inventory_buttons[i].modulate = Color(1.0, 0.84, 0.46) if i == selected else Color.WHITE
    stats_label.text = "Empty hand"
    if not inventory[selected].is_empty():
        var item: Dictionary = inventory[selected][0]
        var genes: Dictionary = item["genes"]
        var kind: String = item["kind"]
        var chance := nugget_chance(kind, genes)
        stats_label.text = "%s x%d | Instance #%d | Nugget chance %.1f%%\nCrowding: fewer than %d within %.2fm | Growth x%.2f | Stages %d | Stage ticks %d-%d" % [
            kind, inventory[selected].size(), int(item["id"]), chance * 100.0,
            int(genes.get("crowd_limit", 0)), float(genes.get("crowd_radius", 0.0)),
            float(genes.get("growth_multiplier", 1.0)), int(genes.get("stages", 3)),
            int(genes.get("stage_ticks_min", 1)), int(genes.get("stage_ticks_max", 5))]
    if inventory_hint != null:
        inventory_hint.text = "Moving: %s x%d" % [str(held_stack[0]["kind"]), held_stack.size()] if not held_stack.is_empty() else "Click one stack, then another slot to move, merge or swap."

func smoke_test() -> void:
    assert(world.generated_chunks.size() == 25, "Expected 25 initial chunks")
    assert(world.tiles.size() == 3600, "Expected 3600 terrain tiles")
    var terrain_counts := {"dirt": 0, "mud": 0, "grass": 0}
    for kind in world.tiles.values():
        terrain_counts[kind] += 1
    assert(absf(float(terrain_counts["dirt"]) / 3600.0 - 0.60) < 0.05)
    assert(absf(float(terrain_counts["mud"]) / 3600.0 - 0.20) < 0.05)
    assert(absf(float(terrain_counts["grass"]) / 3600.0 - 0.20) < 0.05)
    assert(avatar_ready and animator != null and natural_gait != null and natural_gait.ready)
    assert(directional_animator != null and direction_clips.has("bwd"))
    var a: Dictionary = world.new_item("copper", world.random_genes())
    var b: Dictionary = world.new_item("copper", world.random_genes())
    assert(add_item(a) and add_item(b))
    assert(holding_harvest_tool())
    assert(inventory[1].size() == 2 and int(inventory[1][0]["id"]) != int(inventory[1][1]["id"]))
    on_slot_pressed(1)
    inventory_open = true
    on_slot_pressed(1)
    on_slot_pressed(9)
    assert(inventory[1].is_empty() and inventory[9].size() == 2)
    on_slot_pressed(9)
    on_slot_pressed(1)
    assert(inventory[1].size() == 2 and inventory[9].is_empty())
    inventory_open = false
    var grass_cell: Vector2i = world.first_cell("grass")
    var grass_position := Vector3(grass_cell.x * world.TILE_SIZE, 0.0, grass_cell.y * world.TILE_SIZE)
    assert(not world.plant(grass_position, a))
    assert(not world.plant(Vector3.ZERO, {"kind": "copper_nugget"}))
    var dirt_cell: Vector2i = world.first_cell("dirt")
    var dirt_position := Vector3(dirt_cell.x * world.TILE_SIZE, 0.0, dirt_cell.y * world.TILE_SIZE)
    assert(world.plant(dirt_position, a))
    var found := false
    for m in world.mushrooms:
        if (m["node"] as Node3D).position.distance_to(dirt_position) < 0.1:
            found = true
            assert(int(m["item"]["genes"]["crowd_limit"]) == 4)
            assert(float(m["item"]["genes"]["growth_multiplier"]) == 1.0)
    assert(found)
    assert(copy_logs_button != null and copy_logs_button.text == "Copy Logs")
    assert((world as MushroomWorld).diagnostic_text().contains("MushroomGame performance diagnostics"))
    set_simulation_paused(true)
    assert(paused and get_tree().paused and pause_panel.visible)
    assert(world.process_mode == Node.PROCESS_MODE_PAUSABLE)
    set_simulation_paused(false)
    assert(not paused and not get_tree().paused and not pause_panel.visible)
    print("MUSHROOM_SMOKE_PASS")
    get_tree().quit(0)
