class_name OfficeActor3D
extends Node3D

@export_range(0.06, 0.5) var step_seconds := 0.185
@export var character_frames: SpriteFrames

@onready var sprite: AnimatedSprite3D = $Sprite

var grid: OfficeGrid
var cell: Vector2i
var facing := Vector2i.DOWN
var stepping := false
var previous_cell: Vector2i


func attach_to_grid(board: OfficeGrid) -> void:
	var spawn := board.grid_cell(global_position)
	if not board.reserve(spawn, self):
		push_error("%s cannot spawn on office cell %s" % [name, spawn])
		return
	grid = board
	cell = spawn
	previous_cell = spawn
	global_position = grid.world_position(cell)
	if character_frames != null:
		sprite.sprite_frames = character_frames
	_play_facing(false)


func _exit_tree() -> void:
	if is_instance_valid(grid):
		grid.release(previous_cell, self)
		grid.release(cell, self)


func try_step(direction: Vector2i) -> bool:
	if grid == null or stepping or absi(direction.x) + absi(direction.y) != 1:
		return false
	facing = direction
	var destination := cell + direction
	if not grid.reserve(destination, self):
		_play_facing(false)
		return false

	previous_cell = cell
	cell = destination
	stepping = true
	_play_facing(true)
	_on_step_started()
	# Keep both tiles reserved while the sprite crosses between them.
	var step := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	step.tween_property(self, "global_position", grid.world_position(cell), step_seconds)
	step.tween_callback(_finish_step)
	return true


func _on_step_started() -> void:
	pass


func turn_toward(direction: Vector2i) -> void:
	if direction == Vector2i.ZERO:
		return
	facing = Vector2i(signi(direction.x), 0) if absi(direction.x) > absi(direction.y) else Vector2i(0, signi(direction.y))
	_play_facing(false)


func _finish_step() -> void:
	grid.release(previous_cell, self)
	previous_cell = cell
	stepping = false


func _play_facing(walking: bool) -> void:
	sprite.speed_scale = 1.2 / (11.0 * step_seconds) if walking else 1.0
	sprite.flip_h = facing.x < 0
	# Keep the atlas frames centered above the same foot position in every direction.
	var anchor := sprite.offset
	anchor.x = 3.0 if facing.y < 0 or sprite.flip_h else -3.0
	sprite.offset = anchor
	if facing.x != 0:
		sprite.play(&"walk side" if walking else &"idle side")
	elif facing.y < 0:
		sprite.play(&"walk up" if walking else &"idle up")
	else:
		sprite.play(&"walk down" if walking else &"idle down")
