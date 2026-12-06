class_name PlayerCamera
extends Node3D
## Single-camera smooth FPS/TPS rig with collision-safe third-person boom.

signal camera_mode_changed(first_person: bool)

var camera: Camera3D
var first_person := true
var aiming := false
var sensitivity := 1.0
var _target_position := Vector3.ZERO

func _ready() -> void:
	first_person = int(SaveManager.get_setting("preferred_camera", 0)) == 0
	sensitivity = float(SaveManager.get_setting("camera_sensitivity", 1.0))
	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.near = 0.045
	camera.far = 190.0
	camera.fov = 72.0
	camera.current = false
	add_child(camera)
	_target_position = Vector3.ZERO if first_person else Vector3(0.55, 0.4, 3.1)
	camera.position = _target_position

func _process(delta: float) -> void:
	var local_target := Vector3.ZERO
	if not first_person:
		local_target = Vector3(0.48, 0.3, 2.25 if aiming else 3.2)
		local_target = _collision_safe_position(local_target)
	_target_position = _target_position.lerp(local_target, 1.0 - exp(-delta * 10.0))
	camera.position = camera.position.lerp(_target_position, 1.0 - exp(-delta * 13.0))
	var wanted_fov := 48.0 if aiming else (70.0 if first_person else 66.0)
	camera.fov = lerpf(camera.fov, wanted_fov, 1.0 - exp(-delta * 9.0))

func set_local_active(active: bool) -> void:
	if is_instance_valid(camera):
		camera.current = active

func toggle_mode() -> void:
	first_person = not first_person
	SaveManager.set_setting("preferred_camera", 0 if first_person else 1)
	camera_mode_changed.emit(first_person)

func set_aiming(value: bool) -> void:
	aiming = value

func apply_look(relative_pixels: Vector2, mobile: bool = false) -> void:
	sensitivity = float(SaveManager.get_setting("camera_sensitivity", 1.0))
	control_sensitivity_multiplier(mobile)
	var scale := 0.0021 * sensitivity * (1.0 if not mobile else control_sensitivity_multiplier(mobile))
	var yaw_delta := -relative_pixels.x * scale
	var pitch_delta := -relative_pixels.y * scale
	(get_parent() as Node3D).rotate_y(yaw_delta)
	rotation.x = clampf(rotation.x + pitch_delta, deg_to_rad(-72.0), deg_to_rad(76.0))

func control_sensitivity_multiplier(mobile: bool) -> float:
	if not mobile:
		return 1.0
	return float(SaveManager.get_setting("control_sensitivity", 1.0))

func add_recoil(pitch_degrees: float, yaw_degrees: float) -> void:
	rotation.x = clampf(rotation.x + deg_to_rad(pitch_degrees), deg_to_rad(-72.0), deg_to_rad(76.0))
	(get_parent() as Node3D).rotate_y(deg_to_rad(randf_range(-yaw_degrees, yaw_degrees)))

func get_aim_origin() -> Vector3:
	return camera.global_position

func get_aim_direction() -> Vector3:
	return (-camera.global_transform.basis.z).normalized()

func get_network_pitch() -> float:
	return rotation.x

func apply_remote_pitch(value: float) -> void:
	rotation.x = lerp_angle(rotation.x, value, 0.35)

func _collision_safe_position(local_target: Vector3) -> Vector3:
	var parent_body := get_parent() as PhysicsBody3D
	if parent_body == null:
		return local_target
	var desired_global := to_global(local_target)
	var query := PhysicsRayQueryParameters3D.create(global_position, desired_global, 1)
	query.exclude = [parent_body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return local_target
	var hit_position: Vector3 = hit["position"]
	var safe_global := global_position.lerp(hit_position, 0.88)
	return to_local(safe_global)

func is_first_person() -> bool:
	return first_person