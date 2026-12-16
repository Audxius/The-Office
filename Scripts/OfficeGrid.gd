class_name OfficeGrid
extends Node3D

const ACTOR_CLEARANCE := Vector3(0.45, 0.0, 0.45)

@export var bounds := Rect2i(0, 0, 31, 21)
@export var geometry: Node3D

var navigation := AStarGrid2D.new()
var occupants: Dictionary[Vector2i, Node3D] = {}


func _ready() -> void:
	navigation.region = bounds
	navigation.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	navigation.update()
	for collider in geometry.find_children("*", "CollisionShape3D", true, false):
		_block_shape(collider as CollisionShape3D)
	for actor in $Actors.get_children():
		actor.attach_to_grid(self)


func _block_shape(collider: CollisionShape3D) -> void:
	var box := collider.shape as BoxShape3D
	if box == null or collider.disabled:
		return
	var pose := global_transform.affine_inverse() * collider.global_transform
	var half := box.size * 0.5
	var extent := pose.basis.x.abs() * half.x + pose.basis.y.abs() * half.y + pose.basis.z.abs() * half.z
	extent += ACTOR_CLEARANCE
	var first := Vector2i(ceili(pose.origin.x - extent.x + 0.001), ceili(pose.origin.z - extent.z + 0.001))
	var last := Vector2i(floori(pose.origin.x + extent.x - 0.001), floori(pose.origin.z + extent.z - 0.001))
	var footprint := Rect2i(first, last - first + Vector2i.ONE).intersection(bounds)
	if footprint.has_area():
		navigation.fill_solid_region(footprint)


func grid_cell(world_position: Vector3) -> Vector2i:
	var local := to_local(world_position)
	return Vector2i(roundi(local.x), roundi(local.z))


func world_position(cell: Vector2i) -> Vector3:
	return to_global(Vector3(cell.x, 0.0, cell.y))


func actor_at(cell: Vector2i) -> Node3D:
	return occupants.get(cell)


func reserve(cell: Vector2i, actor: Node3D) -> bool:
	if not bounds.has_point(cell) or navigation.is_point_solid(cell) or occupants.has(cell):
		return false
	occupants[cell] = actor
	return true


func release(cell: Vector2i, actor: Node3D) -> void:
	if actor_at(cell) == actor:
		occupants.erase(cell)


func route(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	if not bounds.has_point(to) or navigation.is_point_solid(to):
		return []
	var temporary_blocks: Array[Vector2i] = []
	for cell in occupants:
		if cell != from:
			temporary_blocks.append(cell)
			navigation.set_point_solid(cell, true)
	var path := navigation.get_id_path(from, to, true)
	for cell in temporary_blocks:
		navigation.set_point_solid(cell, false)
	return path
