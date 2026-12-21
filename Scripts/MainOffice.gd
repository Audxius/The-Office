extends Node3D

const UI_FONT := preload("res://Assets/Fonts/rct2.otf")

@onready var grid: OfficeGrid = $Grid
@onready var player = $Grid/Actors/Player
@onready var camera_rig: Node3D = $CameraRig
@onready var department: Label = $HUD/Interface/Department/Name
@onready var talk_prompt: Control = $HUD/Interface/TalkPrompt
@onready var prompt_text: Label = $HUD/Interface/TalkPrompt/Text
@onready var stress_bar: ProgressBar = $HUD/Interface/Stress/Contents/Bar
@onready var stress_label: Label = $HUD/Interface/Stress/Contents/Header/Label
@onready var stress_value: Label = $HUD/Interface/Stress/Contents/Header/Value
@onready var death_screen: Control = $HUD/Interface/DeathScreen
@onready var death_retry: Button = $HUD/Interface/DeathScreen/Center/Panel/Contents/Retry
@onready var death_menu: Button = $HUD/Interface/DeathScreen/Center/Panel/Contents/MainMenu
@onready var office_music: AudioStreamPlayer = $Audio/OfficeMusic

var floor_locations: Dictionary[Vector2i, String] = {}
const SHIFT_HOURS := 8.0
const SHIFT_SECONDS := 240.0 # Eight in-game hours pass during a four-minute shift.
const MIN_TASKS_PER_SHIFT := 5
const STRESS_INCREASE_PER_DAY := 0.15
const TASK_SECONDS := 32.0
const TASK_TYPES := ["Spreadsheet Audit", "Inbox Triage", "Printer Repair", "Leave Approval", "Coworker Check-In"]
const TASK_LABELS := ["Balance the ledger", "Sort urgent mail", "Clear the printer jam", "Review a leave request", "Get a coworker update"]
const TASK_LOCATIONS := ["Payroll PC", "Sales PC", "IT Printer", "Benefits PC", "Coworker"]
const COWORKER_NAMES := ["Huxley", "Nia", "Blaire", "Colin", "Rowan", "Jules", "Priya", "Mel", "Drew", "Mo", "Tess", "Nora"]
const SCORE_PATH := "user://leaderboard.cfg"
enum ConversationBattlePhase { INTRO, SELECT_MOVE, PLAYER_RESULT, OPPONENT_RESULT, WIN_RESULT }
var shift_elapsed := 0.0
var task_elapsed := 0.0
var stress_tick_elapsed := 0.0
var day_number := 1
var run_total_tasks := 0
var day_transition_active := false
var task_department := ""
var task_type := -1
var task_deck: Array[int] = []
var completed_tasks := 0
var coffee_breaks_left := 3
var finished_shift := false
var clock_label: Label
var day_label: Label
var objective_label: Label
var score_label: Label
var loop_panel: PanelContainer
var task_marker: Node3D
var task_marker_label: Label3D
var task_marker_beam: MeshInstance3D
var task_nav_arrow: Node2D
var task_cell := Vector2i.ZERO
var task_world_target: Node3D
var task_npc
var task_rng := RandomNumberGenerator.new()
var minigame_layer: CanvasLayer
var minigame_root: Control
var minigame_center: CenterContainer
var pause_layer: CanvasLayer
var pause_resume_button: Button
var minigame_active := false
var pause_menu_open := false
var minigame_title: Label
var minigame_prompt: Label
var minigame_hint: Label
var minigame_buttons: HBoxContainer
var minigame_visual_panel: PanelContainer
var minigame_visual_content: VBoxContainer
var minigame_choices: Array[Button] = []
var minigame_correct_index := -1
var minigame_sequence: Array[int] = []
var minigame_sequence_index := 0
var minigame_result_pending := false
var sequence_generation := 0
var sequence_memorize_active := false
var conversation_battle_active := false
var conversation_tension := 100.0
var conversation_round := 0
var conversation_phase := ConversationBattlePhase.INTRO
var conversation_tension_bar: ProgressBar
var conversation_stress_bar: ProgressBar
var conversation_battle_root: Control
var conversation_battle_text: Label
var conversation_battle_opponent_name: Label
var conversation_battle_opponent_sprite: TextureRect
var conversation_battle_player_sprite: TextureRect
var conversation_battle_curtain: ColorRect
var conversation_battle_intro_label: Label
var conversation_battle_moves: Array[Button] = []
var conversation_turn_busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_floor_locations()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	task_rng.randomize()
	_build_loop_hud()
	_build_minigame_ui()
	_build_pause_menu()
	_assign_task()
	var settings := ConfigFile.new()
	var music_muted := settings.load("user://settings.cfg") == OK and bool(settings.get_value("audio", "title_music_muted", false))
	if office_music.stream is AudioStreamOggVorbis:
		(office_music.stream as AudioStreamOggVorbis).loop = true
	office_music.play()
	office_music.stream_paused = music_muted
	player.stress_changed.connect(_on_stress_changed)
	player.player_exploded.connect(_on_player_exploded)
	death_retry.pressed.connect(_on_primary_screen_button)
	death_menu.pressed.connect(_main_menu)
	death_retry.focus_neighbor_bottom = death_menu.get_path()
	death_menu.focus_neighbor_top = death_retry.get_path()
	_on_stress_changed(player.stress, player.maximum_stress)
	camera_rig.position = _camera_target()
	_update_hud()


func _process(delta: float) -> void:
	if player.stress_exploded or finished_shift or get_tree().paused:
		return
	shift_elapsed += delta
	if not Dialogue.is_open():
		task_elapsed += delta
	stress_tick_elapsed += delta
	if stress_tick_elapsed >= 1.0:
		player.change_stress(0.12 * stress_tick_elapsed * _stress_multiplier())
		stress_tick_elapsed = 0.0
	if task_elapsed >= TASK_SECONDS:
		_fail_task()
	if shift_elapsed >= SHIFT_SECONDS:
		_complete_shift()
	_update_loop_hud()
	camera_rig.position = camera_rig.position.lerp(_camera_target(), 1.0 - exp(-12.0 * delta))
	_update_task_indicator()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if minigame_active and conversation_battle_active and event.is_action_pressed("action"):
		var focused_battle_button := get_viewport().gui_get_focus_owner() as Button
		if focused_battle_button != null and focused_battle_button.visible and not focused_battle_button.disabled:
			focused_battle_button.pressed.emit()
		else:
			get_viewport().set_input_as_handled()
			return
		advance_conversation_battle()
		get_viewport().set_input_as_handled()
		return
	if not minigame_active and (pause_menu_open or death_screen.visible) and (event.is_action_pressed("action") or event.is_action_pressed("ui_accept")):
		var focused := get_viewport().gui_get_focus_owner() as Button
		if focused != null and not focused.disabled:
			focused.pressed.emit()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_cancel"):
		if finished_shift or player.stress_exploded or minigame_active:
			return
		_set_pause_menu_open(not pause_menu_open)
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not sequence_memorize_active:
		return
	var pressed_input := false
	if event is InputEventKey:
		pressed_input = event.pressed and not event.echo
	elif event is InputEventJoypadButton:
		pressed_input = event.pressed
	if pressed_input:
		dismiss_sequence_prompt()
		get_viewport().set_input_as_handled()


