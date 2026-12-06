class_name WeaponData
extends Resource
## Data-driven weapon configuration. Instances are stored in resources/weapons.

@export var weapon_id: StringName = &""
@export var display_name: String = "Weapon"
@export_enum("Rifle", "Pistol", "Sniper") var slot: int = 0
@export var model_path: String = ""
@export var fire_sound_path: String = ""
@export var damage: float = 25.0
@export var headshot_multiplier: float = 2.0
@export var rounds_per_minute: float = 600.0
@export var automatic: bool = true
@export var magazine_size: int = 30
@export var starting_reserve: int = 120
@export var reload_seconds: float = 2.1
@export var range_meters: float = 120.0
@export var spread_degrees: float = 1.2
@export var recoil_pitch: float = 0.7
@export var recoil_yaw: float = 0.25
@export var pellets: int = 1
@export var muzzle_energy: float = 1.0

func seconds_between_shots() -> float:
	return 60.0 / maxf(rounds_per_minute, 1.0)