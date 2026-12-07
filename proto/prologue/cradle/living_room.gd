extends Node3D

## The scene host supplies ambient light; the ward owns only its inlays and lamps.
@export var powered := true:
	set(value):
		powered = value
		if is_node_ready():
			_apply_power()

@onready var veins := $Stonework/Veins as MeshInstance3D
@onready var faint_circuit := $Stonework/FaintCircuit as MeshInstance3D
var filament := StandardMaterial3D.new()
var inlay := StandardMaterial3D.new()


func _ready() -> void:
	inlay.roughness = 0.44
	inlay.emission = Color("78c9ed")
	inlay.emission_energy_multiplier = 0.85
	veins.material_override = inlay
	filament.albedo_color = Color("5b7876")
	filament.emission = Color("6fafa9")
	filament.emission_energy_multiplier = 0.34
	faint_circuit.material_override = filament
	_apply_power()


func _apply_power() -> void:
	inlay.albedo_color = Color("78c4db") if powered else Color("546b73")
	inlay.emission_enabled = powered
	filament.emission_enabled = powered
	$WardLight.visible = powered
