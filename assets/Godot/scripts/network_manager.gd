extends Node
## ENet LAN session management.
## The host (peer 1) owns mission, enemies, health, ammunition and revives.
## Movement is client-predicted and server-validated; combat outcomes are never
## accepted from a client.

signal hosting_started(port: int)
signal connection_succeeded
signal connection_failed(reason: String)
signal connection_status_changed(status: String)
signal profiles_changed
signal peer_disconnected_notice(player_name: String)
signal health_synchronized(peer_id: int, health: float, downed: bool)
signal revive_progress_synchronized(target_peer: int, progress: float)
signal reconnecting(attempt: int, maximum: int)

const PROTOCOL_VERSION := 1
const DEFAULT_PORT := 24567
const MAX_PLAYERS := 2
const CONNECT_TIMEOUT_SECONDS := 12.0
const MAX_RECONNECT_ATTEMPTS := 2

var peer: ENetMultiplayerPeer
var is_host := false
var is_connecting := false
var intentional_disconnect := false
var match_started := false
var local_profile: Dictionary = {}
var profiles: Dictionary = {}
var connection_elapsed := 0.0
var reconnect_address := ""
var reconnect_port := DEFAULT_PORT
var reconnect_attempts := 0
var reconnect_countdown := -1.0

# Server-only authoritative state.
var server_health: Dictionary = {}
var server_downed: Dictionary = {}
var server_dead: Dictionary = {}
var server_last_transform: Dictionary = {}
var server_last_transform_ms: Dictionary = {}
var server_revive_progress: Dictionary = {}
var server_revive_last_ms: Dictionary = {}

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func _process(delta: float) -> void:
	if is_connecting:
		connection_elapsed += delta
		if connection_elapsed >= CONNECT_TIMEOUT_SECONDS:
			var reason := "Connection timed out. Check the host IP, port and hotspot."
			close_connection()
			connection_failed.emit(reason)
			connection_status_changed.emit(reason)
	if reconnect_countdown > 0.0:
		reconnect_countdown -= delta
		if reconnect_countdown <= 0.0:
			_attempt_reconnect()
	if is_host and match_started:
		_server_update_revive_timeouts()

func host_game(player_name: String, port: int = DEFAULT_PORT) -> Error:
	close_connection(false)
	peer = ENetMultiplayerPeer.new()
	var error := peer.create_server(port, MAX_PLAYERS)
	if error != OK:
		peer = null
		return error
	multiplayer.multiplayer_peer = peer
	is_host = true
	intentional_disconnect = false
	match_started = false
	local_profile = _make_profile(player_name, 1)
	profiles = {1: local_profile.duplicate(true)}
	reconnect_attempts = 0
	connection_status_changed.emit("Hosting on UDP port %d" % port)
	hosting_started.emit(port)
	profiles_changed.emit()
	return OK

func join_game(player_name: String, address: String, port: int = DEFAULT_PORT) -> Error:
	close_connection(false)
	intentional_disconnect = false
	reconnect_address = address.strip_edges()
	reconnect_port = port
	peer = ENetMultiplayerPeer.new()
	var error := peer.create_client(reconnect_address, port)
	if error != OK:
		peer = null
		return error
	multiplayer.multiplayer_peer = peer
	is_host = false
	var server_timeout := peer.get_peer(1)
	if server_timeout:
		server_timeout.set_timeout(8, 3000, 10000)
	match_started = false
	local_profile = _make_profile(player_name, 0)
	profiles.clear()
	is_connecting = true
	connection_elapsed = 0.0
	connection_status_changed.emit("Connecting to %s:%d…" % [reconnect_address, port])
	return OK

func close_connection(mark_intentional: bool = true) -> void:
	if mark_intentional:
		intentional_disconnect = true
		reconnect_countdown = -1.0
	if peer:
		peer.close()
	peer = null
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer = null
	is_host = false
	is_connecting = false
	connection_elapsed = 0.0
	profiles.clear()
	server_health.clear()
	server_downed.clear()
	server_dead.clear()
	server_last_transform.clear()
	server_last_transform_ms.clear()
	server_revive_progress.clear()
	server_revive_last_ms.clear()
	match_started = false
	profiles_changed.emit()

func start_match() -> bool:
	if not is_host:
		return false
	if profiles.is_empty():
		return false
	match_started = true
	GameManager.reset_match_stats()
	reset_server_match_state()
	_load_gameplay.rpc()
	return true

func request_start_match() -> void:
	if is_host:
		start_match()
	else:
		_server_start_match.rpc_id(1)

func set_local_ready(ready: bool) -> void:
	local_profile["ready"] = ready
	if is_host:
		profiles[1] = local_profile.duplicate(true)
		_sync_profiles.rpc(profiles.duplicate(true), match_started)
	else:
		_submit_ready.rpc_id(1, ready)

