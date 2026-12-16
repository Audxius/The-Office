extends Node3D

@onready var grid: OfficeGrid = $Grid
@onready var player = $Grid/Actors/Player
@onready var camera_rig: Node3D = $CameraRig
@onready var department: Label = $HUD/Interface/Department/Name
@onready var talk_prompt: Control = $HUD/Interface/TalkPrompt

var floor_locations: Dictionary[Vector2i, String] = {}


func _ready() -> void:
	_register_floor_locations()
	camera_rig.position = _camera_target()
	_update_hud()


func _process(delta: float) -> void:
	camera_rig.position = camera_rig.position.lerp(_camera_target(), 1.0 - exp(-12.0 * delta))
	_update_hud()


func _register_floor_locations() -> void:
	for floor_mesh: MeshInstance3D in $Set/Floors.get_children():
		var label: String = floor_mesh.get_meta("location", "")
		var quad := floor_mesh.mesh as QuadMesh
		if label.is_empty() or quad == null:
			continue
		# Each floor piece spans whole tiles. Derive the label from the same
		# mesh that the player sees, including the floor inside each doorway.
		var size := Vector2i(quad.size.round())
		var half := Vector2(size - Vector2i.ONE) * 0.5
		var first := grid.grid_cell(floor_mesh.global_position - Vector3(half.x, 0, half.y))
		var cells := Rect2i(first, size).intersection(grid.bounds)
		for z in range(cells.position.y, cells.end.y):
			for x in range(cells.position.x, cells.end.x):
				floor_locations[Vector2i(x, z)] = label


func _camera_target() -> Vector3:
	var location: Vector3 = player.global_position
	return Vector3(
		clampf(location.x, grid.bounds.position.x + 7.0, grid.bounds.end.x - 8.0),
		0.0,
		clampf(location.z - 0.9, grid.bounds.position.y + 4.45, grid.bounds.end.y - 4.6)
	)


func _update_hud() -> void:
	talk_prompt.visible = player.talk_target() != null
	# Movement reserves the destination before the step finishes. Sample the
	# visible foot position so the label changes when the player crosses over.
	var standing_cell := grid.grid_cell(player.global_position)
	var label: String = floor_locations.get(standing_cell, "")
	department.text = label
