extends Node3D

@onready var grid: OfficeGrid = $Grid
@onready var player = $Grid/Actors/Player
@onready var camera_rig: Node3D = $CameraRig
@onready var department: Label = $HUD/Interface/Department/Name
@onready var talk_prompt: Control = $HUD/Interface/TalkPrompt
@onready var stress_bar: ProgressBar = $HUD/Interface/Stress/Contents/Bar
@onready var stress_label: Label = $HUD/Interface/Stress/Contents/Header/Label
@onready var stress_value: Label = $HUD/Interface/Stress/Contents/Header/Value
@onready var death_screen: Control = $HUD/Interface/DeathScreen
@onready var death_retry: Button = $HUD/Interface/DeathScreen/Center/Panel/Contents/Retry
@onready var death_menu: Button = $HUD/Interface/DeathScreen/Center/Panel/Contents/MainMenu
@onready var office_music: AudioStreamPlayer = $Audio/OfficeMusic

var floor_locations: Dictionary[Vector2i, String] = {}


func _ready() -> void:
	_register_floor_locations()
	var settings := ConfigFile.new()
	var music_muted := settings.load("user://settings.cfg") == OK and bool(settings.get_value("audio", "title_music_muted", false))
	if office_music.stream is AudioStreamOggVorbis:
		(office_music.stream as AudioStreamOggVorbis).loop = true
	office_music.play()
	office_music.stream_paused = music_muted
	player.stress_changed.connect(_on_stress_changed)
	player.player_exploded.connect(_on_player_exploded)
	death_retry.pressed.connect(_retry)
	death_menu.pressed.connect(_main_menu)
	_on_stress_changed(player.stress, player.maximum_stress)
	camera_rig.position = _camera_target()
	_update_hud()


func _process(delta: float) -> void:
	if player.stress_exploded:
		return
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
	talk_prompt.visible = not player.stress_exploded and player.talk_target() != null
	# Movement reserves the destination before the step finishes. Sample the
	# visible foot position so the label changes when the player crosses over.
	var standing_cell := grid.grid_cell(player.global_position)
	var label: String = floor_locations.get(standing_cell, "")
	department.text = label


func _on_stress_changed(value: float, maximum: float) -> void:
	stress_bar.max_value = maximum
	stress_bar.value = value
	stress_value.text = "%d%%" % roundi(value / maximum * 100.0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.96, 0.40, 0.16).lerp(Color(1.0, 0.15, 0.08), value / maximum)
	fill.corner_radius_top_left = 2
	fill.corner_radius_top_right = 2
	fill.corner_radius_bottom_left = 2
	fill.corner_radius_bottom_right = 2
	stress_bar.add_theme_stylebox_override("fill", fill)


func _on_player_exploded() -> void:
	stress_label.text = "BURNED OUT!"
	talk_prompt.hide()
	var origin := camera_rig.position
	var shake := create_tween()
	for offset: Vector3 in [Vector3(0.30, 0.0, -0.16), Vector3(-0.27, 0.0, 0.12), Vector3(0.16, 0.0, 0.05), Vector3.ZERO]:
		shake.tween_property(camera_rig, "position", origin + offset, 0.065)
	await get_tree().create_timer(1.2).timeout
	death_screen.show()
	death_retry.grab_focus()
	get_tree().paused = true


func _retry() -> void:
	get_tree().paused = false
	var error := get_tree().change_scene_to_file("res://Scenes/MainOffice.tscn")
	if error != OK:
		push_error("Could not restart the office: %s" % error_string(error))


func _main_menu() -> void:
	get_tree().paused = false
	var error := get_tree().change_scene_to_file("res://Scenes/Title.tscn")
	if error != OK:
		push_error("Could not return to the main menu: %s" % error_string(error))
