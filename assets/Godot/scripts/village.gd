extends Node3D
## Operation Dark Village environment built from licensed low-poly GLB assets.

const GROUND_MATERIAL := preload("res://assets/materials/ground.tres")
const EXTRACTION_MATERIAL := preload("res://assets/materials/extraction.tres")
const ENVIRONMENT_PATH := "res://assets/models/environment/"

func _ready() -> void:
	_create_ground()
	_create_navigation()
	_build_village()
	_create_markers()
	_create_entrance_area()
	_create_extraction_zone()

func _create_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = 1
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(180, 1, 180)
	collision.shape = box
	collision.position.y = -0.5
	body.add_child(collision)
	var ground_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(180, 180)
	plane.subdivide_width = 20
	plane.subdivide_depth = 20
	ground_mesh.mesh = plane
	ground_mesh.material_override = GROUND_MATERIAL
	body.add_child(ground_mesh)
	add_child(body)

func _create_navigation() -> void:
	# A runtime grid supplies NavigationAgent3D with a real navigation map.
	# Buildings still use physics collision; patrol routes stay in open lanes.
	var region := NavigationRegion3D.new()
	region.name = "NavigationRegion3D"
	var navigation := NavigationMesh.new()
	navigation.cell_size = 0.3
	navigation.cell_height = 0.2
	navigation.agent_height = 1.8
	navigation.agent_radius = 0.38
	navigation.agent_max_climb = 0.35
	navigation.agent_max_slope = 42.0
	var vertices := PackedVector3Array()
	var step := 10.0
	var cells := 16
	for z: int in range(cells + 1):
		for x: int in range(cells + 1):
			vertices.append(Vector3((float(x) - cells * 0.5) * step, 0.03, (float(z) - cells * 0.5) * step))
	navigation.vertices = vertices
	for z: int in range(cells):
		for x: int in range(cells):
			var a := z * (cells + 1) + x
			navigation.add_polygon(PackedInt32Array([a, a + 1, a + cells + 2, a + cells + 1]))
	region.navigation_mesh = navigation
	add_child(region)

func _build_village() -> void:
	var buildings: Array[Array] = [
		["structure.glb", Vector3(-11, 0, 18), 0.0, 6.0],
		["structure-metal.glb", Vector3(12, 0, 13), -90.0, 6.0],
		["structure.glb", Vector3(-14, 0, -9), 90.0, 6.5],
		["structure-canvas.glb", Vector3(14, 0, -12), 0.0, 6.0],
		["structure-metal.glb", Vector3(-10, 0, -31), 180.0, 6.0],
		["structure.glb", Vector3(12, 0, -35), 180.0, 6.5],
		["structure-metal-roof.glb", Vector3(0, 0, -42), 0.0, 7.0],
		["tent.glb", Vector3(23, 0, 25), -35.0, 4.5],
		["tent.glb", Vector3(-25, 0, 25), 35.0, 4.5],
	]
	for item: Array in buildings:
		_add_model(str(item[0]), item[1], float(item[2]), Vector3.ONE * float(item[3]), true)
	for x: int in range(-20, 21, 4):
		if x < -4 or x > 4:
			_add_model("fence-fortified.glb", Vector3(x, 0, 32), 0, Vector3(4, 4, 4), true)
	for z: int in range(-48, 33, 4):
		_add_model("fence.glb", Vector3(-29, 0, z), 90, Vector3(4, 4, 4), true)
		_add_model("fence.glb", Vector3(29, 0, z), 90, Vector3(4, 4, 4), true)
	var props: Array[Array] = [
		["barrel.glb", Vector3(5, 0, 28), 3.5], ["barrel.glb", Vector3(6.1, 0, 28), 3.5],
		["box-large.glb", Vector3(-6, 0, 24), 4.0], ["box-large.glb", Vector3(-20, 0, -20), 4.0],
		["workbench.glb", Vector3(18, 0, -20), 4.0], ["campfire-pit.glb", Vector3(0, 0, 1), 4.0],
		["signpost.glb", Vector3(5, 0, 34), 4.0], ["rock-a.glb", Vector3(23, 0, -4), 4.0],
		["rock-b.glb", Vector3(-23, 0, -4), 4.0], ["rock-c.glb", Vector3(18, 0, 38), 4.5],
	]
	for item: Array in props:
		_add_model(str(item[0]), item[1], 0, Vector3.ONE * float(item[2]), true)
	for i: int in range(34):
		var angle := float(i) * 2.39996
		var radius := 47.0 + float(i % 5) * 6.0
		var model := "tree-tall.glb" if i % 3 == 0 else ("tree-autumn.glb" if i % 3 == 1 else "tree.glb")
		_add_model(model, Vector3(cos(angle) * radius, 0, sin(angle) * radius), float(i * 31 % 360), Vector3.ONE * (2.0 + float(i % 3) * 0.25), true)

