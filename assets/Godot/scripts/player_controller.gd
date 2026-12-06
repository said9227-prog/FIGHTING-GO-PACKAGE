class_name PlayerController
extends CharacterBody3D
## CharacterBody3D soldier with client prediction and host-validated combat.

signal health_changed(peer_id: int, health: float, downed: bool)
signal stance_changed(stance: int)

enum Stance { STANDING, CROUCHED, PRONE }

const SOLDIER_SCENE := preload("res://assets/models/characters/soldier.glb")
const STAND_HEIGHT := 1.78
const CROUCH_HEIGHT := 1.2
const PRONE_HEIGHT := 0.78

@export var display_name := "Soldier"
@export var max_health := 100.0

var peer_id := 1
var health := 100.0
var is_downed := false
var is_dead := false
var is_aiming := false
var stance: int = Stance.STANDING
var local_control := false
var camera_rig: PlayerCamera
var weapon_controller: WeaponController
var animation_player: AnimationPlayer
var visual_root: Node3D
var collision_shape: CollisionShape3D
var name_label: Label3D
var mobile_controls: Node
var animation_state: StringName = &"idle"
var remote_position := Vector3.ZERO
var remote_yaw := 0.0
var remote_pitch := 0.0
var remote_initialized := false
var _network_elapsed := 0.0
var _fire_was_held := false
var _shoot_animation_until := 0
var _step_was_down := false

func _ready() -> void:
	var node_name := str(name)
	peer_id = node_name.to_int() if node_name.is_valid_int() else get_multiplayer_authority()
	if peer_id <= 0:
		peer_id = get_multiplayer_authority()
	add_to_group("players")
	collision_layer = 2
	collision_mask = 1 | 2
	local_control = is_multiplayer_authority()
	collision_shape = $CollisionShape3D
	visual_root = $VisualRoot
	camera_rig = $CameraRig as PlayerCamera
	_build_visual_soldier()
	_build_name_label()
	weapon_controller = WeaponController.new()
	weapon_controller.name = "WeaponController"
	add_child(weapon_controller)
	weapon_controller.setup(self, $CameraRig/WeaponAnchor, $VisualRoot/WeaponAnchor)
	camera_rig.set_local_active(local_control)
	if NetworkManager.profiles.has(peer_id):
		display_name = str(NetworkManager.profiles[peer_id].get("name", display_name))
	name_label.text = display_name
	if local_control:
		mobile_controls = get_tree().get_first_node_in_group("mobile_controls")
		if mobile_controls:
			mobile_controls.action_requested.connect(_on_mobile_action)
		remote_position = global_position
		remote_yaw = rotation.y
		health_changed.emit(peer_id, health, is_downed)

func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		weapon_controller.server_physics_update()
	if not local_control:
		_update_remote_replica(delta)
		return
	_update_stance_from_desktop()
	if mobile_controls and mobile_controls.has_method("consume_look"):
		camera_rig.apply_look(mobile_controls.consume_look(), true)
	var move_input := _read_move_input()
	var wants_run := _read_run_input()
	var wants_aim := _read_aim_input()
	var fire_held := _read_fire_input()
	var fire_just := fire_held and not _fire_was_held
	_fire_was_held = fire_held
	is_aiming = wants_aim and not is_downed and not is_dead
	camera_rig.set_aiming(is_aiming)
	weapon_controller.update_weapon(delta)
	weapon_controller.trigger(fire_held and not is_downed and not is_dead, fire_just)
	if is_downed or is_dead:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
	else:
		_process_movement(delta, move_input, wants_run)
		_process_interactions(delta)
	_update_animation_state()
	_publish_network_state(delta)

func _unhandled_input(event: InputEvent) -> void:
	if not local_control:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_rig.apply_look((event as InputEventMouseMotion).relative, false)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("pause"):
		var hud := get_tree().current_scene.get_node_or_null("HUD")
		if hud:
			hud.toggle_pause()

func apply_remote_state(world_position: Vector3, yaw: float, pitch: float, new_stance: int, animation: StringName) -> void:
	remote_position = world_position
	remote_yaw = yaw
	remote_pitch = pitch
	stance = clampi(new_stance, 0, 2)
	animation_state = animation
	remote_initialized = true

func apply_health_state(value: float, downed: bool) -> void:
	var was_downed := is_downed
	health = value
	is_downed = downed
	if downed:
		set_stance(Stance.PRONE)
	elif was_downed and health > 0.0:
		is_dead = false
		set_stance(Stance.STANDING)
		_set_animation(&"idle")
	health_changed.emit(peer_id, health, is_downed)

func apply_death_state() -> void:
	is_dead = true
	is_downed = false
	health = 0.0
	_set_animation(&"die")
	health_changed.emit(peer_id, 0.0, true)

func server_receive_fire(slot: int, origin: Vector3, direction: Vector3) -> void:
	if multiplayer.is_server():
		weapon_controller.server_try_fire(peer_id, slot, origin, direction)

