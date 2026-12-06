class_name WeaponController
extends Node
## Configurable weapon inventory, local prediction and host-side validation.

signal ammo_changed(slot: int, magazine: int, reserve: int, reloading: bool)
signal weapon_changed(slot: int, weapon_name: String)

const WEAPON_RESOURCE_PATHS: PackedStringArray = [
	"res://resources/weapons/assault_rifle.tres",
	"res://resources/weapons/pistol.tres",
	"res://resources/weapons/sniper_rifle.tres",
]

var player
var weapons: Array[WeaponData] = []
var magazine: Array[int] = []
var reserve: Array[int] = []
var current_slot := 0
var local_reloading := false
var local_reload_end_ms := 0
var local_next_shot_ms := 0
var visual_kick := 0.0
var visual_reload := 0.0
var fps_anchor: Node3D
var tps_anchor: Node3D
var fps_model: Node3D
var tps_model: Node3D
var muzzle_light: OmniLight3D
var muzzle_particles: GPUParticles3D

# Authoritative copies exist on the host for every player, including the host.
var server_magazine: Dictionary = {}
var server_reserve: Dictionary = {}
var server_next_shot_ms: Dictionary = {}
var server_reload_end_ms: Dictionary = {}

func _ready() -> void:
	for resource_path: String in WEAPON_RESOURCE_PATHS:
		var resource: Resource = ResourceLoader.load(resource_path)
		if resource is WeaponData:
			var weapon := resource as WeaponData
			weapons.append(weapon)
			magazine.append(weapon.magazine_size)
			reserve.append(weapon.starting_reserve)
			server_magazine[weapon.slot] = weapon.magazine_size
			server_reserve[weapon.slot] = weapon.starting_reserve
			server_next_shot_ms[weapon.slot] = 0
			server_reload_end_ms[weapon.slot] = 0

func setup(owner_player: CharacterBody3D, first_person_anchor: Node3D, third_person_anchor: Node3D) -> void:
	player = owner_player
	fps_anchor = first_person_anchor
	tps_anchor = third_person_anchor
	_build_weapon_visuals()
	_emit_ammo()

func update_weapon(delta: float) -> void:
	visual_kick = maxf(0.0, visual_kick - delta * 7.5)
	visual_reload = maxf(0.0, visual_reload - delta * 1.8)
	if local_reloading and Time.get_ticks_msec() >= local_reload_end_ms:
		_complete_local_reload()
	var kick_transform := Transform3D.IDENTITY
	kick_transform.origin = Vector3(0.22, -0.2, -0.48 - visual_kick * 0.09)
	kick_transform.basis = Basis.from_euler(Vector3(deg_to_rad(-4.0 - visual_kick * 8.0), deg_to_rad(182.0), deg_to_rad(-visual_reload * 48.0))).scaled(Vector3.ONE * 0.85)
	if is_instance_valid(fps_model):
		fps_model.transform = kick_transform
		fps_model.visible = player.is_multiplayer_authority() if player else true
	if is_instance_valid(tps_model):
		tps_model.position = Vector3(0.12, 1.12, -0.30)
		tps_model.rotation_degrees = Vector3(-5.0, 180.0, -4.0 - visual_reload * 28.0)
		tps_model.visible = not (player.camera_rig.is_first_person() if player and player.camera_rig else true)
	if muzzle_light:
		muzzle_light.light_energy = maxf(0.0, muzzle_light.light_energy - delta * 35.0)

func server_physics_update() -> void:
	if not multiplayer.is_server() or player == null:
		return
	for slot: int in server_reload_end_ms.keys():
		if int(server_reload_end_ms[slot]) > 0 and Time.get_ticks_msec() >= int(server_reload_end_ms[slot]):
			_complete_server_reload(slot)

func trigger(held: bool, just_pressed: bool) -> void:
	if weapons.is_empty() or current_slot >= weapons.size():
		return
	var weapon := weapons[current_slot]
	var should_fire := held if weapon.automatic else just_pressed
	if should_fire:
		_try_local_fire()

func switch_slot(slot: int) -> void:
	if slot < 0 or slot >= weapons.size() or slot == current_slot:
		return
	current_slot = slot
	local_reloading = false
	visual_reload = 0.0
	_build_weapon_visuals()
	weapon_changed.emit(slot, weapons[slot].display_name)
	_emit_ammo()
	EffectsManager.play_ui_click()
	if multiplayer.is_server():
		player.server_set_weapon(slot)
	else:
		player.request_weapon_switch.rpc_id(1, slot)

func start_reload() -> void:
	if weapons.is_empty() or local_reloading:
		return
	var weapon := weapons[current_slot]
	if magazine[current_slot] >= weapon.magazine_size or reserve[current_slot] <= 0:
		return
	local_reloading = true
	local_reload_end_ms = Time.get_ticks_msec() + int(weapon.reload_seconds * 1000.0)
	visual_reload = 1.0
	_emit_ammo()
	EffectsManager.play_3d("res://assets/audio/reload.wav", player.global_position, -3.0)
	if multiplayer.is_server():
		server_request_reload(multiplayer.get_unique_id(), current_slot)
	else:
		player.request_reload_weapon.rpc_id(1, current_slot)

