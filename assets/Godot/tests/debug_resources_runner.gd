extends Node
func _ready():
 var r=load("res://resources/weapons/assault_rifle.tres")
 print("before inst=", r.get_script_instance(), " is=", r is WeaponData, " id=", r.get("weapon_id"))
 var s=load("res://scripts/weapon_data.gd")
 r.set_script(s)
 print("after set inst=", r.get_script_instance(), " is=", r is WeaponData, " id=", r.get("weapon_id"))
 print("props now=", r.get_property_list().size())
 var r2=Resource.new()
 r2.set_script(s)
 print("new resource inst=",r2.get_script_instance()," is=",r2 is WeaponData," id=",r2.get("weapon_id"))
 r2.set("weapon_id",&"test")
 print("r2 id=",r2.get("weapon_id"))
 get_tree().quit()