func server_set_weapon(slot: int) -> void:
	if not multiplayer.is_server():
		return
	weapon_controller.server_set_slot(slot)
	NetworkManager.broadcast_weapon_switch(peer_id, slot)

func receive_replicated_fire(shooter_peer: int, slot: int, origin: Vector3, direction: Vector3) -> void:
	weapon_controller.receive_replicated_fire(shooter_peer, slot, origin, direction)
	notify_shot_animation()

func receive_server_ammo(slot: int, magazine_count: int, reserve_count: int) -> void:
	weapon_controller.apply_server_ammo(slot, magazine_count, reserve_count)

func notify_shot_animation() -> void:
	_shoot_animation_until = Time.get_ticks_msec() + 240

func set_stance(new_stance: int) -> void:
	new_stance = clampi(new_stance, 0, 2)
	if stance == new_stance:
		return
	stance = new_stance
	var target_height := STAND_HEIGHT
	if stance == Stance.CROUCHED:
		target_height = CROUCH_HEIGHT
	elif stance == Stance.PRONE:
		target_height = PRONE_HEIGHT
	var capsule := collision_shape.shape as CapsuleShape3D
	if capsule:
		capsule.height = target_height
	collision_shape.position.y = target_height * 0.5
	stance_changed.emit(stance)

func server_hitscan(weapon: WeaponData, origin: Vector3, direction: Vector3) -> bool:
	if not multiplayer.is_server():
		return false
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * weapon.range_meters, 1 | 4)
	query.exclude = [get_rid()]
	query.hit_from_inside = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var hit_position: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	var collider: Object = hit["collider"]
	NetworkManager.broadcast_impact(hit_position, normal)
	if collider and collider.is_in_group("enemies") and collider.has_method("take_damage"):
		var headshot := hit_position.y - (collider as Node3D).global_position.y > 1.35
		collider.take_damage(weapon.damage, hit_position, peer_id, headshot)
		return true
	return false

func get_camera_mode_text() -> String:
	return "FPS" if camera_rig.is_first_person() else "TPS"

func _process_movement(delta: float, move_input: Vector2, wants_run: bool) -> void:
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		if velocity.y < 0.0:
			velocity.y = -0.5
		if Input.is_action_just_pressed("jump") and stance == Stance.STANDING:
			velocity.y = 7.0
			EffectsManager.play_3d("res://assets/audio/jump.wav", global_position, -9.0)
	var local_direction := Vector3(move_input.x, 0.0, move_input.y)
	var direction := (global_transform.basis * local_direction).normalized()
	var speed := 3.15
	match stance:
		Stance.CROUCHED:
			speed = 1.55
		Stance.PRONE:
			speed = 0.72
		_:
			if is_aiming:
				speed = 1.65
			elif wants_run and move_input.y < -0.2:
				speed = 5.45
			elif wants_run and move_input.length() > 0.2:
				speed = 4.65
	var target_velocity := direction * speed
	var acceleration := 13.0 if is_on_floor() else 3.0
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)
	move_and_slide()
	# Horizontal camera smoothing for low ceilings and stance changes.
	var camera_height := 1.57
	if stance == Stance.CROUCHED:
		camera_height = 1.08
	elif stance == Stance.PRONE:
		camera_height = 0.5
	camera_rig.position.y = lerpf(camera_rig.position.y, camera_height, 1.0 - exp(-delta * 10.0))

