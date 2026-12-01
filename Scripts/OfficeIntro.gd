extends Node3D

@export var next_scene: PackedScene
@export var speaker_name := "Regional Manager"
@export_multiline var pages: Array[String] = [
	"Hello! Welcome to the world of working in an office.",
	"Here, you'll become a wage slave. In exchange, we'll suck out every ounce of joy you have left.",
	"Some employees survive on coffee. Others survive by looking busy whenever a manager walks past.",
	"If I catch you staring at a spreadsheet, I'll assume you're working. That's how I got promoted.",
	"Every Friday we have Casual Friday. You can wear jeans while we talk about why morale is down.",
	"Your objective is simple: make it to five without saying what you're thinking.",
	"If you make it, congratulations! That means we can trust you with more work tomorrow.",
	"Any questions? Great. I've already marked this training as complete.",
]

@onready var camera: Camera3D = $CameraRig/Camera
@onready var manager: Sprite3D = $ManagerReveal/Portrait
@onready var rows: Node3D = $Lighting/Rows
@onready var workstation_rows: Node3D = $Room/Workstations
@onready var manager_pc: Node3D = $ManagerReveal/Desk/PC
@onready var row_audio: AudioStreamPlayer = $Audio/RowCue
@onready var reveal_audio: AudioStreamPlayer = $Audio/SpotlightCue
@onready var fade: ColorRect = $Overlay/Fade


func _ready() -> void:
	_aim_camera(0.0)
	for row in workstation_rows.get_children():
		for station in row.get_children():
			_set_pc_power(station.get_node("PC"), false)
	_set_pc_power(manager_pc, false)

	var reveal := create_tween()
	reveal.tween_interval(0.75)
	reveal.tween_property(fade, "color:a", 0.0, 0.65)
	for row in rows.get_children():
		reveal.tween_interval(1.05)
		reveal.tween_callback(_light_row.bind(row))
	reveal.tween_interval(1.15)
	reveal.tween_callback(_reveal_manager)
	reveal.tween_interval(1.65)
	reveal.tween_callback(_start_dialogue)

	var dolly := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	dolly.tween_interval(1.4)
	dolly.tween_method(_aim_camera, 0.0, 1.0, 5.25)


func _aim_camera(progress: float) -> void:
	camera.position = Vector3(0, lerpf(2.0, 1.65, progress), lerpf(10.5, 3.6, progress))
	camera.look_at(Vector3(0, lerpf(2.05, 1.82, progress), -3.0))


func _switch_on(row: Node3D) -> void:
	for fixture in row.get_children():
		fixture.get_node("Lit").show()
		fixture.get_node("Light").show()


func _light_row(row: Node3D) -> void:
	_switch_on(row)
	for station in workstation_rows.get_node(NodePath(row.name)).get_children():
		_set_pc_power(station.get_node("PC"), true)
	row_audio.pitch_scale = 1.08 - 0.05 * row.get_index()
	row_audio.play()


func _reveal_manager() -> void:
	_switch_on($Lighting/Spotlight)
	_set_pc_power(manager_pc, true)
	reveal_audio.play()
	manager.modulate = Color.WHITE


func _set_pc_power(pc: Node3D, enabled: bool) -> void:
	pc.get_node("Monitor/Screen").visible = enabled
	pc.get_node("Monitor/ScreenGlow").visible = enabled


func _start_dialogue() -> void:
	if pages.is_empty():
		_leave()
		return
	Dialogue.finished.connect(_leave, CONNECT_ONE_SHOT)
	Dialogue.talk(speaker_name, pages)


func _leave() -> void:
	var transition := create_tween()
	transition.tween_property(fade, "color:a", 1.0, 0.35)
	await transition.finished
	if next_scene:
		var result := get_tree().change_scene_to_packed(next_scene)
		if result == OK:
			return
		push_error("Could not open the scene after the office intro: %s" % error_string(result))
	else:
		push_error("Assign the scene to open after the office intro.")
	fade.color.a = 0.0
