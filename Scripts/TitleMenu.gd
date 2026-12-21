extends Control

const SETTINGS_PATH := "user://settings.cfg"
const LEADERBOARD_PATH := "user://leaderboard.cfg"

@export var play_scene: PackedScene
@export var music_on_icon: Texture2D
@export var music_off_icon: Texture2D

@onready var main_menu: Control = $Menu
@onready var leaderboard: Control = $Leaderboard
@onready var play_button: Button = $Menu/Actions/Play
@onready var leaderboard_button: Button = $Menu/Actions/Leaderboard
@onready var exit_button: Button = $Menu/Actions/Exit
@onready var back_button: Button = $Leaderboard/Back
@onready var music_button: Button = $Audio/MusicToggle
@onready var music: AudioStreamPlayer = $Audio/Music
@onready var scores: Tree = $Leaderboard/Scores
@onready var empty_scores: Label = $Leaderboard/Empty

var settings := ConfigFile.new()


func _ready() -> void:
	settings.load(SETTINGS_PATH)
	var muted := bool(settings.get_value("audio", "title_music_muted", false))
	music_button.set_pressed_no_signal(muted)
	music.play()
	_apply_music_state(muted)
	music_button.toggled.connect(_toggle_music)

	play_button.pressed.connect(_play)
	leaderboard_button.pressed.connect(_show_leaderboard)
	exit_button.pressed.connect(_exit)
	back_button.pressed.connect(_close_leaderboard)

	for button: Button in [play_button, leaderboard_button, exit_button, back_button, music_button]:
		button.mouse_entered.connect(button.grab_focus)
	exit_button.focus_neighbor_bottom = music_button.get_path()
	music_button.focus_neighbor_top = exit_button.get_path()
	music_button.focus_neighbor_bottom = play_button.get_path()
	play_button.focus_neighbor_top = music_button.get_path()
	play_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if Dialogue.is_open():
		return
	if leaderboard.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_leaderboard()
	elif event.is_action_pressed("action"):
		var focused := get_viewport().gui_get_focus_owner() as Button
		if focused == null or focused.disabled:
			return
		get_viewport().set_input_as_handled()
		if focused == music_button:
			music_button.button_pressed = not music_button.button_pressed
		else:
			focused.pressed.emit()


func _play() -> void:
	var error := get_tree().change_scene_to_packed(play_scene)
	if error != OK:
		push_error("Could not start the game: %s" % error_string(error))


func _exit() -> void:
	music.stop()
	# Give the audio mixer time to release the looping playback before quitting.
	await get_tree().create_timer(0.1).timeout
	get_tree().quit()


func _toggle_music(muted: bool) -> void:
	_apply_music_state(muted)
	settings.set_value("audio", "title_music_muted", muted)
	var error := settings.save(SETTINGS_PATH)
	if error != OK:
		push_warning("Could not save title music preference: %s" % error_string(error))


func _apply_music_state(muted: bool) -> void:
	music.stream_paused = muted
	music_button.icon = music_off_icon if muted else music_on_icon
	var action := "Turn music on" if muted else "Turn music off"
	music_button.tooltip_text = action
	music_button.accessibility_name = action


func _show_leaderboard() -> void:
	var saved := ConfigFile.new()
	var rankings: Array[Dictionary] = []
	if saved.load(LEADERBOARD_PATH) == OK:
		var runs: Array = saved.get_value("runs", "entries", [])
		for run: Variant in runs:
			if run is Dictionary:
				rankings.append({"days": int(run.get("days", 0)), "tasks": int(run.get("tasks", 0))})
	rankings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.days == b.days:
			return a.tasks > b.tasks
		return a.days > b.days
	)

	scores.clear()
	scores.set_column_title(0, "#")
	scores.set_column_title(1, "Days")
	scores.set_column_title(2, "Tasks")
	scores.set_column_expand(0, false)
	scores.set_column_custom_minimum_width(0, 26)
	scores.set_column_expand(1, false)
	scores.set_column_custom_minimum_width(1, 52)
	scores.set_column_expand(2, false)
	scores.set_column_custom_minimum_width(2, 52)
	scores.focus_neighbor_bottom = back_button.get_path()
	back_button.focus_neighbor_top = scores.get_path()
	var root := scores.create_item()
	for index in range(rankings.size()):
		var entry := scores.create_item(root)
		entry.set_text(0, str(index + 1))
		entry.set_text_alignment(0, HORIZONTAL_ALIGNMENT_CENTER)
		entry.set_text(1, str(rankings[index].days))
		entry.set_text(2, str(rankings[index].tasks))
		entry.set_text_alignment(2, HORIZONTAL_ALIGNMENT_RIGHT)

	scores.visible = not rankings.is_empty()
	empty_scores.visible = rankings.is_empty()
	main_menu.hide()
	leaderboard.show()
	if rankings.is_empty():
		back_button.grab_focus()
	else:
		var first_entry := root.get_first_child()
		if first_entry != null:
			first_entry.select(0)
		scores.grab_focus()


func _close_leaderboard() -> void:
	leaderboard.hide()
	main_menu.show()
	leaderboard_button.grab_focus()
