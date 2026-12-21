extends OfficeActor3D

const FOOTSTEP_SOUNDS: Array[AudioStream] = [
	preload("res://Assets/SFX/footstep_concrete_000.ogg"),
	preload("res://Assets/SFX/footstep_concrete_001.ogg"),
	preload("res://Assets/SFX/footstep_concrete_002.ogg"),
]

signal stress_changed(value: float, maximum: float)
signal player_exploded

@export_range(1.0, 1000.0, 1.0) var maximum_stress := 100.0
@export_range(1.0, 100.0, 1.0) var stress_per_debug_press := 10.0

var stress := 0.0
var stress_exploded := false
var footstep_variant_index := 0

@onready var footstep_player: AudioStreamPlayer = $FootstepPlayer


func _on_step_started() -> void:
	footstep_player.stream = FOOTSTEP_SOUNDS[footstep_variant_index]
	footstep_player.play()
	footstep_variant_index = (footstep_variant_index + 1) % FOOTSTEP_SOUNDS.size()


func _physics_process(_delta: float) -> void:
	if stress_exploded or grid == null or stepping:
		return
	var game := get_tree().current_scene
	if is_instance_valid(game) and game.has_method("is_minigame_active") and game.is_minigame_active():
		_play_facing(false)
		return
	if get_tree().paused:
		_play_facing(false)
		return
	if Dialogue.is_open():
		_play_facing(false)
		return

	if Input.is_action_pressed("up") or Input.is_action_pressed("ui_up"):
		try_step(Vector2i.UP)
	elif Input.is_action_pressed("down") or Input.is_action_pressed("ui_down"):
		try_step(Vector2i.DOWN)
	elif Input.is_action_pressed("left") or Input.is_action_pressed("ui_left"):
		try_step(Vector2i.LEFT)
	elif Input.is_action_pressed("right") or Input.is_action_pressed("ui_right"):
		try_step(Vector2i.RIGHT)
	else:
		_play_facing(false)


func talk_target() -> Node3D:
	if stress_exploded or grid == null or stepping or Dialogue.is_open():
		return null
	var target := grid.actor_at(cell + facing)
	if is_instance_valid(target) and target.has_method("can_talk") and target.can_talk():
		return target
	return null


func _unhandled_input(event: InputEvent) -> void:
	var game := get_tree().current_scene
	if is_instance_valid(game) and game.has_method("is_minigame_active") and game.is_minigame_active():
		if event is InputEventKey and event.pressed and not event.echo:
			if event.physical_keycode == KEY_A or event.physical_keycode == KEY_D:
				var focused := get_viewport().gui_get_focus_owner() as Button
				if focused != null:
					var direction := Vector2.LEFT if event.physical_keycode == KEY_A else Vector2.RIGHT
					var neighbor_path := focused.get_focus_neighbor(SIDE_LEFT if direction == Vector2.LEFT else SIDE_RIGHT)
					var neighbor := focused.get_node_or_null(neighbor_path) as Button if not neighbor_path.is_empty() else null
					if neighbor != null and neighbor.visible and not neighbor.disabled:
						neighbor.grab_focus()
				get_viewport().set_input_as_handled()
				return
		if event.is_action_pressed("action"):
			var focused := get_viewport().gui_get_focus_owner() as Button
			if focused != null and not focused.disabled:
				get_viewport().set_input_as_handled()
				focused.pressed.emit()
			elif is_instance_valid(game) and game.has_method("advance_conversation_battle"):
				get_viewport().set_input_as_handled()
				game.advance_conversation_battle()
		return
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		var add_stress := key.keycode == KEY_KP_ADD or key.unicode == 43 or (key.keycode == KEY_EQUAL and key.shift_pressed)
		var reduce_stress := key.keycode == KEY_KP_SUBTRACT or key.keycode == KEY_MINUS or key.unicode == 45
		if add_stress:
			change_stress(stress_per_debug_press)
			get_viewport().set_input_as_handled()
			return
		if reduce_stress:
			change_stress(-stress_per_debug_press)
			get_viewport().set_input_as_handled()
			return
	if not event.is_action_pressed("action"):
		return
	if Dialogue.is_open():
		return
	var target := talk_target()
	if target and is_instance_valid(game) and game.has_method("try_task_dialogue") and game.try_task_dialogue(target, cell):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(game) and game.has_method("try_use_action") and game.try_use_action(self):
		get_viewport().set_input_as_handled()
		return
	if target:
		get_viewport().set_input_as_handled()
		target.interact(cell)


