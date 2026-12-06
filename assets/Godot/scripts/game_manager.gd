extends Node
## Match-wide state and graphics presets. Mission/network authority lives elsewhere.

signal graphics_applied(quality: int)
signal stats_changed

const QUALITY_NAMES := ["Low", "Medium", "High"]
var match_stats: Dictionary = {}

func _ready() -> void:
	reset_match_stats()
	SaveManager.setting_changed.connect(_on_setting_changed)

func reset_match_stats() -> void:
	match_stats = {
		"kills": 0,
		"shots_fired": 0,
		"shots_hit": 0,
		"damage_dealt": 0.0,
		"revives": 0,
		"deaths": 0,
		"mission_time": 0.0,
		"success": false,
	}
	stats_changed.emit()

func register_shot(hit: bool, damage: float = 0.0) -> void:
	match_stats["shots_fired"] = int(match_stats["shots_fired"]) + 1
	if hit:
		match_stats["shots_hit"] = int(match_stats["shots_hit"]) + 1
		match_stats["damage_dealt"] = float(match_stats["damage_dealt"]) + damage

func accuracy() -> float:
	if int(match_stats["shots_fired"]) <= 0:
		return 0.0
	return 100.0 * float(match_stats["shots_hit"]) / float(match_stats["shots_fired"])

func format_time(seconds: float) -> String:
	var total := maxi(int(seconds), 0)
	return "%02d:%02d" % [total / 60, total % 60]

func apply_graphics() -> void:
	var quality := 0 if OS.has_feature("android") else clampi(int(SaveManager.get_setting("graphics_quality", 0)), 0, 2)
	SaveManager.apply_all()
	if not is_inside_tree():
		return
	for node: Node in get_tree().get_nodes_in_group("quality_lights"):
		var light := node as Light3D
		if light:
			light.shadow_enabled = quality >= 1
			if light is DirectionalLight3D:
				(light as DirectionalLight3D).directional_shadow_max_distance = [35.0, 65.0, 100.0][quality]
	for node: Node in get_tree().get_nodes_in_group("quality_environment"):
		var world := node as WorldEnvironment
		if world and world.environment:
			world.environment.ssao_enabled = false
			world.environment.glow_enabled = false
	graphics_applied.emit(quality)

func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == "graphics_quality":
		apply_graphics()

func load_results_payload() -> Dictionary:
	var payload := match_stats.duplicate(true)
	payload["accuracy"] = accuracy()
	payload["formatted_time"] = format_time(float(match_stats["mission_time"]))
	return payload