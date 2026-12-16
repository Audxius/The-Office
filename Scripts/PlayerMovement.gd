extends CharacterBody2D
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@export var speed = 0.185
const tile_size: Vector2 = Vector2(32,32)
var sprite_node_pos_tween: Tween
var idle_anim = "idle down"
@onready var sprite_offset = sprite.position
@onready var facing_ray: RayCast2D = $down

func _ready() -> void:
	sprite.speed_scale = 1.0
	sprite.play("idle down")

func _physics_process(_delta):
	if Dialogue.is_open() or (sprite_node_pos_tween and sprite_node_pos_tween.is_running()):
		return

	if Input.is_action_pressed("up"):
		facing_ray = $up
		idle_anim = "idle up"
		if _can_move($up):
			_move(Vector2(0,-1))
			sprite.play("walk up")
			return
	elif Input.is_action_pressed("down"):
		facing_ray = $down
		idle_anim = "idle down"
		if _can_move($down):
			_move(Vector2(0,1))
			sprite.play("walk down")
			return
	elif Input.is_action_pressed("left"):
		facing_ray = $left
		idle_anim = "idle side"
		sprite.flip_h = true
		if _can_move($left):
			_move(Vector2(-1,0))
			sprite.play("walk side")
			return
	elif Input.is_action_pressed("right"):
		facing_ray = $right
		idle_anim = "idle side"
		sprite.flip_h = false
		if _can_move($right):
			_move(Vector2(1,0))
			sprite.play("walk side")
			return

	sprite.speed_scale = 1.0
	sprite.play(idle_anim)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("action") and !Dialogue.is_open():
		var target = facing_ray.get_collider()
		if target and target.has_method("interact"):
			get_viewport().set_input_as_handled()
			sprite.play(idle_anim)
			target.interact(self)

# Re-check the ray right now, so we see an NPC that just stepped into that tile
func _can_move(ray: RayCast2D):
	ray.force_raycast_update()
	return !ray.is_colliding()

func _move(dir: Vector2):
	global_position += dir * tile_size
	sprite.position -= dir * tile_size
	sprite.speed_scale = 1.2 / (11.0 * speed)

	if sprite_node_pos_tween:
		sprite_node_pos_tween.kill()
	sprite_node_pos_tween = create_tween()
	sprite_node_pos_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	sprite_node_pos_tween.tween_property(sprite, "position", sprite_offset, speed).set_trans(Tween.TRANS_LINEAR)