func _process_interactions(delta: float) -> void:
	var wants_interact := Input.is_action_pressed("interact")
	if mobile_controls and bool(mobile_controls.interact_held):
		wants_interact = true
	if not wants_interact:
		return
	var nearest_peer := -1
	var nearest_distance := 2.4
	for node: Node in get_tree().get_nodes_in_group("players"):
		var teammate := node as PlayerController
		if teammate == null or teammate == self or not teammate.is_downed or teammate.is_dead:
			continue
		var distance := global_position.distance_to(teammate.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_peer = teammate.peer_id
	if nearest_peer > 0:
		NetworkManager.request_revive(nearest_peer, delta)

func _update_remote_replica(delta: float) -> void:
	if not remote_initialized:
		return
	global_position = global_position.lerp(remote_position, 1.0 - exp(-delta * 14.0))
	rotation.y = lerp_angle(rotation.y, remote_yaw, 1.0 - exp(-delta * 14.0))
	camera_rig.apply_remote_pitch(remote_pitch)
	if stance == Stance.CROUCHED:
		camera_rig.position.y = 1.08
	elif stance == Stance.PRONE:
		camera_rig.position.y = 0.5
	else:
		camera_rig.position.y = 1.57
	_set_animation(animation_state)

func _publish_network_state(delta: float) -> void:
	_network_elapsed += delta
	if _network_elapsed < 0.05:
		return
	_network_elapsed = 0.0
	NetworkManager.publish_player_transform(peer_id, global_position, rotation.y, camera_rig.get_network_pitch(), stance, animation_state)

func _read_move_input() -> Vector2:
	var keyboard := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if mobile_controls:
		var touch: Vector2 = mobile_controls.move_vector
		if touch.length() > keyboard.length():
			return touch.limit_length(1.0)
	return keyboard

func _read_run_input() -> bool:
	var value := Input.is_action_pressed("sprint")
	if mobile_controls and bool(mobile_controls.run_enabled):
		value = true
	return value

func _read_aim_input() -> bool:
	var value := Input.is_action_pressed("aim")
	if mobile_controls and bool(mobile_controls.aim_held):
		value = true
	return value

func _read_fire_input() -> bool:
	var value := Input.is_action_pressed("fire")
	if mobile_controls and bool(mobile_controls.fire_held):
		value = true
	return value

func _update_stance_from_desktop() -> void:
	if Input.is_action_just_pressed("crouch"):
		set_stance(Stance.STANDING if stance == Stance.CROUCHED else Stance.CROUCHED)
	if Input.is_action_just_pressed("prone"):
		set_stance(Stance.STANDING if stance == Stance.PRONE else Stance.PRONE)
	if Input.is_action_just_pressed("switch_camera"):
		camera_rig.toggle_mode()
	if Input.is_action_just_pressed("reload"):
		weapon_controller.start_reload()
	if Input.is_action_just_pressed("weapon_1"):
		weapon_controller.switch_slot(0)
	if Input.is_action_just_pressed("weapon_2"):
		weapon_controller.switch_slot(1)
	if Input.is_action_just_pressed("weapon_3"):
		weapon_controller.switch_slot(2)
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look.length_squared() > 0.01:
		camera_rig.apply_look(look * 145.0 * get_physics_process_delta_time(), false)

func _update_animation_state() -> void:
	if is_dead or is_downed:
		animation_state = &"die"
	elif not is_on_floor():
		animation_state = &"jump" if velocity.y > 0.0 else &"fall"
	elif stance == Stance.CROUCHED or stance == Stance.PRONE:
		animation_state = &"crouch"
	elif Time.get_ticks_msec() < _shoot_animation_until:
		animation_state = &"holding-both-shoot"
	else:
		var horizontal_speed := Vector2(velocity.x, velocity.z).length()
		if horizontal_speed > 4.4:
			animation_state = &"sprint"
		elif horizontal_speed > 0.25:
			animation_state = &"walk"
		else:
			animation_state = &"idle"
	_set_animation(animation_state)

func _set_animation(animation_name: StringName) -> void:
	if animation_player == null:
		return
	if not animation_player.has_animation(animation_name):
		if animation_player.has_animation(&"idle"):
			animation_name = &"idle"
		else:
			return
	if animation_player.current_animation != animation_name:
		animation_player.play(animation_name, 0.18)

func _build_visual_soldier() -> void:
	var soldier := SOLDIER_SCENE.instantiate() as Node3D
	soldier.name = "SoldierModel"
	soldier.scale = Vector3.ONE * 2.55
	# The source GLB faces +Z; gameplay/camera forward is Godot -Z.
	soldier.rotation.y = PI
	visual_root.add_child(soldier)
	var animations := soldier.find_children("*", "AnimationPlayer", true, false)
	if not animations.is_empty():
		animation_player = animations[0] as AnimationPlayer

func _build_name_label() -> void:
	name_label = Label3D.new()
	name_label.text = display_name
	name_label.position = Vector3(0, 2.05, 0)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = false
	name_label.font_size = 28
	name_label.pixel_size = 0.004
	name_label.outline_size = 6
	name_label.modulate = Color(0.82, 0.92, 0.68)
	add_child(name_label)

func _on_mobile_action(action: StringName, value: Variant) -> void:
	match action:
		&"jump":
			if is_on_floor() and stance == Stance.STANDING and not is_downed:
				velocity.y = 7.0
				EffectsManager.play_3d("res://assets/audio/jump.wav", global_position, -9.0)
		&"crouch":
			set_stance(Stance.STANDING if stance == Stance.CROUCHED else Stance.CROUCHED)
		&"prone":
			set_stance(Stance.STANDING if stance == Stance.PRONE else Stance.PRONE)
		&"reload":
			weapon_controller.start_reload()
		&"camera":
			camera_rig.toggle_mode()
		&"weapon":
			weapon_controller.switch_slot(int(value))

@rpc("any_peer", "call_remote", "unreliable_ordered")
func request_fire(slot: int, origin: Vector3, direction: Vector3) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	server_receive_fire(slot, origin, direction)

@rpc("any_peer", "call_remote", "reliable")
func request_weapon_switch(slot: int) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == peer_id:
		server_set_weapon(slot)

@rpc("any_peer", "call_remote", "reliable")
func request_reload_weapon(slot: int) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == peer_id:
		weapon_controller.server_request_reload(peer_id, slot)