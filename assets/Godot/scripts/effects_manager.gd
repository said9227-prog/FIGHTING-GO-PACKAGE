extends Node
## Pooled impact, muzzle and positional audio effects for Android.

const MAX_IMPACTS := 10
const MAX_AUDIO_3D := 8
var _impact_pool: Array[GPUParticles3D] = []
var _audio_pool: Array[AudioStreamPlayer3D] = []
var _next_impact := 0
var _next_audio := 0
var _streams: Dictionary = {}

func _ready() -> void:
	for path: String in [
		"res://assets/audio/rifle_shot.wav", "res://assets/audio/pistol_shot.wav",
		"res://assets/audio/sniper_shot.wav", "res://assets/audio/reload.wav",
		"res://assets/audio/impact.wav", "res://assets/audio/jump.wav",
		"res://assets/audio/ui_click.wav", "res://assets/audio/mission_success.wav",
		"res://assets/audio/mission_fail.wav", "res://assets/audio/wind_loop.wav"
	]:
		if ResourceLoader.exists(path):
			_streams[path] = load(path)
	_build_pools()

func _build_pools() -> void:
	for i: int in range(MAX_IMPACTS):
		var particles := GPUParticles3D.new()
		particles.amount = 4
		particles.lifetime = 0.32
		particles.one_shot = true
		particles.explosiveness = 0.95
		particles.emitting = false
		particles.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
		var process := ParticleProcessMaterial.new()
		process.direction = Vector3(0, 1, 0)
		process.spread = 65.0
		process.initial_velocity_min = 1.0
		process.initial_velocity_max = 3.0
		process.gravity = Vector3(0, -5, 0)
		process.scale_min = 0.4
		process.scale_max = 1.0
		particles.process_material = process
		var chip := SphereMesh.new()
		chip.radius = 0.018
		chip.height = 0.036
		chip.radial_segments = 4
		chip.rings = 2
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.72, 0.58, 0.35)
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		chip.material = material
		particles.draw_pass_1 = chip
		add_child(particles)
		_impact_pool.append(particles)
	for i: int in range(MAX_AUDIO_3D):
		var player := AudioStreamPlayer3D.new()
		player.bus = "SFX"
		player.max_distance = 65.0
		player.unit_size = 6.0
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(player)
		_audio_pool.append(player)

func spawn_impact(world_position: Vector3, normal: Vector3 = Vector3.UP) -> void:
	if _impact_pool.is_empty():
		return
	var particles := _impact_pool[_next_impact]
	_next_impact = (_next_impact + 1) % _impact_pool.size()
	particles.global_position = world_position + normal.normalized() * 0.025
	particles.restart()
	particles.emitting = true
	play_3d("res://assets/audio/impact.wav", world_position, -8.0)

func play_3d(path: String, world_position: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not _streams.has(path) or _audio_pool.is_empty():
		return
	var player := _audio_pool[_next_audio]
	_next_audio = (_next_audio + 1) % _audio_pool.size()
	player.stop()
	player.stream = _streams[path]
	player.global_position = world_position
	player.volume_db = volume_db
	player.pitch_scale = pitch * randf_range(0.97, 1.03)
	player.play()

func play_ui_click() -> void:
	if not _streams.has("res://assets/audio/ui_click.wav"):
		return
	var player := AudioStreamPlayer.new()
	player.stream = _streams["res://assets/audio/ui_click.wav"]
	player.bus = "SFX"
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()

func stream(path: String) -> AudioStream:
	return _streams.get(path) as AudioStream

# Lightweight pooled-by-lifetime tracer; capped to avoid runaway allocations on phones.
func spawn_tracer(start: Vector3, finish: Vector3, tint: Color = Color(1.0, 0.72, 0.2)) -> void:
	var active := get_tree().get_nodes_in_group("bullet_tracers")
	if active.size() >= 8:
		active[0].queue_free()
	var distance := start.distance_to(finish)
	if distance < 0.25:
		return
	var tracer := MeshInstance3D.new()
	tracer.add_to_group("bullet_tracers")
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.012, 0.012, minf(distance, 55.0))
	tracer.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer.material_override = material
	add_child(tracer)
	tracer.global_position = (start + finish) * 0.5
	tracer.look_at(finish, Vector3.UP)
	get_tree().create_timer(0.075).timeout.connect(tracer.queue_free)