func return_to_lobby() -> void:
	if not is_host:
		return
	_load_lobby.rpc()

func disconnect_to_menu() -> void:
	close_connection()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func reset_server_match_state() -> void:
	if not is_host:
		return
	server_health.clear()
	server_downed.clear()
	server_dead.clear()
	server_last_transform.clear()
	server_last_transform_ms.clear()
	server_revive_progress.clear()
	server_revive_last_ms.clear()
	for peer_id: int in profiles:
		server_health[peer_id] = 100.0
		server_downed[peer_id] = false
		server_dead[peer_id] = false

func publish_player_transform(peer_id: int, world_position: Vector3, yaw: float, pitch: float, stance: int, animation: StringName) -> void:
	if not peer:
		return
	if is_host:
		_accept_player_transform(peer_id, world_position, yaw, pitch, stance, animation)
	else:
		_submit_player_transform.rpc_id(1, world_position, yaw, pitch, stance, animation)

func server_apply_damage(peer_id: int, amount: float, _source: String = "enemy") -> void:
	if not is_host or amount <= 0.0 or not server_health.has(peer_id):
		return
	if bool(server_downed.get(peer_id, false)) or bool(server_dead.get(peer_id, false)):
		return
	server_health[peer_id] = maxf(0.0, float(server_health[peer_id]) - amount)
	if float(server_health[peer_id]) <= 0.0:
		server_downed[peer_id] = true
		server_revive_progress[peer_id] = 0.0
		server_revive_last_ms[-peer_id] = Time.get_ticks_msec()
		MissionManager.on_player_downed(peer_id)
	_sync_player_health.rpc(peer_id, float(server_health[peer_id]), true if float(server_health[peer_id]) <= 0.0 else bool(server_downed[peer_id]))

func server_mark_dead(peer_id: int) -> void:
	if not is_host or not server_downed.get(peer_id, false):
		return
	server_dead[peer_id] = true
	server_downed[peer_id] = false
	server_revive_last_ms.erase(-peer_id)
	_sync_player_death.rpc(peer_id)
	MissionManager.on_player_dead(peer_id)

func request_revive(target_peer: int, delta: float) -> void:
	if target_peer <= 0:
		return
	if is_host:
		_process_revive_request(multiplayer.get_unique_id(), target_peer, delta)
	else:
		_submit_revive.rpc_id(1, target_peer, delta)

func get_player_node(peer_id: int) -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var players := scene.get_node_or_null("Players")
	if players == null:
		return null
	return players.get_node_or_null(str(peer_id))

func get_peer_name(peer_id: int) -> String:
	if profiles.has(peer_id):
		return str(profiles[peer_id].get("name", "Player"))
	return "Player %d" % peer_id

func get_lan_addresses() -> PackedStringArray:
	var result := PackedStringArray()
	for address: String in IP.get_local_addresses():
		if address.contains(":") or address.begins_with("127."):
			continue
		if address.begins_with("192.168.") or address.begins_with("10.") or address.begins_with("172."):
			if not result.has(address):
				result.append(address)
	if result.is_empty():
		result.append("127.0.0.1 (this device only)")
	return result

func _make_profile(player_name: String, peer_id: int) -> Dictionary:
	var clean_name := player_name.strip_edges().substr(0, 20)
	if clean_name.is_empty():
		clean_name = "Soldier"
	return {
		"name": clean_name,
		"peer_id": peer_id,
		"ready": peer_id == 1,
		"protocol": PROTOCOL_VERSION,
	}

