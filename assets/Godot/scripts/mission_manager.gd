extends Node
## Host-authoritative mission stages, checkpoints and results for Dark Village.

signal objective_changed(stage: int, objective: String)
signal checkpoint_reached(checkpoint_id: String)
signal mission_finished(success: bool, payload: Dictionary)

enum Stage {
	ENTER_VILLAGE,
	LOCATE_PATROL,
	ELIMINATE_HOSTILES,
	SECURE_VILLAGE,
	RESCUE_TEAMMATE,
	REACH_EXTRACTION,
	SUCCESS,
	FAILED,
}

const MISSION_RESOURCE := preload("res://resources/missions/operation_dark_village.tres")
const CHECKPOINT_PATH := "user://mission_checkpoint.cfg"

var mission_data: MissionData = MISSION_RESOURCE
var stage: int = Stage.ENTER_VILLAGE
var mission_active := false
var mission_time := 0.0
var enemies_remaining := 0
var rescue_required := false
var checkpoint_id := "insertion"
var pending_checkpoint := ""
var extraction_center := Vector3(65, 0, -58)
var last_result: Dictionary = {}
var _secure_timer := 3.0
var _state_sync_elapsed := 0.0
var _failure_reason := ""

func _ready() -> void:
	pass

func _process(delta: float) -> void:
	if not multiplayer.is_server() or not mission_active or not NetworkManager.is_host or NetworkManager.peer == null:
		return
	mission_time += delta
	if stage == Stage.SECURE_VILLAGE:
		_secure_timer -= delta
		if _secure_timer <= 0.0:
			if rescue_required:
				_set_stage(Stage.RESCUE_TEAMMATE)
			else:
				_set_stage(Stage.REACH_EXTRACTION)
				save_checkpoint("village_secure")
			_sync_state()
	if stage == Stage.REACH_EXTRACTION:
		_server_check_extraction()
	_state_sync_elapsed += delta
	if _state_sync_elapsed >= 1.0:
		_state_sync_elapsed = 0.0
		_sync_state()

func prepare_server_scene() -> int:
	if not multiplayer.is_server():
		return mission_data.target_enemy_count
	stage = Stage.ENTER_VILLAGE
	checkpoint_id = "insertion"
	rescue_required = false
	enemies_remaining = mission_data.target_enemy_count
	mission_time = 0.0
	_secure_timer = 3.0
	if not pending_checkpoint.is_empty():
		checkpoint_id = pending_checkpoint
		match pending_checkpoint:
			"village_gate":
				stage = Stage.LOCATE_PATROL
			"village_secure":
				stage = Stage.REACH_EXTRACTION
				enemies_remaining = 0
				return 0
	return mission_data.target_enemy_count

func begin_mission() -> void:
	if not multiplayer.is_server():
		return
	mission_active = true
	_failure_reason = ""
	if stage != Stage.REACH_EXTRACTION:
		enemies_remaining = 0
		for node: Node in get_tree().get_nodes_in_group("enemies"):
			if node is EnemyAI and not (node as EnemyAI).dead:
				enemies_remaining += 1
	_sync_state()
	_announce_objective()

func on_player_entered_village(_peer_id: int) -> void:
	if not multiplayer.is_server() or not mission_active:
		return
	if stage == Stage.ENTER_VILLAGE:
		checkpoint_id = "village_gate"
		save_checkpoint(checkpoint_id)
		_set_stage(Stage.LOCATE_PATROL)
		_sync_state()

func on_patrol_detected() -> void:
	if not multiplayer.is_server() or not mission_active:
		return
	if stage == Stage.LOCATE_PATROL:
		_set_stage(Stage.ELIMINATE_HOSTILES)
		_sync_state()

func on_enemy_killed(_enemy_name: String) -> void:
	if not multiplayer.is_server() or not mission_active:
		return
	if stage == Stage.LOCATE_PATROL:
		stage = Stage.ELIMINATE_HOSTILES
	enemies_remaining = maxi(0, enemies_remaining - 1)
	if enemies_remaining <= 0 and stage in [Stage.ELIMINATE_HOSTILES, Stage.LOCATE_PATROL]:
		stage = Stage.SECURE_VILLAGE
		_secure_timer = 3.0
		save_checkpoint("village_secure")
	_sync_state()
	_announce_objective()

func on_player_downed(_peer_id: int) -> void:
	if not multiplayer.is_server() or not mission_active:
		return
	rescue_required = true
	if stage != Stage.SUCCESS and stage != Stage.FAILED:
		stage = Stage.RESCUE_TEAMMATE
	_sync_state()
	_announce_objective()
	if _all_players_incapacitated():
		finish_mission(false, "Both soldiers were incapacitated.")

func on_player_dead(_peer_id: int) -> void:
	if multiplayer.is_server() and mission_active:
		finish_mission(false, "A soldier died before extraction.")

func on_player_revived(_peer_id: int) -> void:
	if not multiplayer.is_server() or not mission_active:
		return
	var anyone_downed := false
	for peer_id: int in NetworkManager.server_downed:
		if NetworkManager.server_downed[peer_id]:
			anyone_downed = true
			break
	rescue_required = anyone_downed
	if not rescue_required:
		stage = Stage.REACH_EXTRACTION if enemies_remaining <= 0 else Stage.ELIMINATE_HOSTILES
	_sync_state()
	_announce_objective()