func _build_pause_menu() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.name = "PauseMenu"
	pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_layer.layer = 20
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.025, 0.03, 0.78)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_layer.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(220, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.036, 0.077, 0.084, 0.98)
	panel_style.border_color = Color(0.48, 0.68, 0.66, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.content_margin_left = 12
	panel_style.content_margin_right = 12
	panel_style.content_margin_top = 10
	panel_style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 7)
	panel.add_child(stack)
	var title := _new_hud_label("SHIFT PAUSED", 15, Color(0.82, 0.99, 0.75, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(title)
	pause_resume_button = Button.new()
	pause_resume_button.text = "RESUME"
	pause_resume_button.pressed.connect(_set_pause_menu_open.bind(false))
	stack.add_child(pause_resume_button)
	var quit_button := Button.new()
	quit_button.text = "QUIT TO TITLE"
	quit_button.pressed.connect(_main_menu)
	stack.add_child(quit_button)
	$HUD.add_child(pause_layer)
	pause_resume_button.focus_neighbor_bottom = quit_button.get_path()
	quit_button.focus_neighbor_top = pause_resume_button.get_path()
	pause_layer.hide()


func _set_pause_menu_open(open: bool) -> void:
	if finished_shift or player.stress_exploded:
		return
	pause_menu_open = open
	pause_layer.visible = open
	get_tree().paused = open
	if open:
		pause_resume_button.grab_focus()
	else:
		get_viewport().gui_release_focus()


func _build_loop_hud() -> void:
	loop_panel = PanelContainer.new()
	loop_panel.name = "ShiftHUD"
	loop_panel.position = Vector2(11, 42)
	loop_panel.custom_minimum_size = Vector2(190, 60)
	loop_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.063, 0.112, 0.149, 0.92)
	panel_style.border_color = Color(0.48, 0.68, 0.66, 1)
	panel_style.border_width_bottom = 2
	panel_style.content_margin_left = 7
	panel_style.content_margin_right = 7
	panel_style.content_margin_top = 3
	panel_style.content_margin_bottom = 3
	loop_panel.add_theme_stylebox_override("panel", panel_style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 1)
	loop_panel.add_child(stack)
	clock_label = _new_hud_label("9:00 AM  •  8:00 WORK LEFT", 10, Color(0.93, 0.96, 0.89, 1))
	day_label = _new_hud_label("DAY 1  •  QUOTA 5", 9, Color(1.0, 0.82, 0.44, 1.0))
	objective_label = _new_hud_label("Task: ...", 10, Color(0.82, 0.99, 0.75, 1))
	score_label = _new_hud_label("Completed 0   •   Coffee 3", 9, Color(0.68, 0.75, 0.77, 1))
	var controls_label := _new_hud_label("WASD move  •  J action", 8, Color(0.53, 0.63, 0.65, 1))
	stack.add_child(clock_label)
	stack.add_child(day_label)
	stack.add_child(objective_label)
	stack.add_child(score_label)
	stack.add_child(controls_label)
	$HUD/Interface.add_child(loop_panel)
	task_nav_arrow = Node2D.new()
	task_nav_arrow.name = "TaskDirectionArrow"
	var arrow_outline := Polygon2D.new()
	arrow_outline.polygon = PackedVector2Array([Vector2(0, -19), Vector2(-15, 15), Vector2(-3, 10), Vector2(0, 13), Vector2(3, 10), Vector2(15, 15)])
	arrow_outline.color = Color(0.055, 0.065, 0.075, 1.0)
	task_nav_arrow.add_child(arrow_outline)
	var arrow_fill := Polygon2D.new()
	arrow_fill.polygon = PackedVector2Array([Vector2(0, -15), Vector2(-10, 11), Vector2(-2, 7), Vector2(0, 9), Vector2(2, 7), Vector2(10, 11)])
	arrow_fill.color = Color(1.0, 0.82, 0.12, 1.0)
	task_nav_arrow.add_child(arrow_fill)
	$HUD.add_child(task_nav_arrow)
	$HUD.move_child(task_nav_arrow, 0)
	_create_task_marker()


func _new_hud_label(caption: String, font_size: int, color: Color) -> Label:
	var result := Label.new()
	result.text = caption
	result.add_theme_font_override("font", UI_FONT)
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


func _build_minigame_ui() -> void:
	minigame_layer = CanvasLayer.new()
	minigame_layer.name = "MinigameLayer"
	minigame_layer.layer = 5
	minigame_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	minigame_root = Control.new()
	minigame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	minigame_root.process_mode = Node.PROCESS_MODE_ALWAYS
	minigame_root.mouse_filter = Control.MOUSE_FILTER_STOP
	minigame_layer.add_child(minigame_root)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.015, 0.027, 0.034, 0.86)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	minigame_root.add_child(shade)
	minigame_center = CenterContainer.new()
	minigame_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	minigame_root.add_child(minigame_center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 176)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.036, 0.077, 0.084, 0.98)
	panel_style.border_color = Color(0.28, 0.41, 0.36, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.content_margin_left = 10
	panel_style.content_margin_right = 10
	panel_style.content_margin_top = 8
	panel_style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", panel_style)
	minigame_center.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 5)
	panel.add_child(stack)
	minigame_title = _new_hud_label("OFFICE TASK", 15, Color(0.82, 0.99, 0.75, 1.0))
	minigame_prompt = _new_hud_label("", 12, Color(0.95, 0.96, 0.91, 1.0))
	minigame_prompt.custom_minimum_size = Vector2(258, 46)
	minigame_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	minigame_hint = _new_hud_label("Use A/D, then press J.", 9, Color(0.67, 0.76, 0.77, 1.0))
	stack.add_child(minigame_title)
	var task_card_row := HBoxContainer.new()
	task_card_row.add_theme_constant_override("separation", 8)
	stack.add_child(task_card_row)
	minigame_visual_panel = PanelContainer.new()
	minigame_visual_panel.custom_minimum_size = Vector2(122, 76)
	var visual_style := StyleBoxFlat.new()
	visual_style.bg_color = Color(0.075, 0.12, 0.12, 1.0)
	visual_style.border_color = Color(0.32, 0.49, 0.39, 1.0)
	visual_style.set_border_width_all(1)
	visual_style.content_margin_left = 5
	visual_style.content_margin_right = 5
	visual_style.content_margin_top = 4
	visual_style.content_margin_bottom = 4
	minigame_visual_panel.add_theme_stylebox_override("panel", visual_style)
	task_card_row.add_child(minigame_visual_panel)
	minigame_visual_content = VBoxContainer.new()
	minigame_visual_content.add_theme_constant_override("separation", 2)
	minigame_visual_panel.add_child(minigame_visual_content)
	var task_copy := VBoxContainer.new()
	task_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	task_copy.add_theme_constant_override("separation", 3)
	task_copy.add_child(minigame_prompt)
	task_copy.add_child(minigame_hint)
	task_card_row.add_child(task_copy)
	minigame_buttons = HBoxContainer.new()
	minigame_buttons.add_theme_constant_override("separation", 5)
	stack.add_child(minigame_buttons)
	for index in range(4):
		var button := Button.new()
		button.custom_minimum_size = Vector2(74, 30)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_ALL
		button.add_theme_font_size_override("font_size", 10)
		button.add_theme_font_override("font", UI_FONT)
		button.add_theme_color_override("font_color", Color(0.76, 0.83, 0.77, 1.0))
		button.add_theme_color_override("font_hover_color", Color(0.92, 1.0, 0.84, 1.0))
		button.add_theme_color_override("font_pressed_color", Color(0.92, 1.0, 0.84, 1.0))
		button.add_theme_color_override("font_focus_color", Color(0.92, 1.0, 0.84, 1.0))
		var button_idle := StyleBoxFlat.new()
		button_idle.bg_color = Color(0.034, 0.077, 0.079, 0.36)
		button_idle.border_width_bottom = 1
		button_idle.border_color = Color(0.28, 0.41, 0.36, 1.0)
		button.add_theme_stylebox_override("normal", button_idle)
		var button_focus := StyleBoxFlat.new()
		button_focus.bg_color = Color(0.18, 0.30, 0.23, 0.88)
		button_focus.border_width_left = 2
		button_focus.border_color = Color(0.76, 0.98, 0.68, 1.0)
		button.add_theme_stylebox_override("focus", button_focus)
		button.add_theme_stylebox_override("hover", button_focus)
		button.pressed.connect(_on_minigame_choice.bind(index))
		minigame_buttons.add_child(button)
		minigame_choices.append(button)
	_build_conversation_battle_ui()
	add_child(minigame_layer)
	minigame_layer.hide()


