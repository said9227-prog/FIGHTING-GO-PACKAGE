class_name MissionData
extends Resource
## Immutable mission briefing data loaded by the authoritative mission manager.

@export var mission_id: StringName = &"operation_dark_village"
@export var title: String = "OPERATION: DARK VILLAGE"
@export_multiline var briefing: String = ""
@export var required_players: int = 2
@export var target_enemy_count: int = 8
@export var extraction_radius: float = 5.0
@export var revive_hold_seconds: float = 3.0
@export var bleedout_seconds: float = 60.0
@export var checkpoint_ids: PackedStringArray = PackedStringArray()
@export var objective_text: PackedStringArray = PackedStringArray()