func current_weapon() -> WeaponData:
	if weapons.is_empty():
		return null
	return weapons[current_slot]

func server_set_slot(slot: int) -> void:
	if slot >= 0 and slot < weapons.size():
		current_slot = slot
		_build_weapon_visuals()

func server_try_fire(shooter_peer: int, slot: int, origin: Vector3, direction: Vector3) -> void:
	if not multiplayer.is_server() or slot < 0 or slot >= weapons.size():
		return
	_complete_server_reload_if_ready(slot)
	var now := Time.get_ticks_msec()
	if now < int(server_next_shot_ms.get(slot, 0)) or now < int(server_reload_end_ms.get(slot, 0)):
		return
	var weapon := weapons[slot]
	if int(server_magazine.get(slot, 0)) <= 0:
		_sync_ammo_to_owner(shooter_peer, slot)
		return
	# Reject impossible shot origins and directions rather than trusting the client.
	if origin.distance_to(player.global_position + Vector3(0, 1.25, 0)) > 4.5:
		return
	var clean_direction := direction.normalized()
	if not clean_direction.is_finite() or clean_direction.length_squared() < 0.5:
		return
	var forward: Vector3 = -player.global_transform.basis.z.normalized()
	if clean_direction.dot(forward) < 0.15:
		return
	server_magazine[slot] = int(server_magazine[slot]) - 1
	server_next_shot_ms[slot] = now + int(weapon.seconds_between_shots() * 1000.0)
	var any_hit := false
	for pellet: int in range(maxi(weapon.pellets, 1)):
		var shot_direction := _apply_spread(clean_direction, weapon.spread_degrees * (0.35 if player.is_aiming else 1.0))
		any_hit = player.server_hitscan(weapon, origin, shot_direction) or any_hit
	GameManager.register_shot(any_hit, weapon.damage if any_hit else 0.0)
	NetworkManager.broadcast_fire_event(shooter_peer, slot, origin, clean_direction)
	_sync_ammo_to_owner(shooter_peer, slot)

func server_request_reload(peer_id: int, slot: int) -> void:
	if not multiplayer.is_server() or slot < 0 or slot >= weapons.size():
		return
	var now := Time.get_ticks_msec()
	if now < int(server_reload_end_ms.get(slot, 0)):
		return
	var weapon := weapons[slot]
	if int(server_magazine.get(slot, 0)) >= weapon.magazine_size or int(server_reserve.get(slot, 0)) <= 0:
		return
	server_reload_end_ms[slot] = now + int(weapon.reload_seconds * 1000.0)

func receive_replicated_fire(shooter_peer: int, slot: int, _origin: Vector3, _direction: Vector3) -> void:
	if shooter_peer == multiplayer.get_unique_id():
		return
	current_slot = clampi(slot, 0, maxi(weapons.size() - 1, 0))
	_build_weapon_visuals()
	_play_fire_visuals()

func apply_server_ammo(slot: int, magazine_count: int, reserve_count: int) -> void:
	if slot < 0 or slot >= weapons.size():
		return
	magazine[slot] = magazine_count
	reserve[slot] = reserve_count
	_emit_ammo()

func apply_remote_weapon(slot: int) -> void:
	current_slot = clampi(slot, 0, maxi(weapons.size() - 1, 0))
	_build_weapon_visuals()

func get_ammo_text() -> String:
	if weapons.is_empty():
		return "-- / --"
	return "%d / %d" % [magazine[current_slot], reserve[current_slot]]

func _try_local_fire() -> void:
	var now := Time.get_ticks_msec()
	var weapon := weapons[current_slot]
	if now < local_next_shot_ms or local_reloading:
		return
	if magazine[current_slot] <= 0:
		local_next_shot_ms = now + 250
		start_reload()
		return
	magazine[current_slot] -= 1
	local_next_shot_ms = now + int(weapon.seconds_between_shots() * 1000.0)
	visual_kick = minf(visual_kick + 0.75, 1.4)
	_play_fire_visuals()
	_emit_ammo()
	var origin: Vector3 = player.camera_rig.get_aim_origin()
	var direction: Vector3 = player.camera_rig.get_aim_direction()
	player.camera_rig.add_recoil(weapon.recoil_pitch * randf_range(0.75, 1.15), weapon.recoil_yaw)
	if multiplayer.is_server():
		server_try_fire(multiplayer.get_unique_id(), current_slot, origin, direction)
	else:
		player.request_fire.rpc_id(1, current_slot, origin, direction)