func _build_conversation_battle_ui() -> void:
	conversation_battle_root = Control.new()
	conversation_battle_root.name = "ConversationBattleScreen"
	conversation_battle_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	conversation_battle_root.mouse_filter = Control.MOUSE_FILTER_STOP
	conversation_battle_root.hide()
	minigame_root.add_child(conversation_battle_root)

	var arena := ColorRect.new()
	arena.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arena.color = Color(0.52, 0.72, 0.70, 1.0)
	conversation_battle_root.add_child(arena)
	var back_wall := ColorRect.new()
	back_wall.position = Vector2(0, 0)
	back_wall.size = Vector2(480, 111)
	back_wall.color = Color(0.57, 0.76, 0.78, 1.0)
	conversation_battle_root.add_child(back_wall)
	var floor_band := ColorRect.new()
	floor_band.position = Vector2(0, 108)
	floor_band.size = Vector2(480, 82)
	floor_band.color = Color(0.66, 0.75, 0.55, 1.0)
	conversation_battle_root.add_child(floor_band)
	var foe_platform := Polygon2D.new()
	foe_platform.polygon = _battle_oval(Vector2(366, 110), Vector2(70, 17))
	foe_platform.color = Color(0.73, 0.82, 0.65, 1.0)
	conversation_battle_root.add_child(foe_platform)
	var player_platform := Polygon2D.new()
	player_platform.polygon = _battle_oval(Vector2(116, 179), Vector2(81, 19))
	player_platform.color = Color(0.73, 0.82, 0.65, 1.0)
	conversation_battle_root.add_child(player_platform)

	var opponent_sprite := TextureRect.new()
	opponent_sprite.name = "OpponentSprite"
	opponent_sprite.position = Vector2(322, 20)
	opponent_sprite.size = Vector2(92, 92)
	opponent_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	opponent_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	conversation_battle_root.add_child(opponent_sprite)
	conversation_battle_opponent_sprite = opponent_sprite
	var player_sprite_view := TextureRect.new()
	player_sprite_view.name = "PlayerSprite"
	player_sprite_view.position = Vector2(63, 91)
	player_sprite_view.size = Vector2(103, 103)
	player_sprite_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	player_sprite_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	conversation_battle_root.add_child(player_sprite_view)
	conversation_battle_player_sprite = player_sprite_view

	var foe_status := _new_battle_status_panel(Vector2(18, 14), Vector2(218, 66))
	conversation_battle_root.add_child(foe_status)
	var foe_stack := VBoxContainer.new()
	foe_stack.add_theme_constant_override("separation", 3)
	foe_status.add_child(foe_stack)
	var foe_heading := HBoxContainer.new()
	foe_heading.add_theme_constant_override("separation", 6)
	foe_stack.add_child(foe_heading)
	conversation_battle_opponent_name = _new_hud_label("COWORKER", 10, Color(0.10, 0.14, 0.17, 1.0))
	foe_heading.add_child(conversation_battle_opponent_name)
	foe_heading.add_child(_new_hud_label("Lv.??", 9, Color(0.10, 0.14, 0.17, 1.0)))
	var tension_row := HBoxContainer.new()
	tension_row.add_theme_constant_override("separation", 5)
	foe_stack.add_child(tension_row)
	tension_row.add_child(_new_hud_label("HP", 8, Color(0.27, 0.29, 0.18, 1.0)))
	conversation_tension_bar = _new_battle_bar(Color(0.43, 0.78, 0.30, 1.0))
	conversation_tension_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tension_row.add_child(conversation_tension_bar)
	conversation_tension_bar.custom_minimum_size = Vector2(0, 10)
	conversation_tension_bar.max_value = 100.0
	conversation_tension_bar.value = 100.0

	var player_status := _new_battle_status_panel(Vector2(231, 119), Vector2(231, 62))
	conversation_battle_root.add_child(player_status)
	var player_stack := VBoxContainer.new()
	player_stack.add_theme_constant_override("separation", 3)
	player_status.add_child(player_stack)
	var player_heading := HBoxContainer.new()
	player_heading.add_theme_constant_override("separation", 6)
	player_stack.add_child(player_heading)
	player_heading.add_child(_new_hud_label("YOU", 10, Color(0.10, 0.14, 0.17, 1.0)))
	player_heading.add_child(_new_hud_label("Lv.01", 9, Color(0.10, 0.14, 0.17, 1.0)))
	var stress_row := HBoxContainer.new()
	stress_row.add_theme_constant_override("separation", 5)
	player_stack.add_child(stress_row)
	stress_row.add_child(_new_hud_label("HP", 8, Color(0.27, 0.29, 0.18, 1.0)))
	conversation_stress_bar = _new_battle_bar(Color(0.43, 0.78, 0.30, 1.0))
	conversation_stress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	conversation_stress_bar.custom_minimum_size = Vector2(0, 10)
	conversation_stress_bar.max_value = 100.0
	conversation_stress_bar.value = 100.0
	stress_row.add_child(conversation_stress_bar)
	var stress_caption := _new_hud_label("COMPOSURE", 8, Color(0.30, 0.35, 0.31, 1.0))
	player_stack.add_child(stress_caption)

	var dialogue_panel := _new_battle_status_panel(Vector2(8, 190), Vector2(247, 74))
	conversation_battle_root.add_child(dialogue_panel)
	conversation_battle_text = _new_hud_label("A coworker challenges you!", 10, Color(0.10, 0.14, 0.17, 1.0))
	conversation_battle_text.position = Vector2(11, 10)
	conversation_battle_text.size = Vector2(222, 52)
	conversation_battle_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_panel.add_child(conversation_battle_text)

	var move_panel := _new_battle_status_panel(Vector2(263, 190), Vector2(209, 74))
	conversation_battle_root.add_child(move_panel)
	var move_grid := GridContainer.new()
	move_grid.columns = 2
	move_grid.add_theme_constant_override("h_separation", 4)
	move_grid.add_theme_constant_override("v_separation", 3)
	move_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_panel.add_child(move_grid)
	var moves := ["LISTEN", "REASSURE", "BOUNDARY", "DEFLECT"]
	for index in range(moves.size()):
		var button := Button.new()
		button.text = moves[index]
		button.custom_minimum_size = Vector2(91, 27)
		button.focus_mode = Control.FOCUS_ALL
		button.add_theme_font_override("font", UI_FONT)
		button.add_theme_font_size_override("font_size", 9)
		button.add_theme_color_override("font_color", Color(0.10, 0.14, 0.17, 1.0))
		button.add_theme_color_override("font_focus_color", Color(0.05, 0.08, 0.10, 1.0))
		button.add_theme_stylebox_override("normal", _new_battle_button_style(false))
		button.add_theme_stylebox_override("focus", _new_battle_button_style(true))
		button.add_theme_stylebox_override("hover", _new_battle_button_style(true))
		button.pressed.connect(_on_minigame_choice.bind(index))
		move_grid.add_child(button)
		conversation_battle_moves.append(button)
	conversation_battle_curtain = ColorRect.new()
	conversation_battle_curtain.name = "BattleEntryCurtain"
	conversation_battle_curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	conversation_battle_curtain.color = Color(0.035, 0.06, 0.075, 1.0)
	conversation_battle_curtain.z_index = 10
	conversation_battle_root.add_child(conversation_battle_curtain)
	conversation_battle_intro_label = _new_hud_label("A COWORKER CHALLENGES YOU!", 16, Color(0.96, 0.95, 0.84, 1.0))
	conversation_battle_intro_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	conversation_battle_intro_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	conversation_battle_intro_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	conversation_battle_curtain.add_child(conversation_battle_intro_label)


