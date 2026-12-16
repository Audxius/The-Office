extends OfficeActor3D


func _physics_process(_delta: float) -> void:
	if grid == null or stepping:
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
	if grid == null or stepping or Dialogue.is_open():
		return null
	var target := grid.actor_at(cell + facing)
	if is_instance_valid(target) and target.has_method("can_talk") and target.can_talk():
		return target
	return null


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("action"):
		return
	var target := talk_target()
	if target:
		get_viewport().set_input_as_handled()
		target.interact(cell)