func _play_fire_visuals() -> void:
	if player and player.has_method("notify_shot_animation"):
		player.notify_shot_animation()
	visual_kick = minf(visual_kick + 0.55, 1.4)
	if muzzle_particles:
		muzzle_particles.restart()
		muzzle_particles.emitting = true
	if muzzle_light:
		muzzle_light.light_energy = 2.8 * weapons[current_slot].muzzle_energy
	EffectsManager.play_3d(weapons[current_slot].fire_sound_path, player.global_position, 1.0)

func _complete_local_reload() -> void:
	if not local_reloading:
		return
	local_reloading = false
	visual_reload = 0.0
	var weapon := weapons[current_slot]
	var needed := weapon.magazine_size - magazine[current_slot]
	var taken := mini(needed, reserve[current_slot])
	magazine[current_slot] += taken
	reserve[current_slot] -= taken
	_emit_ammo()

func _complete_server_reload_if_ready(slot: int) -> void:
	if int(server_reload_end_ms.get(slot, 0)) > 0 and Time.get_ticks_msec() >= int(server_reload_end_ms[slot]):
		_complete_server_reload(slot)

func _complete_server_reload(slot: int) -> void:
	var weapon := weapons[slot]
	var needed := weapon.magazine_size - int(server_magazine.get(slot, 0))
	var taken := mini(needed, int(server_reserve.get(slot, 0)))
	server_magazine[slot] = int(server_magazine.get(slot, 0)) + taken
	server_reserve[slot] = int(server_reserve.get(slot, 0)) - taken
	server_reload_end_ms[slot] = 0
	_sync_ammo_to_owner(str(player.name).to_int(), slot)

func _sync_ammo_to_owner(peer_id: int, slot: int) -> void:
	NetworkManager.sync_ammo_to_owner(peer_id, slot, int(server_magazine[slot]), int(server_reserve[slot]))

func _apply_spread(direction: Vector3, degrees: float) -> Vector3:
	var angle := deg_to_rad(degrees)
	var side := direction.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = direction.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(direction).normalized()
	var x := (randf() + randf() - 1.0) * angle
	var y := (randf() + randf() - 1.0) * angle
	return (direction + side * x + up * y).normalized()

func _build_weapon_visuals() -> void:
	if fps_anchor == null or tps_anchor == null or weapons.is_empty():
		return
	if is_instance_valid(fps_model):
		fps_model.queue_free()
	if is_instance_valid(tps_model):
		tps_model.queue_free()
	var packed := load(weapons[current_slot].model_path) as PackedScene
	if packed == null:
		return
	fps_model = packed.instantiate() as Node3D
	tps_model = packed.instantiate() as Node3D
	fps_model.scale = Vector3.ONE * 0.72
	tps_model.scale = Vector3.ONE * 0.78
	# Weapon GLBs use a different forward axis; adjust both views consistently.
	fps_model.rotation_degrees = Vector3(0, 180, 0)
	tps_model.rotation_degrees = Vector3(0, 180, 0)
	fps_anchor.add_child(fps_model)
	tps_anchor.add_child(tps_model)
	fps_model.position = Vector3(0.16, -0.17, -0.42)
	tps_model.position = Vector3(0.12, 1.12, -0.30)
	if muzzle_light == null:
		muzzle_light = OmniLight3D.new()
		muzzle_light.light_color = Color(1.0, 0.68, 0.25)
		muzzle_light.omni_range = 4.0
		muzzle_light.light_energy = 0.0
		fps_anchor.add_child(muzzle_light)
		muzzle_light.position = Vector3(0.22, -0.14, -0.8)
	if muzzle_particles == null:
		muzzle_particles = GPUParticles3D.new()
		muzzle_particles.amount = 7
		muzzle_particles.lifetime = 0.09
		muzzle_particles.one_shot = true
		muzzle_particles.explosiveness = 1.0
		muzzle_particles.emitting = false
		var process := ParticleProcessMaterial.new()
		process.direction = Vector3(0, 0, -1)
		process.spread = 14.0
		process.initial_velocity_min = 1.0
		process.initial_velocity_max = 2.5
		process.gravity = Vector3.ZERO
		muzzle_particles.process_material = process
		var flash_mesh := SphereMesh.new()
		flash_mesh.radius = 0.025
		flash_mesh.height = 0.05
		flash_mesh.radial_segments = 4
		flash_mesh.rings = 2
		var flash_material := StandardMaterial3D.new()
		flash_material.albedo_color = Color(1.0, 0.72, 0.16)
		flash_material.emission_enabled = true
		flash_material.emission = Color(1.0, 0.46, 0.05)
		flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flash_mesh.material = flash_material
		muzzle_particles.draw_pass_1 = flash_mesh
		fps_anchor.add_child(muzzle_particles)
		muzzle_particles.position = Vector3(0.22, -0.14, -0.85)

func _emit_ammo() -> void:
	if weapons.is_empty():
		return
	ammo_changed.emit(current_slot, magazine[current_slot], reserve[current_slot], local_reloading)
	weapon_changed.emit(current_slot, weapons[current_slot].display_name)