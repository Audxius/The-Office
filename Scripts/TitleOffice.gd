extends Node3D

@onready var desktop: SubViewport = $DesktopViewport
@onready var display: MeshInstance3D = $Furniture/DeskBanks/Right/Middle/PC/Monitor/Screen
@onready var ceiling_fixtures: Node3D = $Lighting/CeilingFixtures
@onready var desk_lamp: Node3D = $Furniture/LeadDesk/WorkTable/DeskLamp


func _ready() -> void:
	var material := display.get_active_material(0).duplicate() as ShaderMaterial
	material.set_shader_parameter("desktop_texture", desktop.get_texture())
	material.set_shader_parameter("show_desktop", true)
	display.material_override = material

	for fixture in ceiling_fixtures.get_children():
		_setup_fixture(fixture)
	_setup_fixture(desk_lamp)


func _setup_fixture(fixture: Node3D) -> void:
	var glows: Array[StandardMaterial3D] = []
	for child in fixture.get_children():
		if child is MeshInstance3D:
			var surface := child.get_active_material(0) as StandardMaterial3D
			if surface and surface.emission_enabled:
				var glow := surface.duplicate() as StandardMaterial3D
				child.material_override = glow
				glows.append(glow)

	var timer := fixture.get_node("FlickerTimer") as Timer
	timer.timeout.connect(_flicker.bind(fixture, glows, timer))
	_schedule_flicker(timer)


func _schedule_flicker(timer: Timer) -> void:
	timer.start(randf_range(4.0, 10.0))


func _flicker(fixture: Node3D, glows: Array[StandardMaterial3D], timer: Timer) -> void:
	var low_level := randf_range(0.08, 0.32)
	var flicker := create_tween().set_parallel()
	for child in fixture.get_children():
		if child is Light3D:
			_dip(flicker, child, "light_energy", low_level)
	for glow in glows:
		_dip(flicker, glow, "emission_energy_multiplier", low_level)
	flicker.chain().tween_callback(_schedule_flicker.bind(timer))


func _dip(flicker: Tween, target: Object, property: NodePath, level: float) -> void:
	var full: float = target.get_indexed(property)
	var dim := full * level
	flicker.tween_property(target, property, dim, 0.065).from(full)
	flicker.tween_property(target, property, full, 0.23).from(dim).set_delay(0.18)
