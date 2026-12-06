class_name EnemyData
extends Resource
## Host-side AI tuning resource. No client is authoritative for these values.

@export var enemy_id: StringName = &"militia"
@export var display_name: String = "Hostile"
@export var max_health: float = 100.0
@export var walk_speed: float = 1.7
@export var chase_speed: float = 3.5
@export var detection_range: float = 24.0
@export var detection_angle_degrees: float = 115.0
@export var hearing_range: float = 16.0
@export var attack_range: float = 19.0
@export var preferred_range: float = 11.0
@export var attack_damage: float = 9.0
@export var attack_interval: float = 0.85
@export var attack_spread_degrees: float = 4.0
@export var investigate_seconds: float = 5.0
@export var search_seconds: float = 8.0
@export var cover_health_ratio: float = 0.35
@export var reaction_seconds: float = 0.35