func change_stress(amount: float) -> void:
	if stress_exploded:
		return
	stress = clampf(stress + amount, 0.0, maximum_stress)
	stress_changed.emit(stress, maximum_stress)
	if stress >= maximum_stress:
		_explode()


func _explode() -> void:
	if stress_exploded:
		return
	stress_exploded = true
	if Dialogue.is_open():
		Dialogue.hide_textbox()
	sprite.hide()
	if is_instance_valid(grid):
		grid.release(previous_cell, self)
		grid.release(cell, self)
	_spawn_explosion()
	player_exploded.emit()


func _spawn_explosion() -> void:
	var burst := CPUParticles3D.new()
	burst.name = "StressExplosion"
	burst.amount = 64
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.lifetime = 1.15
	burst.emitting = true
	burst.global_position = global_position + Vector3(0.0, 0.65, 0.0)
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 0.36
	burst.direction = Vector3(0.0, 0.3, 0.0)
	burst.spread = 180.0
	burst.initial_velocity_min = 3.5
	burst.initial_velocity_max = 7.5
	burst.gravity = Vector3(0.0, -2.0, 0.0)
	burst.scale_amount_min = 0.10
	burst.scale_amount_max = 0.24
	var colors := Gradient.new()
	colors.offsets = PackedFloat32Array([0.0, 0.35, 0.72, 1.0])
	colors.colors = PackedColorArray([Color(1.0, 0.94, 0.35), Color(1.0, 0.42, 0.08), Color(0.94, 0.12, 0.22), Color(0.5, 0.12, 0.58, 0.0)])
	burst.color_ramp = colors
	var shard := SphereMesh.new()
	shard.radius = 0.14
	shard.height = 0.28
	var shard_material := StandardMaterial3D.new()
	shard_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shard_material.vertex_color_use_as_albedo = true
	shard_material.albedo_color = Color.WHITE
	shard.material = shard_material
	burst.mesh = shard
	var scene := get_tree().current_scene
	scene.add_child(burst)
	burst.global_position = global_position + Vector3(0.0, 0.72, 0.0)
	get_tree().create_timer(1.4).timeout.connect(burst.queue_free)
	_spawn_blast_ring(scene)
	_spawn_flash(scene)
	_spawn_kaboom_text(scene)
	_play_explosion_sound(scene)


func _spawn_blast_ring(scene: Node) -> void:
	var ring := MeshInstance3D.new()
	ring.name = "StressBlastRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.055
	torus.outer_radius = 0.13
	ring.mesh = torus
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.77, 0.18, 0.9)
	ring.material_override = material
	scene.add_child(ring)
	ring.global_position = global_position + Vector3(0.0, 0.18, 0.0)
	var tween := ring.create_tween().set_parallel(true)
	tween.tween_property(ring, "scale", Vector3(5.5, 5.5, 5.5), 0.55)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.55)
	tween.chain().tween_callback(ring.queue_free)


func _spawn_flash(scene: Node) -> void:
	var flash := OmniLight3D.new()
	flash.name = "StressExplosionFlash"
	flash.light_color = Color(1.0, 0.36, 0.08, 1.0)
	flash.light_energy = 5.0
	flash.omni_range = 4.5
	scene.add_child(flash)
	flash.global_position = global_position + Vector3(0.0, 0.65, 0.0)
	var tween := flash.create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.32)
	tween.tween_callback(flash.queue_free)


func _spawn_kaboom_text(scene: Node) -> void:
	var caption := Label3D.new()
	caption.name = "StressExplosionCaption"
	caption.text = "KABOOM!"
	caption.font_size = 64
	caption.pixel_size = 0.006
	caption.modulate = Color(1.0, 0.88, 0.28, 1.0)
	caption.outline_size = 12
	caption.outline_modulate = Color(0.18, 0.08, 0.12, 1.0)
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	scene.add_child(caption)
	caption.global_position = global_position + Vector3(0.0, 1.25, 0.0)
	var tween := caption.create_tween().set_parallel(true)
	tween.tween_property(caption, "position:y", caption.position.y + 0.8, 0.9)
	tween.tween_property(caption, "modulate:a", 0.0, 0.9)
	tween.chain().tween_callback(caption.queue_free)


func _play_explosion_sound(scene: Node) -> void:
	var player_audio := AudioStreamPlayer.new()
	player_audio.process_mode = Node.PROCESS_MODE_ALWAYS
	player_audio.stream = load("res://Assets/SFX/stress_explosion.wav")
	player_audio.volume_db = -3.0
	scene.add_child(player_audio)
	player_audio.play()
	player_audio.finished.connect(player_audio.queue_free)
