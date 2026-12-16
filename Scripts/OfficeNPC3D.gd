extends OfficeActor3D

enum RoutePattern { LOOP, PING_PONG, SHUFFLE }

@export var npc_name := "Coworker"
@export_multiline var lines: Array[String] = ["Hello!"]
@export var route_pattern := RoutePattern.LOOP
@export var waypoints: Array[Vector2i] = []
@export var waypoint_pauses: PackedFloat32Array = PackedFloat32Array()
@export var start_delay := 0.5

var waypoint_index := 0
var route_direction := 1
var wait_time := 0.0


func _ready() -> void:
	wait_time = start_delay


func _physics_process(delta: float) -> void:
	if grid == null or stepping:
		return
	if Dialogue.is_open() or waypoints.is_empty():
		_play_facing(false)
		return
	wait_time -= delta
	if wait_time > 0.0:
		_play_facing(false)
		return

	var destination := waypoints[waypoint_index]
	if cell == destination:
		wait_time = waypoint_pauses[waypoint_index] if waypoint_index < waypoint_pauses.size() else 0.8
		_advance_waypoint()
		_play_facing(false)
		return

	var path := grid.route(cell, destination)
	if path.size() < 2 or not try_step(path[1] - cell):
		wait_time = 0.26
		_play_facing(false)


func _advance_waypoint() -> void:
	if waypoints.size() < 2:
		return
	match route_pattern:
		RoutePattern.LOOP:
			waypoint_index = (waypoint_index + 1) % waypoints.size()
		RoutePattern.PING_PONG:
			if waypoint_index + route_direction < 0 or waypoint_index + route_direction >= waypoints.size():
				route_direction *= -1
			waypoint_index += route_direction
		RoutePattern.SHUFFLE:
			var offset := randi_range(1, waypoints.size() - 1)
			waypoint_index = (waypoint_index + offset) % waypoints.size()


func can_talk() -> bool:
	return grid != null and not stepping and not lines.is_empty()


func interact(from: Vector2i) -> void:
	turn_toward(from - cell)
	Dialogue.talk(npc_name, lines)