func _add_model(file_name: String, position: Vector3, yaw_degrees: float, model_scale: Vector3, with_collision: bool) -> void:
	var packed := load(ENVIRONMENT_PATH + file_name) as PackedScene
	if packed == null:
		push_error("Missing environment model: " + file_name)
		return
	var root := Node3D.new()
	root.name = file_name.get_basename()
	root.position = position
	root.rotation_degrees.y = yaw_degrees
	root.scale = model_scale
	add_child(root)
	root.add_child(packed.instantiate())
	for node: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		geometry.visibility_range_end = 105.0
		geometry.visibility_range_end_margin = 10.0
		geometry.lod_bias = 1.15
	if not with_collision:
		return
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = _collision_size(file_name)
	collision.shape = box
	collision.position.y = box.size.y * 0.5
	body.add_child(collision)
	root.add_child(body)

func _collision_size(file_name: String) -> Vector3:
	if file_name.begins_with("tree"):
		return Vector3(0.55, 2.3, 0.55)
	if file_name.begins_with("tent"):
		return Vector3(1.0, 0.95, 1.0)
	if file_name.begins_with("fence"):
		return Vector3(1.0, 1.0, 0.18)
	if file_name.begins_with("rock"):
		return Vector3(0.9, 0.7, 0.9)
	if file_name.begins_with("barrel"):
		return Vector3(0.5, 1.15, 0.5)
	if file_name.begins_with("structure"):
		return Vector3(0.96, 2.85, 0.96)
	return Vector3(0.7, 0.7, 0.7)

func _create_markers() -> void:
	var patrol_positions: Array[Vector3] = [
		Vector3(0, 0, 22), Vector3(-7, 0, 11), Vector3(8, 0, 4),
		Vector3(-7, 0, -8), Vector3(8, 0, -19), Vector3(0, 0, -28),
		Vector3(19, 0, 4), Vector3(-19, 0, 2),
	]
	for point: Vector3 in patrol_positions:
		var marker := Marker3D.new()
		marker.position = point
		marker.add_to_group("patrol_points")
		add_child(marker)
	var cover_positions: Array[Vector3] = [
		Vector3(5.5, 0, 28), Vector3(-6, 0, 24), Vector3(19, 0, -20),
		Vector3(-20, 0, -20), Vector3(5, 0, -4), Vector3(-5, 0, -4),
		Vector3(24, 0, 10), Vector3(-24, 0, -11),
	]
	for point: Vector3 in cover_positions:
		var cover := Marker3D.new()
		cover.position = point
		cover.add_to_group("cover_points")
		add_child(cover)

func _create_entrance_area() -> void:
	var area := Area3D.new()
	area.name = "VillageEntrance"
	area.position = Vector3(0, 1.5, 32)
	area.collision_layer = 0
	area.collision_mask = 2
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 3, 2.5)
	shape.shape = box
	area.add_child(shape)
	area.body_entered.connect(_on_entrance_body_entered)
	add_child(area)

func _on_entrance_body_entered(body: Node3D) -> void:
	if multiplayer.is_server() and body is PlayerController:
		MissionManager.on_player_entered_village((body as PlayerController).peer_id)

func _create_extraction_zone() -> void:
	var center := Vector3(65, 0, -58)
	MissionManager.set_extraction_zone(center, 5.0)
	var marker := Marker3D.new()
	marker.name = "ExtractionZone"
	marker.position = center
	marker.add_to_group("extraction_zone")
	add_child(marker)
	var ring := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 5.0
	cylinder.bottom_radius = 5.0
	cylinder.height = 0.06
	cylinder.radial_segments = 40
	ring.mesh = cylinder
	ring.material_override = EXTRACTION_MATERIAL
	ring.position = Vector3(0, 0.04, 0)
	marker.add_child(ring)
	var beam := MeshInstance3D.new()
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.25
	beam_mesh.bottom_radius = 1.0
	beam_mesh.height = 9.0
	beam_mesh.radial_segments = 16
	beam.mesh = beam_mesh
	beam.material_override = EXTRACTION_MATERIAL
	beam.position.y = 4.5
	marker.add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = Color(0.15, 1.0, 0.4)
	light.light_energy = 1.2
	light.omni_range = 9.0
	light.shadow_enabled = false
	light.position.y = 2.0
	marker.add_child(light)