func on_peer_disconnected(_peer_id: int) -> void:
	# The host keeps the mission alive so the reconnect flow can restore it.
	if multiplayer.is_server() and mission_active:
		_sync_state()

func set_extraction_zone(center: Vector3, radius: float) -> void:
	extraction_center = center
	mission_data.extraction_radius = radius

func save_checkpoint(id: String) -> void:
	checkpoint_id = id
	var config := ConfigFile.new()
	config.set_value("mission", "id", String(mission_data.mission_id))
	config.set_value("mission", "checkpoint", id)
	config.set_value("mission", "time", mission_time)
	var error := config.save(CHECKPOINT_PATH)
	if error == OK:
		checkpoint_reached.emit(id)

func read_saved_checkpoint() -> String:
	var config := ConfigFile.new()
	if config.load(CHECKPOINT_PATH) != OK:
		return ""
	if str(config.get_value("mission", "id", "")) != String(mission_data.mission_id):
		return ""
	return str(config.get_value("mission", "checkpoint", ""))

func clear_saved_checkpoint() -> void:
	if FileAccess.file_exists(CHECKPOINT_PATH):
		DirAccess.remove_absolute(CHECKPOINT_PATH)

func restart_from_checkpoint() -> void:
	if not multiplayer.is_server():
		return
	pending_checkpoint = checkpoint_id
	GameManager.reset_match_stats()
	NetworkManager.start_match()

func restart_mission() -> void:
	if not multiplayer.is_server():
		return
	pending_checkpoint = ""
	checkpoint_id = "insertion"
	GameManager.reset_match_stats()
	NetworkManager.start_match()

func finish_mission(success: bool, reason: String = "") -> void:
	if not multiplayer.is_server() or not mission_active:
		return
	mission_active = false
	stage = Stage.SUCCESS if success else Stage.FAILED
	_failure_reason = reason
	GameManager.match_stats["mission_time"] = mission_time
	GameManager.match_stats["success"] = success
	var payload := GameManager.load_results_payload()
	payload["success"] = success
	payload["reason"] = reason
	payload["checkpoint"] = checkpoint_id
	payload["stage"] = stage
	last_result = payload.duplicate(true)
	if success:
		clear_saved_checkpoint()
	_show_results.rpc(success, payload)

func get_objective_text() -> String:
	match stage:
		Stage.ENTER_VILLAGE:
			return "Enter the village through the eastern gate"
		Stage.LOCATE_PATROL:
			return "Locate the enemy patrol in Dark Village"
		Stage.ELIMINATE_HOSTILES:
			return "Eliminate hostile units (%d remaining)" % enemies_remaining
		Stage.SECURE_VILLAGE:
			return "Secure the village and regroup"
		Stage.RESCUE_TEAMMATE:
			return "Reach your downed teammate and hold INTERACT"
		Stage.REACH_EXTRACTION:
			return "Both soldiers: reach the green extraction zone"
		Stage.SUCCESS:
			return "Mission complete"
		Stage.FAILED:
			return "Mission failed: %s" % _failure_reason
	return "Operation Dark Village"

func get_progress() -> float:
	return clampf(float(stage) / float(Stage.SUCCESS), 0.0, 1.0)

func _set_stage(new_stage: int) -> void:
	stage = new_stage
	_announce_objective()

func _announce_objective() -> void:
	objective_changed.emit(stage, get_objective_text())

func _all_players_incapacitated() -> bool:
	if NetworkManager.profiles.is_empty():
		return false
	for peer_id: int in NetworkManager.profiles:
		if not NetworkManager.server_downed.get(peer_id, false) and not NetworkManager.server_dead.get(peer_id, false):
			return false
	return true

func _server_check_extraction() -> void:
	var checked := 0
	for peer_id: int in NetworkManager.profiles:
		if NetworkManager.server_downed.get(peer_id, false) or NetworkManager.server_dead.get(peer_id, false):
			return
		var player := NetworkManager.get_player_node(peer_id)
		if not is_instance_valid(player):
			return
		var flat_player: Vector3 = player.global_position
		flat_player.y = 0.0
		var flat_zone := extraction_center
		flat_zone.y = 0.0
		if flat_player.distance_to(flat_zone) > mission_data.extraction_radius:
			return
		checked += 1
	if checked > 0:
		finish_mission(true, "Village secured and both soldiers extracted.")

func _sync_state() -> void:
	if multiplayer.is_server():
		_sync_mission_state.rpc(stage, enemies_remaining, mission_time, rescue_required, checkpoint_id)

@rpc("authority", "call_local", "reliable")
func _sync_mission_state(new_stage: int, remaining: int, time_seconds: float, needs_rescue: bool, checkpoint: String) -> void:
	stage = new_stage
	enemies_remaining = remaining
	mission_time = time_seconds
	rescue_required = needs_rescue
	checkpoint_id = checkpoint
	mission_active = stage != Stage.SUCCESS and stage != Stage.FAILED
	objective_changed.emit(stage, get_objective_text())

@rpc("any_peer", "call_remote", "reliable")
func request_mission_state() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	_sync_mission_state.rpc_id(sender, stage, enemies_remaining, mission_time, rescue_required, checkpoint_id)

@rpc("authority", "call_local", "reliable")
func _show_results(success: bool, payload: Dictionary) -> void:
	last_result = payload.duplicate(true)
	last_result["success"] = success
	mission_finished.emit(success, last_result)
	get_tree().change_scene_to_file("res://scenes/results.tscn")