func _battle_oval(center: Vector2, radii: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in range(24):
		var angle := TAU * float(index) / 24.0
		points.append(center + Vector2(cos(angle) * radii.x, sin(angle) * radii.y))
	return points


func _new_battle_status_panel(panel_position: Vector2, panel_size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = panel_position
	panel.size = panel_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.96, 0.95, 0.84, 1.0)
	style.border_color = Color(0.10, 0.14, 0.17, 1.0)
	style.set_border_width_all(3)
	style.set_corner_radius_all(7)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _new_battle_bar(fill_color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.28, 0.30, 0.23, 1.0)
	background.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _new_battle_button_style(focused: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.91, 0.91, 0.79, 1.0) if not focused else Color(0.79, 0.89, 0.70, 1.0)
	style.border_color = Color(0.18, 0.23, 0.23, 1.0)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	return style


func is_minigame_active() -> bool:
	return minigame_active


func _start_minigame() -> void:
	minigame_active = true
	get_tree().paused = true
	minigame_layer.show()
	match task_type:
		0:
			_start_spreadsheet_task()
		1:
			_start_inbox_task()
		2:
			_start_reboot_task()
		3:
			_start_policy_task()
	minigame_choices[0].grab_focus()


func _show_choices(title: String, prompt: String, options: Array[String], correct_index: int) -> void:
	minigame_title.text = title
	minigame_prompt.text = prompt
	minigame_hint.text = "Use A/D, then press J."
	minigame_correct_index = correct_index
	minigame_sequence.clear()
	for index in range(minigame_choices.size()):
		var button := minigame_choices[index]
		button.visible = index < options.size()
		button.disabled = index >= options.size()
		if index < options.size():
			button.text = options[index]
			button.focus_neighbor_left = minigame_choices[maxi(0, index - 1)].get_path()
			button.focus_neighbor_right = minigame_choices[mini(options.size() - 1, index + 1)].get_path()


func _set_task_visual(heading: String, rows: Array[String], accent := Color(0.82, 0.99, 0.75, 1.0)) -> void:
	for child: Node in minigame_visual_content.get_children():
		minigame_visual_content.remove_child(child)
		child.queue_free()
	var heading_label := _new_hud_label(heading, 9, accent)
	minigame_visual_content.add_child(heading_label)
	var visual_row := HBoxContainer.new()
	visual_row.add_theme_constant_override("separation", 4)
	var graphic := Control.new()
	graphic.custom_minimum_size = Vector2(28, 22)
	graphic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shell := ColorRect.new()
	shell.color = Color(0.18, 0.27, 0.27, 1.0) if task_type == 2 else Color(0.035, 0.07, 0.075, 1.0)
	shell.position = Vector2(2, 1)
	shell.size = Vector2(23, 15) if task_type == 2 else Vector2(24, 14)
	graphic.add_child(shell)
	var display := ColorRect.new()
	display.color = Color(0.96, 0.32, 0.20, 1.0) if task_type == 2 else accent
	display.position = Vector2(6, 5)
	display.size = Vector2(7, 3) if task_type == 2 else Vector2(15, 2)
	graphic.add_child(display)
	var tray_or_stand := ColorRect.new()
	tray_or_stand.color = Color(0.42, 0.54, 0.49, 1.0)
	tray_or_stand.position = Vector2(5, 17)
	tray_or_stand.size = Vector2(18, 3) if task_type == 2 else Vector2(14, 2)
	graphic.add_child(tray_or_stand)
	visual_row.add_child(graphic)
	var info_rows := VBoxContainer.new()
	info_rows.add_theme_constant_override("separation", 0)
	info_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	visual_row.add_child(info_rows)
	minigame_visual_content.add_child(visual_row)
	var swatches := [accent, Color(0.91, 0.68, 0.30, 1.0), Color(0.46, 0.72, 0.68, 1.0), Color(0.67, 0.72, 0.54, 1.0)]
	for index in range(rows.size()):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var marker := ColorRect.new()
		marker.color = swatches[index % swatches.size()]
		marker.custom_minimum_size = Vector2(3, 8)
		marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(marker)
		var row_label := _new_hud_label(rows[index], 8, Color(0.78, 0.86, 0.80, 1.0))
		row.add_child(row_label)
		info_rows.add_child(row)


func _start_spreadsheet_task() -> void:
	var first := task_rng.randi_range(13, 47)
	var second := task_rng.randi_range(8, 36)
	var answer := first + second
	var values: Array[int] = [answer, answer + task_rng.randi_range(2, 8), answer - task_rng.randi_range(2, 8)]
	values.shuffle()
	var options: Array[String] = []
	for value in values:
		options.append(str(value))
	_set_task_visual("Q4 LEDGER", ["Cell A   $%d" % first, "Cell B   $%d" % second, "TOTAL     ?"], Color(0.82, 0.99, 0.75, 1.0))
	_show_choices("SPREADSHEET CHECK", "Cell A + Cell B:  %d + %d = ?" % [first, second], options, values.find(answer))


func _start_inbox_task() -> void:
	minigame_title.text = "INBOX TRIAGE"
	minigame_prompt.text = "Sort these from most to least urgent."
	minigame_hint.text = "Use A/D, then press J."
	var emails: Array[String]
	var inbox_rows: Array[String]
	var priority_order: Array[int]
	match task_rng.randi_range(0, 2):
		0:
			emails = ["Newsletter", "Client locked out", "Printer on fire"]
			inbox_rows = ["DAILY NEWS", "CLIENT LOCKED OUT", "PRINTER ON FIRE"]
			priority_order = [2, 1, 0]
		1:
			emails = ["Payroll mismatch", "Lunch menu", "Door alarm"]
			inbox_rows = ["PAYROLL MISMATCH", "LUNCH MENU", "DOOR ALARM"]
			priority_order = [2, 0, 1]
		2:
			emails = ["Vendor invoice", "Data breach warning", "Team birthday"]
			inbox_rows = ["VENDOR INVOICE", "DATA BREACH", "BIRTHDAY CARD"]
			priority_order = [1, 0, 2]
	_set_task_visual("INBOX / 3 NEW", inbox_rows, Color(1.0, 0.72, 0.34, 1.0))
	minigame_correct_index = -2
	minigame_sequence = priority_order
	minigame_sequence_index = 0
	for index in range(minigame_choices.size()):
		var button := minigame_choices[index]
		button.visible = index < emails.size()
		button.disabled = false
		if index < emails.size():
			button.text = emails[index]
			button.focus_neighbor_left = minigame_choices[maxi(0, index - 1)].get_path()
			button.focus_neighbor_right = minigame_choices[mini(emails.size() - 1, index + 1)].get_path()


func _start_reboot_task() -> void:
	sequence_memorize_active = true
	minigame_title.text = "IT: REBOOT THE PRINTER"
	minigame_prompt.text = ""
	minigame_hint.text = ""
	_set_task_visual("OFFICEJET 3000", ["STATUS: PAPER JAM", "OPEN THE REAR TRAY", "CLEAR BEFORE 5 PM"], Color(1.0, 0.54, 0.35, 1.0))
	minigame_correct_index = -1
	minigame_sequence.clear()
	sequence_generation += 1
	var this_sequence := sequence_generation
	var symbols := ["W", "D", "S", "A"]
	var shown := PackedStringArray()
	for _index in range(4):
		var direction := task_rng.randi_range(0, 3)
		minigame_sequence.append(direction)
		shown.append(symbols[direction])
	minigame_prompt.text = "Memorize:  " + "   ".join(shown)
	minigame_hint.text = "Press any key to hide the sequence."
	for index in range(minigame_choices.size()):
		var button := minigame_choices[index]
		button.visible = true
		button.disabled = true
		button.text = symbols[index]
		button.focus_neighbor_left = minigame_choices[(index + 3) % 4].get_path()
		button.focus_neighbor_right = minigame_choices[(index + 1) % 4].get_path()
	minigame_sequence_index = 0
	await get_tree().create_timer(4.0, true).timeout
	if minigame_active and this_sequence == sequence_generation and sequence_memorize_active:
		dismiss_sequence_prompt()


func dismiss_sequence_prompt() -> void:
	if not sequence_memorize_active:
		return
	sequence_memorize_active = false
	minigame_prompt.text = "Repeat the four-step sequence."
	minigame_hint.text = "Use W/A/S/D, then press J."
	for button: Button in minigame_choices:
		button.disabled = false
	if not minigame_choices.is_empty():
		minigame_choices[0].grab_focus()


func _start_policy_task() -> void:
	var title := "HR: POLICY CHECK"
	var prompt := "A coworker missed a deadline. What do you do?"
	var options: Array[String] = ["Ask what blocked them", "Add 3 deadlines", "Schedule a sync"]
	var correct := 0
	var task_rows: Array[String] = ["M. SHAH  •  2 DAYS", "PTO BALANCE: 5.0", "DEADLINE: TODAY"]
	match task_rng.randi_range(0, 2):
		0:
			title = "HR: POLICY CHECK"
			prompt = "A coworker missed a deadline. What do you do?"
			options = ["Ask what blocked them", "Add 3 deadlines", "Schedule a sync"]
			task_rows = ["M. SHAH  •  2 DAYS", "PTO BALANCE: 5.0", "DEADLINE: TODAY"]
		1:
			title = "HR: TIME OFF REQUEST"
			prompt = "A teammate needs an extra day off. What's the first step?"
			options = ["Check the policy", "Deny it immediately", "Ask the whole team"]
			correct = 0
			task_rows = ["J. PARK  •  1 DAY", "COVERAGE: AVAILABLE", "REQUEST: PENDING"]
		2:
			title = "HR: TEAM CONFLICT"
			prompt = "Two coworkers disagree about a handoff. What do you do?"
			options = ["Hear both sides", "Pick your favorite", "Book a long meeting"]
			correct = 0
			task_rows = ["PROJECT ORCHID", "HANDOFF: DISPUTED", "DEADLINE: FRIDAY"]
	_show_choices(
		title,
		prompt,
		options,
		correct
	)
	_set_task_visual("PEOPLE OPS", task_rows, Color(0.82, 0.99, 0.75, 1.0))


func _on_minigame_choice(index: int) -> void:
	if not minigame_active:
		return
	if minigame_result_pending:
		_continue_minigame()
		return
	if conversation_battle_active:
		if conversation_phase == ConversationBattlePhase.SELECT_MOVE:
			_take_conversation_turn(index)
		else:
			_advance_conversation_battle()
		return
	if minigame_correct_index >= 0:
		_finish_minigame(index == minigame_correct_index)
		return
	if index != minigame_sequence[minigame_sequence_index]:
		_finish_minigame(false)
		return
	minigame_sequence_index += 1
	if minigame_sequence_index >= minigame_sequence.size():
		_finish_minigame(true)
	else:
		if minigame_correct_index == -2:
			minigame_choices[index].disabled = true
			minigame_prompt.text = "Good. Choose the next most urgent email."
			for button: Button in minigame_choices:
				if button.visible and not button.disabled:
					button.grab_focus()
		else:
			minigame_hint.text = "Correct: %d / %d" % [minigame_sequence_index, minigame_sequence.size()]


func _start_conversation_battle(npc) -> void:
	conversation_battle_active = true
	conversation_tension = 100.0
	conversation_round = 0
	conversation_turn_busy = true
	minigame_result_pending = false
	minigame_active = true
	get_tree().paused = true
	minigame_layer.show()
	minigame_center.hide()
	conversation_battle_root.show()
	conversation_battle_opponent_name.text = npc.npc_name.to_upper()
	conversation_battle_opponent_sprite.texture = npc.sprite.sprite_frames.get_frame_texture("idle down", 0)
	conversation_battle_player_sprite.texture = player.sprite.sprite_frames.get_frame_texture("idle up", 0)
	conversation_battle_text.text = "What will you say?"
	conversation_tension_bar.value = conversation_tension
	conversation_stress_bar.value = player.maximum_stress - player.stress
	conversation_battle_intro_label.text = "A WILD %s APPEARED!" % npc.npc_name.to_upper()
	conversation_battle_curtain.show()
	conversation_battle_curtain.modulate.a = 1.0
	conversation_battle_opponent_sprite.position = Vector2(480, 20)
	conversation_battle_player_sprite.position = Vector2(-110, 91)
	var moves := ["LISTEN", "REASSURE", "BOUNDARY", "DEFLECT"]
	var horizontal_neighbors := [1, 0, 3, 2]
	var vertical_neighbors := [2, 3, 0, 1]
	for index in range(conversation_battle_moves.size()):
		var button := conversation_battle_moves[index]
		button.visible = true
		button.disabled = false
		button.text = moves[index]
		button.focus_neighbor_left = conversation_battle_moves[horizontal_neighbors[index]].get_path()
		button.focus_neighbor_right = conversation_battle_moves[horizontal_neighbors[index]].get_path()
		button.focus_neighbor_top = conversation_battle_moves[vertical_neighbors[index]].get_path()
		button.focus_neighbor_bottom = conversation_battle_moves[vertical_neighbors[index]].get_path()
		button.disabled = true
	var entry := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	entry.set_parallel(true)
	entry.tween_property(conversation_battle_opponent_sprite, "position", Vector2(322, 20), 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	entry.tween_property(conversation_battle_player_sprite, "position", Vector2(63, 91), 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	entry.tween_property(conversation_battle_curtain, "modulate:a", 0.0, 0.62)
	await entry.finished
	conversation_battle_curtain.hide()
	conversation_phase = ConversationBattlePhase.INTRO
	conversation_battle_text.text = "A WILD %s APPEARED!\n\nJ: CONTINUE" % npc.npc_name.to_upper()
	conversation_turn_busy = false
	_show_conversation_battle_continue()


func _take_conversation_turn(choice: int) -> void:
	if conversation_turn_busy:
		return
	conversation_turn_busy = true
	for button: Button in conversation_battle_moves:
		button.disabled = true
	conversation_round += 1
	var tension_reduced: float = [30.0, 22.0, 40.0, 12.0][choice]
	var immediate_stress: float = [2.0, -4.0, 7.0, -3.0][choice]
	var move_names: Array[String] = ["LISTEN", "REASSURE", "BOUNDARY", "DEFLECT"]
	conversation_tension = maxf(0.0, conversation_tension - tension_reduced)
	conversation_battle_text.text = "YOU USED %s!\nCoworker tension fell by %d." % [move_names[choice], int(tension_reduced)]
	player.change_stress(immediate_stress * _stress_multiplier())
	conversation_stress_bar.value = player.maximum_stress - player.stress
	var attack_tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	attack_tween.tween_property(conversation_battle_player_sprite, "position", Vector2(87, 81), 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	attack_tween.tween_property(conversation_battle_player_sprite, "position", Vector2(63, 91), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await _animate_battle_hit(conversation_battle_opponent_sprite, Vector2(-8, 0), conversation_tension_bar, conversation_tension)
	if player.stress_exploded:
		conversation_battle_active = false
		conversation_turn_busy = false
		_continue_minigame()
		return
	conversation_phase = ConversationBattlePhase.PLAYER_RESULT
	conversation_turn_busy = false
	_show_conversation_battle_continue()


func _advance_conversation_battle() -> void:
	if conversation_turn_busy:
		return
	match conversation_phase:
		ConversationBattlePhase.INTRO:
			conversation_phase = ConversationBattlePhase.SELECT_MOVE
			conversation_battle_text.text = "What will you say?"
			_show_conversation_battle_moves()
		ConversationBattlePhase.PLAYER_RESULT:
			if conversation_tension <= 0.0:
				conversation_phase = ConversationBattlePhase.WIN_RESULT
				conversation_battle_text.text = "%s is no longer tense!\n\nJ: CONTINUE" % conversation_battle_opponent_name.text.capitalize()
				_show_conversation_battle_continue()
			else:
				_start_conversation_counterattack()
		ConversationBattlePhase.OPPONENT_RESULT:
			conversation_phase = ConversationBattlePhase.SELECT_MOVE
			conversation_battle_text.text = "What will you say next?"
			_show_conversation_battle_moves()
		ConversationBattlePhase.WIN_RESULT:
			_complete_conversation_battle()
			minigame_result_pending = true
			conversation_battle_text.text = "CHECK-IN COMPLETE!\n\nJ: CONTINUE"
			_show_conversation_battle_continue()


func advance_conversation_battle() -> void:
	if not conversation_battle_active or conversation_turn_busy:
		return
	if conversation_phase == ConversationBattlePhase.SELECT_MOVE:
		var focused := get_viewport().gui_get_focus_owner() as Button
		var choice := conversation_battle_moves.find(focused)
		_take_conversation_turn(maxi(choice, 0))
	else:
		_advance_conversation_battle()


func _start_conversation_counterattack() -> void:
	conversation_turn_busy = true
	var counter_stress := (2.0 + conversation_round) * _stress_multiplier()
	conversation_battle_text.text = "%s USED URGENT FOLLOW-UP!\nYour composure fell by %d." % [conversation_battle_opponent_name.text.to_upper(), int(counter_stress)]
	await _animate_battle_lunge(conversation_battle_opponent_sprite, Vector2(-22, 18))
	await _animate_battle_hit(conversation_battle_player_sprite, Vector2(8, 0), conversation_stress_bar, player.maximum_stress - player.stress - counter_stress)
	player.change_stress(counter_stress)
	if player.stress_exploded:
		conversation_battle_active = false
		conversation_turn_busy = false
		_continue_minigame()
		return
	conversation_stress_bar.value = player.maximum_stress - player.stress
	conversation_phase = ConversationBattlePhase.OPPONENT_RESULT
	conversation_turn_busy = false
	_show_conversation_battle_continue()


func _show_conversation_battle_continue() -> void:
	for index in range(conversation_battle_moves.size()):
		var button := conversation_battle_moves[index]
		button.visible = index == 0
		button.disabled = index != 0
		button.text = "CONTINUE" if index == 0 else ""
	if not conversation_battle_moves.is_empty():
		conversation_battle_moves[0].disabled = false
		conversation_battle_moves[0].grab_focus()


func _show_conversation_battle_moves() -> void:
	var moves: Array[String] = ["LISTEN", "REASSURE", "BOUNDARY", "DEFLECT"]
	for index in range(conversation_battle_moves.size()):
		var button := conversation_battle_moves[index]
		button.visible = true
		button.disabled = false
		button.text = moves[index]
	conversation_battle_moves[0].grab_focus()


func _animate_battle_lunge(actor: TextureRect, offset: Vector2) -> void:
	var starting_position := actor.position
	var tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(actor, "position", starting_position + offset, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(actor, "position", starting_position, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(0.34, true).timeout


func _animate_battle_hit(actor: TextureRect, shake: Vector2, bar: ProgressBar, target_value: float) -> void:
	var starting_position := actor.position
	var tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(actor, "modulate", Color(1.0, 0.42, 0.37, 1.0), 0.08)
	tween.parallel().tween_property(actor, "position", starting_position + shake, 0.06)
	tween.parallel().tween_property(bar, "value", clampf(target_value, bar.min_value, bar.max_value), 0.28)
	tween.tween_property(actor, "modulate", Color.WHITE, 0.08)
	tween.parallel().tween_property(actor, "position", starting_position, 0.08)
	await get_tree().create_timer(0.45, true).timeout


func _complete_conversation_battle() -> void:
	conversation_battle_active = false
	completed_tasks += 1
	run_total_tasks += 1
	player.change_stress(3.0 * _stress_multiplier())
	_assign_task()
	_update_loop_hud()
	_update_hud()


func _finish_minigame(won: bool) -> void:
	minigame_result_pending = true
	if won:
		completed_tasks += 1
		run_total_tasks += 1
		player.change_stress(5.0 * _stress_multiplier())
		minigame_title.text = "TASK COMPLETE"
		minigame_prompt.text = "Done. The result has been forwarded to everyone."
	else:
		player.change_stress(12.0 * _stress_multiplier())
		minigame_title.text = "TASK FAILED"
		minigame_prompt.text = "A tiny mistake has generated a follow-up meeting."
	if player.stress_exploded:
		_continue_minigame()
		return
	_assign_task()
	_update_loop_hud()
	minigame_hint.text = "Press J to continue."
	for index in range(minigame_choices.size()):
		minigame_choices[index].visible = index == 0
		minigame_choices[index].disabled = index != 0
	minigame_choices[0].text = "CONTINUE"
	minigame_choices[0].grab_focus()


func _continue_minigame() -> void:
	minigame_result_pending = false
	minigame_active = false
	sequence_memorize_active = false
	conversation_battle_active = false
	conversation_battle_root.hide()
	minigame_center.show()
	minigame_layer.hide()
	get_tree().paused = false
	_update_hud()
	_update_task_indicator()


func _assign_task() -> void:
	if task_deck.is_empty():
		task_deck = [0, 1, 2, 3, 4]
		task_deck.shuffle()
		if task_deck.size() > 1 and task_deck[0] == task_type:
			var swap := task_deck[0]
			task_deck[0] = task_deck[1]
			task_deck[1] = swap
	task_type = task_deck.pop_front()
	task_npc = null
	task_world_target = null
	task_department = ["Accounting", "Sales", "IT", "Human Resources", "Coworker"][task_type]
	if task_type == 0:
		task_world_target = $Set/Departments/Accounting/PayrollDesk/Visuals/Screen
		task_cell = grid.grid_cell(task_world_target.global_position)
	elif task_type == 1:
		task_world_target = $Set/Departments/Sales/Outbound/Visuals/Screen
		task_cell = grid.grid_cell(task_world_target.global_position)
	elif task_type == 2:
		task_world_target = $Set/Departments/IT/RepairBench/Visuals/OfficePrinter
		task_cell = grid.grid_cell(task_world_target.global_position)
	elif task_type == 3:
		task_world_target = $Set/Departments/HumanResources/BenefitsDesk/Visuals/Screen
		task_cell = grid.grid_cell(task_world_target.global_position)
	else:
		var coworker_name: String = COWORKER_NAMES[task_rng.randi_range(0, COWORKER_NAMES.size() - 1)]
		task_npc = $Grid/Actors.get_node(coworker_name)
		task_cell = task_npc.cell
	task_elapsed = 0.0
	_update_task_marker()
	_update_loop_hud()
	_update_task_indicator()


func _create_task_marker() -> void:
	task_marker = Node3D.new()
	task_marker.name = "ActiveTaskMarker"
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.30
	ring_mesh.outer_radius = 0.43
	ring.mesh = ring_mesh
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.68, 0.12, 0.95)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.40, 0.04, 1.0)
	glow.emission_energy_multiplier = 1.7
	ring.material_override = glow
	ring.position.y = 0.055
	task_marker.add_child(ring)
	task_marker_beam = MeshInstance3D.new()
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.035
	beam_mesh.bottom_radius = 0.12
	beam_mesh.height = 1.15
	task_marker_beam.mesh = beam_mesh
	task_marker_beam.position.y = 0.62
	task_marker_beam.material_override = glow
	task_marker.add_child(task_marker_beam)
	task_marker_label = Label3D.new()
	task_marker_label.text = "!"
	task_marker_label.font_size = 56
	task_marker_label.pixel_size = 0.012
	task_marker_label.modulate = Color(1.0, 0.86, 0.35, 1.0)
	task_marker_label.outline_size = 8
	task_marker_label.outline_modulate = Color(0.12, 0.08, 0.03, 1.0)
	task_marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	task_marker_label.position.y = 1.5
	task_marker.add_child(task_marker_label)
	add_child(task_marker)
	_update_task_marker()


func _update_task_marker() -> void:
	if not is_instance_valid(task_marker):
		return
	if is_instance_valid(task_npc):
		task_marker.global_position = Vector3(task_npc.global_position.x, 0.0, task_npc.global_position.z)
	elif is_instance_valid(task_world_target):
		task_marker.global_position = Vector3(task_world_target.global_position.x, 0.0, task_world_target.global_position.z)
	else:
		task_marker.global_position = grid.world_position(task_cell)


func _update_task_indicator() -> void:
	if not is_instance_valid(task_nav_arrow) or task_type < 0:
		return
	var camera: Camera3D = camera_rig.get_node("Camera")
	var target_world: Vector3 = task_npc.global_position + Vector3(0, 1.15, 0) if is_instance_valid(task_npc) else task_world_target.global_position
	var player_screen := camera.unproject_position(player.global_position + Vector3(0, 1.15, 0))
	var screen_direction := camera.unproject_position(target_world) - player_screen
	# Keep the marker just above the character and orient it toward the active task.
	task_nav_arrow.position = player_screen - Vector2(0.0, 31.0)
	var found_target: bool = player.talk_target() == task_npc if is_instance_valid(task_npc) else _is_at_task_station(player.cell)
	task_nav_arrow.visible = not minigame_active and not found_target
	if screen_direction.length_squared() > 0.001:
		task_nav_arrow.rotation = screen_direction.angle() + PI * 0.5
	_update_task_marker()


func _update_loop_hud() -> void:
	if not is_instance_valid(clock_label):
		return
	var total_minutes := 9 * 60 + int(shift_elapsed / SHIFT_SECONDS * SHIFT_HOURS * 60.0)
	var hour := int(total_minutes / 60)
	var minute := total_minutes % 60
	var display_hour := hour % 12
	if display_hour == 0:
		display_hour = 12
	var work_minutes_left := maxi(0, int(ceil((1.0 - shift_elapsed / SHIFT_SECONDS) * SHIFT_HOURS * 60.0)))
	clock_label.text = "%d:%02d %s  •  %d:%02d WORK LEFT" % [display_hour, minute, "AM" if hour < 12 else "PM", int(work_minutes_left / 60), work_minutes_left % 60]
	day_label.text = "DAY %d  •  QUOTA %d" % [day_number, _tasks_required_today()]
	var seconds_left := maxi(0, int(ceil(TASK_SECONDS - task_elapsed)))
	var destination: String = task_npc.npc_name if is_instance_valid(task_npc) else TASK_LOCATIONS[task_type]
	objective_label.text = "%s: %s  •  %ds" % [destination, TASK_LABELS[task_type], seconds_left]
	score_label.text = "Tasks %d/%d   •   Coffee %d" % [completed_tasks, _tasks_required_today(), coffee_breaks_left]


func _tasks_required_today() -> int:
	return MIN_TASKS_PER_SHIFT + day_number - 1


func _stress_multiplier() -> float:
	return 1.0 + (day_number - 1) * STRESS_INCREASE_PER_DAY



func _is_at_task_station(cell: Vector2i) -> bool:
	if task_type == 4:
		return false
	return Vector2(cell - task_cell).length() <= 2.5


func try_use_action(actor: OfficeActor3D) -> bool:
	if finished_shift or player.stress_exploded or Dialogue.is_open():
		return true
	var cell: Vector2i = actor.cell
	var location: String = floor_locations.get(cell, "")
	if location == "Break Room" and coffee_breaks_left > 0:
		coffee_breaks_left -= 1
		player.change_stress(-22.0)
		_update_loop_hud()
		return true
	if _is_at_task_station(cell):
		_start_minigame()
		return true
	return false


func try_task_dialogue(target: Node3D, from: Vector2i) -> bool:
	if task_type != 4 or target != task_npc or Dialogue.is_open():
		return false
	task_npc.turn_toward(from - task_npc.cell)
	_start_conversation_battle(task_npc)
	return true


func _fail_task() -> void:
	player.change_stress(14.0 * _stress_multiplier())
	_assign_task()


func _complete_shift() -> void:
	task_nav_arrow.hide()
	task_marker.hide()
	loop_panel.hide()
	if completed_tasks < _tasks_required_today():
		_end_run("fired")
		return
	day_transition_active = true
	$HUD/Interface/DeathScreen/Center/Panel/Contents/Title.text = "DAY %d COMPLETE" % day_number
	$HUD/Interface/DeathScreen/Center/Panel/Contents/Message.text = "Quota met: %d/%d tasks. The next day brings more work and more pressure." % [completed_tasks, _tasks_required_today()]
	death_retry.text = "START DAY %d" % (day_number + 1)
	death_screen.show()
	death_retry.grab_focus()
	get_tree().paused = true


func _start_next_day() -> void:
	day_transition_active = false
	day_number += 1
	shift_elapsed = 0.0
	task_elapsed = 0.0
	stress_tick_elapsed = 0.0
	completed_tasks = 0
	coffee_breaks_left = 3
	player.change_stress(-player.stress)
	death_screen.hide()
	loop_panel.show()
	get_tree().paused = false
	_assign_task()
	_update_loop_hud()
	_update_hud()


func _end_run(reason: String) -> void:
	if finished_shift:
		return
	finished_shift = true
	day_transition_active = false
	task_nav_arrow.hide()
	task_marker.hide()
	loop_panel.hide()
	_save_run_record()
	$HUD/Interface/DeathScreen/Center/Panel/Contents/Title.text = "YOU'RE FIRED" if reason == "fired" else "BURNED OUT!"
	$HUD/Interface/DeathScreen/Center/Panel/Contents/Message.text = "Reached day %d  •  %d total tasks completed" % [day_number, run_total_tasks]
	death_retry.text = "NEW RUN"
	death_screen.show()
	death_retry.grab_focus()
	get_tree().paused = true


func _save_run_record() -> void:
	var saved := ConfigFile.new()
	if saved.load(SCORE_PATH) != OK:
		saved = ConfigFile.new()
	var runs: Array = saved.get_value("runs", "entries", [])
	runs.append({"days": day_number, "tasks": run_total_tasks})
	saved.set_value("runs", "entries", runs)
	if saved.save(SCORE_PATH) != OK:
		push_error("Could not save leaderboard run.")


func _on_primary_screen_button() -> void:
	if day_transition_active:
		_start_next_day()
	else:
		_retry()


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
	var target: Node3D = player.talk_target()
	var location: String = floor_locations.get(player.cell, "")
	var coworker_task_ready: bool = task_type == 4 and target == task_npc
	var station_task_ready: bool = task_type != 4 and _is_at_task_station(player.cell)
	talk_prompt.visible = not player.stress_exploded and not finished_shift and (target != null or station_task_ready or (location == "Break Room" and coffee_breaks_left > 0))
	if coworker_task_ready:
		prompt_text.text = "J  Check In"
	elif station_task_ready:
		prompt_text.text = "J  Use Printer" if task_type == 2 else "J  Use PC"
	elif location == "Break Room" and coffee_breaks_left > 0:
		prompt_text.text = "J  Coffee"
	else:
		prompt_text.text = "J  Talk"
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
	task_nav_arrow.hide()
	task_marker.hide()
	var origin := camera_rig.position
	var shake := create_tween()
	for offset: Vector3 in [Vector3(0.30, 0.0, -0.16), Vector3(-0.27, 0.0, 0.12), Vector3(0.16, 0.0, 0.05), Vector3.ZERO]:
		shake.tween_property(camera_rig, "position", origin + offset, 0.065)
	await get_tree().create_timer(1.2).timeout
	_end_run("burnout")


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
