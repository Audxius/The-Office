extends SceneTree

func _init() -> void:
	call_deferred("_run_smoke")

func _run_smoke() -> void:
	var office = load("res://Scenes/MainOffice.tscn").instantiate()
	root.add_child(office)
	await process_frame
	print("READY")
	await office._start_conversation_battle(office.get_node("Grid/Actors/Huxley"))
	print("ENTRY DONE ", office.conversation_phase)
	office.advance_conversation_battle()
	office._take_conversation_turn(1)
	await create_timer(0.7, true).timeout
	print("PLAYER RESULT ", office.conversation_phase, " BUSY ", office.conversation_turn_busy, " DISABLED ", office.conversation_battle_moves[0].disabled)
	office.advance_conversation_battle()
	await create_timer(0.8, true).timeout
	print("OPP RESULT ", office.conversation_phase, " BUSY ", office.conversation_turn_busy, " DISABLED ", office.conversation_battle_moves[0].disabled)
	quit()