func _on_peer_connected(peer_id: int) -> void:
	if not is_host:
		return
	var remote_timeout := peer.get_peer(peer_id)
	if remote_timeout:
		remote_timeout.set_timeout(8, 3000, 10000)
	connection_status_changed.emit("Peer %d connected; negotiating profile…" % peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	if not is_host:
		return
	var old_name := get_peer_name(peer_id)
	profiles.erase(peer_id)
	server_health.erase(peer_id)
	server_downed.erase(peer_id)
	server_dead.erase(peer_id)
	var old_player := get_player_node(peer_id)
	if is_instance_valid(old_player):
		old_player.queue_free()
	_sync_profiles.rpc(profiles.duplicate(true), match_started)
	peer_disconnected_notice.emit(old_name)
	if match_started:
		MissionManager.on_peer_disconnected(peer_id)

func _on_connected_to_server() -> void:
	is_connecting = false
	reconnect_attempts = 0
	reconnect_countdown = -1.0
	local_profile["peer_id"] = multiplayer.get_unique_id()
	_register_profile.rpc_id(1, local_profile)
	connection_succeeded.emit()
	connection_status_changed.emit("Connected; waiting for host state…")

func _on_connection_failed() -> void:
	is_connecting = false
	var reason := "Could not connect. Verify both phones use the same hotspot and the host IP is correct."
	connection_failed.emit(reason)
	connection_status_changed.emit(reason)

func _on_server_disconnected() -> void:
	profiles.clear()
	profiles_changed.emit()
	connection_status_changed.emit("Host disconnected")
	if not intentional_disconnect and not reconnect_address.is_empty() and reconnect_attempts < MAX_RECONNECT_ATTEMPTS:
		reconnect_attempts += 1
		reconnect_countdown = 2.0
		reconnecting.emit(reconnect_attempts, MAX_RECONNECT_ATTEMPTS)
	else:
		connection_failed.emit("Host disconnected. Reconnection is unavailable.")

func _attempt_reconnect() -> void:
	if intentional_disconnect:
		return
	connection_status_changed.emit("Reconnecting (%d/%d)…" % [reconnect_attempts, MAX_RECONNECT_ATTEMPTS])
	join_game(str(local_profile.get("name", "Soldier")), reconnect_address, reconnect_port)

func _accept_player_transform(peer_id: int, world_position: Vector3, yaw: float, pitch: float, stance: int, animation: StringName) -> void:
	if not profiles.has(peer_id):
		return
	var now := Time.get_ticks_msec()
	if server_last_transform.has(peer_id):
		var previous: Vector3 = server_last_transform[peer_id]
		var elapsed := maxf(float(now - int(server_last_transform_ms.get(peer_id, now))) / 1000.0, 0.001)
		# Allows sprinting/falling while rejecting teleports and impossible speeds.
		if world_position.distance_to(previous) > maxf(2.0, elapsed * 9.0 + 0.65):
			return
	if absf(world_position.x) > 180.0 or absf(world_position.z) > 180.0 or world_position.y < -20.0 or world_position.y > 60.0:
		return
	server_last_transform[peer_id] = world_position
	server_last_transform_ms[peer_id] = now
	_replicate_player_transform.rpc(peer_id, world_position, yaw, pitch, stance, animation)

func _process_revive_request(sender: int, target_peer: int, delta: float) -> void:
	if sender == target_peer or not server_downed.get(target_peer, false):
		return
	if server_downed.get(sender, false) or server_dead.get(sender, false):
		return
	var rescuer := get_player_node(sender)
	var target := get_player_node(target_peer)
	if not is_instance_valid(rescuer) or not is_instance_valid(target):
		return
	if rescuer.global_position.distance_to(target.global_position) > 2.4:
		return
	var now := Time.get_ticks_msec()
	server_revive_last_ms[target_peer] = now
	var progress := float(server_revive_progress.get(target_peer, 0.0)) + clampf(delta, 0.0, 0.12)
	server_revive_progress[target_peer] = progress
	var required := float(MissionManager.mission_data.revive_hold_seconds)
	_sync_revive_progress.rpc(target_peer, clampf(progress / required, 0.0, 1.0))
	if progress >= required:
		server_health[target_peer] = 45.0
		server_downed[target_peer] = false
		server_revive_progress[target_peer] = 0.0
		server_revive_last_ms.erase(-target_peer)
		GameManager.match_stats["revives"] = int(GameManager.match_stats["revives"]) + 1
		_sync_player_health.rpc(target_peer, 45.0, false)
		_sync_revive_progress.rpc(target_peer, 0.0)
		MissionManager.on_player_revived(target_peer)

func _server_update_revive_timeouts() -> void:
	var now := Time.get_ticks_msec()
	for target: int in server_revive_progress.keys():
		if float(server_revive_progress[target]) > 0.0 and now - int(server_revive_last_ms.get(target, 0)) > 350:
			server_revive_progress[target] = 0.0
			_sync_revive_progress.rpc(target, 0.0)
	for peer_id: int in server_downed.keys():
		if server_downed[peer_id] and not server_dead.get(peer_id, false):
			var down_since := int(server_revive_last_ms.get(-peer_id, now))
			if not server_revive_last_ms.has(-peer_id):
				server_revive_last_ms[-peer_id] = now
			elif float(now - down_since) / 1000.0 >= MissionManager.mission_data.bleedout_seconds:
				server_mark_dead(peer_id)

func broadcast_fire_event(shooter_peer: int, slot: int, origin: Vector3, direction: Vector3) -> void:
	if is_host:
		_replicate_fire_event.rpc(shooter_peer, slot, origin, direction)

func broadcast_impact(world_position: Vector3, normal: Vector3) -> void:
	if is_host:
		_replicate_impact.rpc(world_position, normal)

func broadcast_weapon_switch(peer_id: int, slot: int) -> void:
	if is_host:
		_replicate_weapon_switch.rpc(peer_id, slot)

func sync_ammo_to_owner(peer_id: int, slot: int, magazine_count: int, reserve_count: int) -> void:
	if not is_host:
		return
	if peer_id == 1:
		var host_player := get_player_node(1)
		if is_instance_valid(host_player) and host_player.has_method("receive_server_ammo"):
			host_player.receive_server_ammo(slot, magazine_count, reserve_count)
	else:
		_sync_ammo.rpc_id(peer_id, peer_id, slot, magazine_count, reserve_count)

@rpc("authority", "call_local", "unreliable")
func _replicate_fire_event(shooter_peer: int, slot: int, origin: Vector3, direction: Vector3) -> void:
	var shooter := get_player_node(shooter_peer)
	if is_instance_valid(shooter) and shooter.has_method("receive_replicated_fire"):
		shooter.receive_replicated_fire(shooter_peer, slot, origin, direction)

@rpc("authority", "call_local", "unreliable")
func _replicate_impact(world_position: Vector3, normal: Vector3) -> void:
	EffectsManager.spawn_impact(world_position, normal)

@rpc("authority", "call_local", "reliable")
func _replicate_weapon_switch(peer_id: int, slot: int) -> void:
	var player := get_player_node(peer_id)
	if is_instance_valid(player) and player.has_method("receive_replicated_fire"):
		player.weapon_controller.apply_remote_weapon(slot)

@rpc("authority", "call_remote", "reliable")
func _sync_ammo(peer_id: int, slot: int, magazine_count: int, reserve_count: int) -> void:
	var target := get_player_node(peer_id)
	if is_instance_valid(target) and target.has_method("receive_server_ammo"):
		target.receive_server_ammo(slot, magazine_count, reserve_count)

@rpc("any_peer", "call_remote", "reliable")
func _register_profile(profile: Dictionary) -> void:
	if not is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	if int(profile.get("protocol", 0)) != PROTOCOL_VERSION:
		_sync_profiles.rpc_id(sender, {}, match_started)
		return
	if profiles.size() >= MAX_PLAYERS and not profiles.has(sender):
		return
	var clean := _make_profile(str(profile.get("name", "Soldier")), sender)
	clean["ready"] = false
	profiles[sender] = clean
	if match_started:
		server_health[sender] = 100.0
		server_downed[sender] = false
		server_dead[sender] = false
	_sync_profiles.rpc(profiles.duplicate(true), match_started)
	if match_started:
		_load_gameplay.rpc_id(sender)
	connection_succeeded.emit()

@rpc("any_peer", "call_remote", "reliable")
func _submit_ready(ready: bool) -> void:
	if not is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	if profiles.has(sender):
		profiles[sender]["ready"] = ready
		_sync_profiles.rpc(profiles.duplicate(true), match_started)

@rpc("authority", "call_local", "reliable")
func _sync_profiles(profile_data: Dictionary, started: bool) -> void:
	profiles = profile_data.duplicate(true)
	match_started = started
	profiles_changed.emit()

@rpc("any_peer", "call_remote", "reliable")
func _server_start_match() -> void:
	if is_host and multiplayer.get_remote_sender_id() == 1:
		start_match()

@rpc("authority", "call_local", "reliable")
func _load_gameplay() -> void:
	get_tree().change_scene_to_file("res://scenes/gameplay.tscn")

@rpc("authority", "call_local", "reliable")
func _load_lobby() -> void:
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_player_transform(world_position: Vector3, yaw: float, pitch: float, stance: int, animation: StringName) -> void:
	if not is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	_accept_player_transform(sender, world_position, yaw, pitch, stance, animation)

@rpc("authority", "call_local", "unreliable_ordered")
func _replicate_player_transform(peer_id: int, world_position: Vector3, yaw: float, pitch: float, stance: int, animation: StringName) -> void:
	if peer_id == multiplayer.get_unique_id():
		return
	var player := get_player_node(peer_id)
	if is_instance_valid(player) and player.has_method("apply_remote_state"):
		player.apply_remote_state(world_position, yaw, pitch, stance, animation)

@rpc("authority", "call_local", "reliable")
func _sync_player_health(peer_id: int, health: float, downed: bool) -> void:
	health_synchronized.emit(peer_id, health, downed)
	var player := get_player_node(peer_id)
	if is_instance_valid(player) and player.has_method("apply_health_state"):
		player.apply_health_state(health, downed)

@rpc("authority", "call_local", "reliable")
func _sync_player_death(peer_id: int) -> void:
	var player := get_player_node(peer_id)
	if is_instance_valid(player) and player.has_method("apply_death_state"):
		player.apply_death_state()

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_revive(target_peer: int, delta: float) -> void:
	if is_host:
		_process_revive_request(multiplayer.get_remote_sender_id(), target_peer, delta)

@rpc("authority", "call_local", "unreliable")
func _sync_revive_progress(target_peer: int, progress: float) -> void:
	revive_progress_synchronized.emit(target_peer, progress)