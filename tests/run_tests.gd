extends SceneTree
## The tests of Co-op 07: godot --headless --path . -s res://tests/run_tests.gd [-- --only=part_of_a_test_name]
##
## Every test starts its peers in this one process. Each peer is the main scene of a step in a SubViewport of its own (its own World3D)
## with a SceneMultiplayer of its own (SceneTree.set_multiplayer on the peer's path), and the peers talk over ENet on localhost, as separate
## windows do; a client with the box "Bad connection" ticked talks through its own lag (lag.gd). The keys are one Input for the whole process:
## one press of the key reaches every player's game in the same physics tick, so two players sell in the same moment.
##
## Everything runs at 60 frames a second of the wall clock (Engine.max_fps), one physics tick a frame as in a game, and every number the video
## says is logged as a MEASURED line (series rule 36). Waits are in seconds of the wall clock: ENet and the lag run on it.

const STEPS := ["step_00_start", "step_01_a_dark_facility", "step_02_everybody_sees_it", "step_03_where_they_look", "step_04_the_battery", "step_05_stamina"]
const STEP_1 := "step_01_a_dark_facility"
const STEP_2 := "step_02_everybody_sees_it"
const STEP_3 := "step_03_where_they_look"
const STEP_4 := "step_04_the_battery"
const STEP_5 := "step_05_stamina"
const SHIP := Vector3(0.0, 0.0, 10.0) ## The middle of the ship, and the terminal at its south wall.
const TERMINAL := Vector3(0.0, 0.0, 14.45)
const WAIT_SECONDS := 25.0 ## How long a test waits for the network before it fails: on the bad connection a join takes up to ten seconds when its first packets are lost.
const ROOMS := 12
const PER_ROOM := 2
const ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "interact", "drop", "next_slot", "previous_slot", "flashlight", "sprint"]

var failures := 0
var _peers: Array[Dictionary] = [] ## {viewport, main, path}
var _log := ErrorLog.new() ## Every error and warning the engine prints while a test runs.


## The engine's errors and warnings, kept in a list: a test that passes while the engine prints an error did not pass.
class ErrorLog extends Logger:
	var _mutex := Mutex.new()
	var _lines: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_mutex.lock()
		_lines.append("%s: %s (%s, %s:%d)" % ["warning" if error_type == ERROR_TYPE_WARNING else "error", rationale if not rationale.is_empty() else code, function, file.get_file(), line])
		_mutex.unlock()

	## The lines since the last call.
	func taken() -> Array[String]:
		_mutex.lock()
		var out := _lines.duplicate()
		_lines.clear()
		_mutex.unlock()
		return out


func _initialize() -> void:
	OS.add_logger(_log)
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	var only := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	var tests: Array[Callable] = [
		test_every_step_loads,
		test_step_1_only_the_ship_has_light,
		test_step_1_nobody_else_sees_my_light,
		test_step_2_six_players_see_six_lights,
		test_step_2_a_late_joiner_sees_the_lights,
		test_step_2_the_others_see_the_light_level,
		test_step_3_every_beam_points_where_its_owner_looks,
		test_step_4_the_battery_is_the_same_in_every_game,
		test_step_4_the_ship_charges,
		test_step_4_a_late_joiner_reads_every_battery,
		test_step_5_walk_sprint_and_out_of_breath,
		test_step_5_the_answers_cost_no_stamina,
		test_step_5_a_late_joiner_reads_the_stamina,
		test_step_5_the_run_goes_on_as_before,
		test_step_5_six_players_at_random,
	]
	var ran := 0
	for test: Callable in tests:
		if not only.is_empty() and not String(test.get_method()).contains(only):
			continue
		ran += 1
		await test.call()
		engine_is_quiet(String(test.get_method()))
	print("TESTS %s: %d failures in %d tests" % ["PASS" if failures == 0 and ran > 0 else "FAIL", failures, ran])
	quit(1 if failures > 0 or ran == 0 else 0)


## Called at the end of a test: the engine printed no error and no warning while it ran.
func engine_is_quiet(test: String) -> void:
	var lines := _log.taken()
	check(lines.is_empty(), "%s: the engine printed no error and no warning%s" % [test, "" if lines.is_empty() else " (%d: %s)" % [lines.size(), lines[0]]])


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		failures += 1
		printerr("  FAIL ", what)


# ---------------------------------------------------------------- peers in one process

func start_peers(step: String, count: int) -> Array[Dictionary]:
	var scene: PackedScene = load("res://steps/%s/main.tscn" % step)
	for i: int in count:
		var viewport := SubViewport.new()
		viewport.name = "Peer%d" % (i + 1)
		viewport.own_world_3d = true
		viewport.size = Vector2i(320, 180)
		root.add_child(viewport)
		var main := scene.instantiate()
		var path := NodePath("%s/%s" % [viewport.get_path(), main.name])
		set_multiplayer(SceneMultiplayer.new(), path)
		viewport.add_child(main)
		_peers.append({viewport = viewport, main = main, path = path})
	await process_frame
	return _peers.duplicate()


## Leaves the network and frees the scene of every peer in the same frame, clients first, so no body runs a tick without its peer.
func stop_peers() -> void:
	_peers.reverse()
	for peer: Dictionary in _peers:
		var main: Node = peer.main
		main.multiplayer.multiplayer_peer = null
		(peer.viewport as Node).free()
		set_multiplayer(null, peer.path)
	_peers.clear()
	for action: String in ACTIONS:
		Input.action_release(action)
	await process_frame


## A closed window: the game's peer goes and its scene is freed in the same frame, as the end of a process does.
func close_window(peer: Dictionary) -> void:
	(peer.main as Node).multiplayer.multiplayer_peer = null
	(peer.viewport as Node).free()
	set_multiplayer(null, peer.path)
	_peers.erase(peer)
	await process_frame


func wait_for(done: Callable, seconds := WAIT_SECONDS) -> bool:
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < seconds * 1000.0:
		if done.call():
			return true
		await process_frame
	return bool(done.call())


## Waits the given seconds of the wall clock, frame by frame.
func pause(seconds: float) -> void:
	await wait_for(func() -> bool: return false, seconds)


func frames(count: int) -> void:
	for i: int in count:
		await physics_frame


func main_of(peer: Dictionary) -> Node:
	return peer.main as Node


func lobby_of(peer: Dictionary) -> Dictionary:
	return main_of(peer).get("lobby") as Dictionary


func names_of(peer: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in lobby_of(peer).values():
		out.append(String(entry.name))
	return out


func status_of(peer: Dictionary) -> String:
	return (main_of(peer).get("status") as Label).text


func set_name_of(peer: Dictionary, text: String) -> void:
	(main_of(peer).get("player_name") as LineEdit).text = text


func body(peer: Dictionary, id: int) -> CharacterBody3D:
	return main_of(peer).get_node_or_null("Players/%d" % id) as CharacterBody3D


func bodies(peer: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for child: Node in main_of(peer).get_node("Players").get_children():
		if not child.is_queued_for_deletion():
			names.append(String(child.name))
	names.sort()
	return names


func peer_id(peer: Dictionary) -> int:
	return main_of(peer).multiplayer.get_unique_id()


func press(peer: Dictionary, button_path: String) -> void:
	((main_of(peer).get_node(button_path)) as Button).pressed.emit()


## The host takes the first peer, the others join one after the other, each with the name given, as people press the buttons; the peers listed in
## `bad` tick the box "Bad connection" first. Waits until every peer in the lobby holds the same list.
func fill_lobby(peers: Array[Dictionary], names: Array[String], bad: Array[int] = []) -> bool:
	set_name_of(peers[0], names[0])
	main_of(peers[0]).call("host")
	for i: int in range(1, names.size()):
		set_name_of(peers[i], names[i])
		var box := main_of(peers[i]).get_node_or_null("UI/Menu/Box/BadConnection") as CheckBox
		if box != null:
			box.button_pressed = i in bad
		main_of(peers[i]).call("join")
		if not await wait_for(func() -> bool: return lobby_of(peers[0]).size() == i + 1):
			return false
	return await wait_for(func() -> bool:
		for i: int in names.size():
			if lobby_of(peers[i]).size() != names.size():
				return false
		return true)


## Lobby, every flag up, Start: waits until every game holds a body for every player.
func start_the_run(peers: Array[Dictionary], names: Array[String], bad: Array[int] = []) -> bool:
	if not await fill_lobby(peers, names, bad):
		return false
	for i: int in range(1, names.size()):
		press(peers[i], "UI/Lobby/Box/Ready")
	var start := main_of(peers[0]).get("start_button") as Button
	if not await wait_for(func() -> bool: return not start.disabled):
		return false
	press(peers[0], "UI/Lobby/Box/Start")
	return await wait_for(func() -> bool:
		for i: int in names.size():
			if bodies(peers[i]).size() != names.size():
				return false
		return true)



# ---------------------------------------------------------------- the facility and the bodies

func facility_of(peer: Dictionary) -> Node3D:
	return main_of(peer).get("facility") as Node3D


func layout_of(peer: Dictionary) -> RefCounted:
	return facility_of(peer).get("layout") as RefCounted


func doors_of(peer: Dictionary) -> Array:
	return facility_of(peer).get("doors") as Array


func door_state(peer: Dictionary, index: int) -> int:
	return int((doors_of(peer)[index] as Node).get("opened_from"))


func hinge_angle(peer: Dictionary, index: int) -> float:
	return ((doors_of(peer)[index] as Node).get_node("Hinge") as Node3D).rotation.y


## The first door that has the start room (cell 0, 0) on one of its two sides.
func door_of_the_start_room(peer: Dictionary) -> int:
	var connections: Array = layout_of(peer).get("doors")
	for index: int in connections.size():
		if connections[index][0] == Vector2i.ZERO or connections[index][1] == Vector2i.ZERO:
			return index
	return -1


## A point on the floor `distance` metres in front of the door, on its +Z side (side 1) or on its -Z side (side -1).
func in_front_of(peer: Dictionary, index: int, side: int, distance: float) -> Vector3:
	var door := doors_of(peer)[index] as Node3D
	return door.global_position + door.global_basis.z * side * distance


## Every body is put at the spot in every game, facing `yaw`: on the host, which moves it from step 3 on, and in every copy.
func place(peers: Array[Dictionary], id: int, spot: Vector3, yaw: float) -> void:
	for peer: Dictionary in peers:
		var each := body(peer, id)
		each.global_position = spot
		each.rotation.y = yaw
		each.velocity = Vector3.ZERO
		if each.get("snapshots") != null:
			(each.get("snapshots") as Array).clear()


# ---------------------------------------------------------------- the scrap

func pieces(peer: Dictionary) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child: Node in main_of(peer).get_node("Scrap").get_children():
		if not child.is_queued_for_deletion():
			out.append(child as Node3D)
	return out


func piece(peer: Dictionary, name: String) -> Node3D:
	return main_of(peer).get_node_or_null("Scrap/" + name) as Node3D


func holder(peer: Dictionary, name: String) -> int:
	return int(piece(peer, name).get("holder"))


func inventory(peer: Dictionary, id: int) -> Node:
	return body(peer, id).get_node("Inventory")


func own_inventory(peer: Dictionary) -> Node:
	return inventory(peer, peer_id(peer))


func prompt(peer: Dictionary) -> String:
	return (own_inventory(peer).get_node("Prompt") as Label).text


## The players who hold the piece in their own game: what each of them sees in the hand.
func owners(peers: Array[Dictionary], name: String) -> Array[int]:
	var out: Array[int] = []
	for peer: Dictionary in peers:
		if holder(peer, name) == peer_id(peer):
			out.append(peer_id(peer))
	return out


## What one game knows about every piece, as one text: two games agree when the texts are equal.
func known(peer: Dictionary) -> String:
	var lines := PackedStringArray()
	for each: Node3D in pieces(peer):
		var on_the_floor := int(each.get("holder")) == 0
		var spot := each.get("spot") as Transform3D
		lines.append("%s %d $%s %s" % [each.name, int(each.get("kind")), each.get("value"), "floor %.3v" % spot.origin if on_the_floor
				else "holder %d slot %d" % [int(each.get("holder")), int(each.get("slot")) if each.get("slot") != null else 0]])
	lines.sort()
	return "\n".join(lines)


func all_agree(peers: Array[Dictionary]) -> bool:
	for peer: Dictionary in peers:
		if known(peer) != known(peers[0]):
			return false
	return true


## Every piece is there once in every game, and no two pieces share a slot of one player.
func nothing_twice_nothing_lost(peers: Array[Dictionary], count := ROOMS * PER_ROOM) -> bool:
	for peer: Dictionary in peers:
		if pieces(peer).size() != count:
			return false
		var taken := {}
		for each: Node3D in pieces(peer):
			var id := int(each.get("holder"))
			if id == 0:
				continue
			var key := "%d/%d" % [id, int(each.get("slot")) if each.get("slot") != null else 0]
			if taken.has(key) or body(peer, id) == null:
				return false
			taken[key] = true
	return true


## The piece lies at the spot in every game.
func put_piece(peers: Array[Dictionary], name: String, spot: Vector3) -> void:
	for peer: Dictionary in peers:
		piece(peer, name).set("holder", 0)
		piece(peer, name).set("spot", Transform3D(Basis.IDENTITY, spot))


## The player stands `distance` metres from the spot, in the direction `angle`, and looks at it.
func stand_and_look(peers: Array[Dictionary], peer: Dictionary, spot: Vector3, angle: float, distance := 1.4) -> void:
	var id := peer_id(peer)
	place(peers, id, spot + Vector3(sin(angle), 0.0, cos(angle)) * distance, angle)
	(body(peer, id).get_node("Head") as Node3D).rotation.x = -atan2(1.4, distance)


## Every player looks at the piece in its own game.
func all_look_at(players: Array[Dictionary], name: String) -> bool:
	return players.all(func(peer: Dictionary) -> bool:
		var seen := own_inventory(peer).get("looked_at") as Node
		return seen != null and seen.name == name)


## A key, pressed and let go again: every game reads it in the same physics tick. With `who`, only that player's game reads it.
func tap(action: String, who: Array[Dictionary] = []) -> void:
	var off: Array[Node] = []
	for peer: Dictionary in _peers:
		if not who.is_empty() and not who.any(func(one: Dictionary) -> bool: return one.main == peer.main):
			for id: String in bodies(peer):
				if id.to_int() == peer_id(peer):
					off.append(own_inventory(peer))
					if lamp(peer, id.to_int()) != null:
						off.append(lamp(peer, id.to_int()))
	for each: Node in off:
		each.set_physics_process(false)
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)
	await frames(1)
	for each: Node in off:
		if is_instance_valid(each):
			each.set_physics_process(true)


## Mia hosts, the others join and the run starts. Everyone stands around the middle of the first room and looks at the piece Scrap0 there.
func circle(step: String, names: Array[String], bad: Array[int] = []) -> Array[Dictionary]:
	var peers := await start_peers(step, names.size())
	check(await start_the_run(peers, names, bad), "%s: %d players are in the run%s" % [step, names.size(),
			", %d on the bad connection" % bad.size() if not bad.is_empty() else ""])
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM)),
			"every game has the %d pieces" % (ROOMS * PER_ROOM))
	await gather(peers)
	return peers


## Everyone stands around the piece in the middle of the first room, and every other piece of that room is out of the way.
func gather(peers: Array[Dictionary], name := "Scrap0") -> void:
	put_piece(peers, name, Vector3.ZERO)
	for i: int in peers.size():
		stand_and_look(peers, peers[i], Vector3.ZERO, i * TAU / peers.size())
	await pause(0.7) # until no answer of the host from before is on its way: it would move the own body back
	check(await wait_for(func() -> bool: return all_look_at(peers, name)), "everyone looks at %s" % name)


## True when the sound of the piece ("TakeSound" or "DropSound") plays in every one of the games within a second and a half.
func heard(peers: Array[Dictionary], name: String, sound: String) -> bool:
	var silent := peers.duplicate()
	return await wait_for(func() -> bool:
		for peer: Dictionary in silent.duplicate():
			if (piece(peer, name).get_node(sound) as AudioStreamPlayer3D).playing:
				silent.erase(peer)
		return silent.is_empty(), 1.5)


func any_sound(peer: Dictionary) -> bool:
	return pieces(peer).any(func(each: Node3D) -> bool:
		return (each.get_node("TakeSound") as AudioStreamPlayer3D).playing or (each.get_node("DropSound") as AudioStreamPlayer3D).playing)


func name_of(peer: Dictionary) -> String:
	return String(body(peer, peer_id(peer)).get("tag_text"))


# ---------------------------------------------------------------- the tests


# ---------------------------------------------------------------- the ship and the run

func run_of(peer: Dictionary) -> Node:
	return main_of(peer).get_node_or_null("Run")


func money_of(peer: Dictionary) -> int:
	return int((run_of(peer) if run_of(peer) != null else main_of(peer).get_node("Ship/Terminal")).get("money"))


## What the window reads in one of the boxes on top.
func reads(peer: Dictionary, box: String) -> String:
	return (main_of(peer).get_node("UI/Run/Boxes/%s/Number" % box) as Label).text


func card_of(peer: Dictionary) -> Control:
	return main_of(peer).get_node("UI/Card") as Control


func card_title_of(peer: Dictionary) -> String:
	return (card_of(peer).get_node("Box/Title") as Label).text


func is_on_board(spot: Vector3) -> bool:
	return absf(spot.x - SHIP.x) < 5.0 and absf(spot.z - SHIP.z) < 5.0


func value_of(peer: Dictionary, names: Array[String]) -> int:
	var total := 0
	for name: String in names:
		total += int(piece(peer, name).get("value"))
	return total


func everyone(peers: Array[Dictionary], what: Callable, seconds := WAIT_SECONDS) -> bool:
	return await wait_for(func() -> bool: return peers.all(what), seconds)


## The run with these players, every game with every piece.
func crew(step: String, names: Array[String], bad: Array[int] = [], day_seconds := 600.0) -> Array[Dictionary]:
	var peers := await start_peers(step, names.size())
	if run_of(peers[0]) != null and run_of(peers[0]).get("day_seconds") != null:
		run_of(peers[0]).set("day_seconds", day_seconds)
	check(await start_the_run(peers, names, bad), "%s: %d players are in the run%s" % [step, names.size(), ", %d on the bad connection" % bad.size() if not bad.is_empty() else ""])
	check(await everyone(peers, func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM), "every game has the %d pieces" % (ROOMS * PER_ROOM))
	return peers


## The first pieces that still lie outside go on the floor of the ship, in two rows. Returns their names.
func bring_on_board(peers: Array[Dictionary], count: int) -> Array[String]:
	var names: Array[String] = []
	for each: Node3D in pieces(peers[0]):
		if names.size() < count and int(each.get("holder")) == 0 and not is_on_board((each.get("spot") as Transform3D).origin):
			put_piece(peers, each.name, SHIP + Vector3(-3.6 + (names.size() % 6) * 0.6, 0.0, -2.0 + floori(names.size() / 6.0) * 0.8))
			names.append(String(each.name))
	return names


## The players stand in an arc in front of the terminal and look at it.
func go_to_the_terminal(peers: Array[Dictionary], players: Array[Dictionary]) -> void:
	for i: int in players.size():
		stand_and_look(peers, players[i], TERMINAL, PI + (i - (players.size() - 1) / 2.0) * 0.48, 1.9)
		(body(players[i], peer_id(players[i])).get_node("Head") as Node3D).rotation.x = -0.3
	await pause(0.7) # until no answer of the host from before is on its way: it would move the own body back
	check(await everyone(players, func(peer: Dictionary) -> bool: return own_inventory(peer).get("terminal") != null), "%d players look at the terminal" % players.size())


func end_the_day(peers: Array[Dictionary]) -> void:
	var run := run_of(peers[0])
	run.set("time_left", 0.001)
	await wait_for(func() -> bool: return float(run.get("time_left")) > 0.001 or run.get("over") == true)


func same_facility(peers: Array[Dictionary]) -> bool:
	return peers.all(func(peer: Dictionary) -> bool: return door_names(peer) == door_names(peers[0]) and facility_of(peer).get("layout_seed") == facility_of(peers[0]).get("layout_seed"))


func door_names(peer: Dictionary) -> String:
	return " ".join(doors_of(peer).map(func(door: Node) -> String: return String(door.name)))


func join_late(peers: Array[Dictionary], name: String, bad: bool) -> bool:
	var late: Dictionary = peers[-1]
	set_name_of(late, name)
	(main_of(late).get_node("UI/Menu/Box/BadConnection") as CheckBox).button_pressed = bad
	main_of(late).call("join")
	return await everyone(peers, func(peer: Dictionary) -> bool: return bodies(peer).size() == peers.size())


# ---------------------------------------------------------------- the light, the battery, the stamina

const SIX: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Zoe", "Finn"]
const DARK := Vector3.ZERO ## The middle of the first room of the facility.


## The flashlight of a player in the game of `peer`.
func lamp(peer: Dictionary, id: int) -> Node3D:
	return body(peer, id).get_node_or_null("Head/Flashlight") as Node3D


func beam(peer: Dictionary, id: int) -> SpotLight3D:
	return lamp(peer, id).get_node("Light") as SpotLight3D


## The players whose light shines, as this game shows it.
func lit(peer: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for id: String in bodies(peer):
		if beam(peer, id.to_int()).visible:
			names.append(id)
	names.sort()
	return names


func same_lights(peers: Array[Dictionary], count: int) -> bool:
	return peers.all(func(peer: Dictionary) -> bool: return lit(peer) == lit(peers[0]) and lit(peer).size() == count)


## Where a beam points in the game of `peer`, in the world.
func aim(peer: Dictionary, id: int) -> Vector3:
	return -beam(peer, id).global_basis.z


## The largest angle in degrees between a beam as its owner sees it and as another game shows it.
func worst_aim(peers: Array[Dictionary]) -> float:
	var worst := 0.0
	for owner_peer: Dictionary in peers:
		var id := peer_id(owner_peer)
		for peer: Dictionary in peers:
			worst = maxf(worst, rad_to_deg(aim(owner_peer, id).angle_to(aim(peer, id))))
	return worst


func own(peer: Dictionary, what: String) -> float:
	return float(body(peer, peer_id(peer)).get(what))


## Six places in the first room, 2.6 m from its middle, each facing out: nobody stands in another one's light.
func spread(peers: Array[Dictionary], at := DARK) -> void:
	for i: int in peers.size():
		var angle := i * TAU / SIX.size()
		place(peers, peer_id(peers[i]), at + Vector3(-sin(angle), 0.0, -cos(angle)) * 2.6, angle)
	await pause(0.7)


func test_every_step_loads() -> void:
	for step: String in STEPS:
		var names: Array[String] = ["Mia", "Jonas"]
		await crew(step, names)
		await stop_peers()


func test_step_1_only_the_ship_has_light() -> void:
	var names: Array[String] = ["Mia"]
	for step: String in [STEPS[0], STEP_1]:
		var peers := await crew(step, names)
		var lamps := facility_of(peers[0]).find_children("*", "OmniLight3D", true, false).size()
		check(lamps == (ROOMS if step == STEPS[0] else 0), "%s: %d lamps in the facility" % [step, lamps])
		if step == STEP_1:
			var ship_light := main_of(peers[0]).get_node("Ship/Light") as OmniLight3D
			check(ship_light.visible and ship_light.shadow_enabled, "the ship keeps its light, and its walls stop it")
			var world := (main_of(peers[0]).get_node("WorldEnvironment") as WorldEnvironment).environment
			check(world.ambient_light_energy > 0.05, "a faint light stays in the facility: %.2f" % world.ambient_light_energy)
		await stop_peers()


func test_step_1_nobody_else_sees_my_light() -> void:
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_1, names)
	await tap("flashlight", [peers[1]] as Array[Dictionary])
	await pause(1.0)
	var seen := peers.map(func(peer: Dictionary) -> int: return lit(peer).size())
	check(seen == [0, 1, 0], "Jonas switches his light on, the three games show %s lights" % [seen])
	await stop_peers()


func test_step_2_six_players_see_six_lights() -> void:
	var peers := await crew(STEP_2, SIX, [4, 5] as Array[int])
	check(same_lights(peers, 0), "every light is off at the start")
	var start := Time.get_ticks_msec()
	await tap("flashlight")
	check(await wait_for(func() -> bool: return same_lights(peers, 6), 6.0), "six games show six lights, two of them on the bad connection")
	print("MEASURED step 2: the last of six games shows the last of six lights %.2f s after the key" % ((Time.get_ticks_msec() - start) / 1000.0))
	await tap("flashlight", [peers[4]] as Array[Dictionary])
	check(await wait_for(func() -> bool: return same_lights(peers, 5), 6.0) and not beam(peers[0], peer_id(peers[4])).visible, "Zoe switches hers off, and it is off in every game")
	var barrel := lamp(peers[0], peer_id(peers[1])).get_node("Barrel") as MeshInstance3D
	var mine := lamp(peers[1], peer_id(peers[1])).get_node("Barrel") as MeshInstance3D
	var camera := body(peers[1], peer_id(peers[1])).get_node("Head/Camera3D") as Camera3D
	check(barrel.layers & camera.cull_mask != 0 and mine.layers & camera.cull_mask == 0, "the others see the lamp on the head, our own camera does not")
	await stop_peers()


func test_step_2_a_late_joiner_sees_the_lights() -> void:
	for bad: bool in [false, true]:
		var peers := await start_peers(STEP_2, 4)
		var early := peers.slice(0, 3)
		var names: Array[String] = ["Mia", "Jonas", "Lea"]
		check(await start_the_run(early, names), "three players are in the run")
		await tap("flashlight", [peers[0], peers[2]] as Array[Dictionary])
		check(await wait_for(func() -> bool: return same_lights(early, 2), 5.0), "Mia's and Lea's lights are on")
		check(await join_late(peers, "Ben", bad), "Ben joins late%s" % (", on the bad connection" if bad else ""))
		check(await wait_for(func() -> bool: return same_lights(peers, 2), 10.0), "Ben sees the two lights that are on, and Jonas's is off")
		await stop_peers()


## The problem of step 3: the others get the yaw, not the pitch.
func test_step_2_the_others_see_the_light_level() -> void:
	var names: Array[String] = ["Mia", "Jonas"]
	var peers := await crew(STEP_2, names)
	await spread(peers)
	var jonas := peer_id(peers[1])
	await tap("flashlight")
	(body(peers[1], jonas).get_node("Head") as Node3D).rotation.x = deg_to_rad(-40.0)
	await pause(1.0)
	check(absf(aim(peers[1], jonas).y) > 0.6 and absf(aim(peers[0], jonas).y) < 0.01, "Jonas looks 40 degrees down, in Mia's game his light points straight ahead")
	await stop_peers()


func test_step_3_every_beam_points_where_its_owner_looks() -> void:
	seed(7)
	var peers := await start_peers(STEP_3, 6)
	var early := peers.slice(0, 5)
	check(await start_the_run(early, SIX.slice(0, 5), [4] as Array[int]), "five players are in the run, one on the bad connection")
	await tap("flashlight")
	check(await join_late(peers, "Finn", true), "Finn joins late, on the bad connection")
	await spread(peers)
	await tap("flashlight", [peers[5]] as Array[Dictionary])
	var worst := 0.0
	for turn: int in 5:
		for peer: Dictionary in peers:
			var each := body(peer, peer_id(peer))
			each.rotation.y += randf_range(-0.5, 0.5)
			(each.get_node("Head") as Node3D).rotation.x = randf_range(-1.0, 0.8)
		check(await wait_for(func() -> bool: return worst_aim(peers) < 1.0, 6.0), "look %d: every beam points the same way in all six games" % (turn + 1))
		worst = maxf(worst, worst_aim(peers))
	check(await wait_for(func() -> bool: return same_lights(peers, 6), 6.0), "six lights in six games, Finn's too")
	print("MEASURED step 3: largest angle between a beam in its owner's game and in another one, standing: %.3f degrees" % worst)
	await stop_peers()


func test_step_4_the_battery_is_the_same_in_every_game() -> void:
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_4, names, [2] as Array[int])
	await spread(peers)
	var lea := peer_id(peers[2])
	await tap("flashlight", [peers[2]] as Array[Dictionary])
	await pause(1.0)
	var before := float(body(peers[0], lea).get("battery"))
	await pause(4.0)
	var spent := before - float(body(peers[0], lea).get("battery"))
	print("MEASURED step 4: 4 s of light take %.1f percent, a full battery lasts %.0f s" % [spent * 100.0, 4.0 / spent])
	check(absf(4.0 / spent - 60.0) < 6.0, "a full battery lasts about 60 s")
	check(own(peers[0], "battery") == 1.0 and own(peers[1], "battery") == 1.0, "a light that is off costs nothing")
	body(peers[0], lea).set("battery", 0.12)
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return beam(peer, lea).light_energy < 0.65 * beam(peers[0], 1).light_energy), 3.0), "below 20 percent the light gets weaker in every game")
	body(peers[0], lea).set("battery", 0.02)
	check(await wait_for(func() -> bool: return same_lights(peers, 0), 6.0), "the battery is empty: the light is out in every game, hers too")
	check(peers.all(func(peer: Dictionary) -> bool: return float(body(peer, lea).get("battery")) == 0.0), "every game reads 0")
	check((own_meter(peers[2], "Battery")).value == 0.0, "Lea's bar is empty")
	await tap("flashlight", [peers[2]] as Array[Dictionary])
	await tap("flashlight", [peers[2]] as Array[Dictionary])
	await pause(1.0)
	check(same_lights(peers, 0), "the key does not light an empty lamp")
	await stop_peers()


func own_meter(peer: Dictionary, name: String) -> ProgressBar:
	return body(peer, peer_id(peer)).get_node("Meters/Bars/%s/Bar" % name) as ProgressBar


func test_step_4_the_ship_charges() -> void:
	var names: Array[String] = ["Mia", "Jonas"]
	var peers := await crew(STEP_4, names, [1] as Array[int])
	var jonas := peer_id(peers[1])
	body(peers[0], jonas).set("battery", 0.0)
	await tap("flashlight", [peers[1]] as Array[Dictionary])
	var start := Time.get_ticks_msec()
	check(await wait_for(func() -> bool: return same_lights(peers, 1), 5.0), "Jonas stands in the ship: his light comes back")
	check(await wait_for(func() -> bool: return float(body(peers[0], jonas).get("battery")) == 1.0, 14.0), "and his battery is full again")
	print("MEASURED step 4: an empty battery is full after %.1f s in the ship" % ((Time.get_ticks_msec() - start) / 1000.0))
	await stop_peers()


func test_step_4_a_late_joiner_reads_every_battery() -> void:
	var peers := await start_peers(STEP_4, 4)
	var early := peers.slice(0, 3)
	check(await start_the_run(early, ["Mia", "Jonas", "Lea"] as Array[String]), "three players are in the run")
	await spread(early)
	for i: int in 3:
		body(peers[0], peer_id(peers[i])).set("battery", 0.3 + 0.2 * i)
	check(await join_late(peers, "Ben", true), "Ben joins late, on the bad connection")
	check(await wait_for(func() -> bool: return range(3).all(func(i: int) -> bool:
		return absf(float(body(peers[3], peer_id(peers[i])).get("battery")) - (0.3 + 0.2 * i)) < 0.001), 10.0), "he has every battery as it is: 30, 50 and 70 percent")
	await stop_peers()


## Metres a second over the ground, in the host's game.
func pace(peers: Array[Dictionary], id: int, seconds: float) -> float:
	var from := body(peers[0], id).global_position
	var start := Engine.get_physics_frames()
	await pause(seconds)
	return from.distance_to(body(peers[0], id).global_position) * 60.0 / (Engine.get_physics_frames() - start)


func test_step_5_walk_sprint_and_out_of_breath() -> void:
	var names: Array[String] = ["Mia", "Jonas"]
	var peers := await crew(STEP_5, names, [1] as Array[int])
	var ids: Array[int] = [1, peer_id(peers[1])]
	var paces: Array[float] = []
	for sprint: bool in [false, true]:
		for i: int in 2:
			place(peers, ids[i], SHIP + Vector3(3.0 * i - 1.5, 0.0, 2.8), 0.0)
		await pause(1.0)
		if sprint:
			Input.action_press("sprint")
		Input.action_press("move_forward")
		await pause(0.5)
		paces.append(await pace(peers, ids[1], 0.6))
		Input.action_release("move_forward")
		Input.action_release("sprint")
		await pause(0.8)
	print("MEASURED step 5: walk %.2f m/s, sprint %.2f m/s, on the bad connection" % [paces[0], paces[1]])
	check(absf(paces[0] - 3.0) < 0.4 and absf(paces[1] - 5.0) < 0.6, "walking is 3 m/s, sprinting 5 m/s")
	check(await wait_for(func() -> bool: return ids.all(func(id: int) -> bool: return float(body(peers[0], id).get("stamina")) == 1.0), 9.0), "both are rested again")
	# Against the wall: the stamina goes down all the same, and nobody leaves the ship.
	for i: int in 2:
		place(peers, ids[i], SHIP + Vector3(3.0 * i - 1.5, 0.0, 4.0), PI)
	await pause(1.0)
	var start := Engine.get_physics_frames()
	Input.action_press("sprint")
	Input.action_press("move_forward")
	check(await wait_for(func() -> bool: return own(peers[1], "stamina") == 0.0, 8.0), "Jonas is out of breath")
	var seconds := (Engine.get_physics_frames() - start) / 60.0
	print("MEASURED step 5: a full stamina lasts %.2f s of sprint in the game of the bad connection" % seconds)
	check(absf(seconds - 5.0) < 0.4, "after about 5 s")
	await pause(1.5)
	check(peers.all(func(peer: Dictionary) -> bool: return float(body(peer, ids[1]).get("stamina")) == 0.0), "every game reads 0, and it stays 0 while he holds the key")
	for i: int in 2:
		place(peers, ids[i], SHIP + Vector3(3.0 * i - 1.5, 0.0, 2.8), 0.0)
	await pause(0.4)
	var tired := await pace(peers, ids[1], 0.6)
	check(absf(tired - 3.0) < 0.4, "out of breath he walks, with the key held: %.2f m/s" % tired)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	check(await wait_for(func() -> bool: return own(peers[1], "stamina") == 1.0, 10.0), "he lets go and rests: full again")
	await stop_peers()


## Every answer of the host walks the waiting inputs again. That must not cost stamina a second time.
func test_step_5_the_answers_cost_no_stamina() -> void:
	var names: Array[String] = ["Mia", "Jonas"]
	var peers := await crew(STEP_5, names, [1] as Array[int])
	var jonas := peer_id(peers[1])
	place(peers, jonas, SHIP + Vector3(1.5, 0.0, 4.0), PI)
	await pause(1.0)
	Input.action_press("sprint")
	Input.action_press("move_forward")
	await pause(2.0)
	var mine := own(peers[1], "stamina")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	print("MEASURED step 5: after 2 s of sprint Jonas's own bar shows %.0f percent, on the bad connection" % (mine * 100.0))
	check(absf(mine - 0.6) < 0.06, "2 of 5 s are gone, 60 percent are left")
	check(await wait_for(func() -> bool: return absf(own(peers[1], "stamina") - float(body(peers[0], jonas).get("stamina"))) < 0.03, 3.0), "his bar and the host's number agree")
	await stop_peers()


## Jonas has sprinted before Ben joins, and holds the key, so nothing fills up again. Ben's game never saw the sprint begin.
func test_step_5_a_late_joiner_reads_the_stamina() -> void:
	var peers := await start_peers(STEP_5, 3)
	var early := peers.slice(0, 2)
	check(await start_the_run(early, ["Mia", "Jonas"] as Array[String]), "two players are in the run")
	var jonas := peer_id(peers[1])
	place(early, jonas, SHIP + Vector3(1.5, 0.0, 4.0), PI)
	await pause(1.0)
	Input.action_press("sprint")
	Input.action_press("move_forward")
	check(await wait_for(func() -> bool: return float(body(peers[0], jonas).get("stamina")) == 0.0, 12.0), "Jonas has no stamina left")
	check(await join_late(peers, "Ben", true), "Ben joins late, on the bad connection")
	check(await wait_for(func() -> bool: return float(body(peers[2], jonas).get("stamina")) == 0.0, 10.0), "Ben's game reads Jonas's stamina as it is: 0")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await stop_peers()


## Scrap, sale, end of the day: what 06 built still works in the dark.
func test_step_5_the_run_goes_on_as_before() -> void:
	seed(3)
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_5, names, [2] as Array[int])
	var brought := bring_on_board(peers, 3)
	var total := value_of(peers[0], brought)
	await go_to_the_terminal(peers, [peers[1], peers[2]] as Array[Dictionary])
	await tap("interact", [peers[1], peers[2]] as Array[Dictionary])
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == total), "the scrap is paid once: $%d in every game" % total)
	place(peers, peer_id(peers[1]), DARK, 0.0)
	body(peers[0], peer_id(peers[1])).set("battery", 0.2)
	await end_the_day(peers)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "2 of 3" and same_facility(peers)), "day 2, the same new facility in every game")
	check(await wait_for(func() -> bool: return is_on_board(body(peers[0], peer_id(peers[1])).global_position) and float(body(peers[0], peer_id(peers[1])).get("battery")) == 1.0, 12.0), "Jonas is back on board, and the ship has charged his battery")
	await stop_peers()


## Twenty seconds of keys at random. Afterwards every game shows the same lights, batteries and stamina, and nobody ran through a wall.
func test_step_5_six_players_at_random() -> void:
	seed(11)
	var peers := await crew(STEP_5, SIX, [3, 5] as Array[int])
	await spread(peers)
	var until := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < until:
		await tap("flashlight", [peers.pick_random()] as Array[Dictionary])
		for action: String in ["sprint", "move_forward", "move_left", "move_right"]:
			if randf() < 0.5:
				Input.action_press(action)
			else:
				Input.action_release(action)
		for peer: Dictionary in peers:
			body(peer, peer_id(peer)).rotation.y += randf_range(-0.8, 0.8)
		await pause(0.35)
	for action: String in ACTIONS:
		Input.action_release(action)
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool:
		return lit(peer) == lit(peers[0]) and SIX.size() == bodies(peer).size() and peers.all(func(other: Dictionary) -> bool:
			var id := peer_id(other)
			return absf(float(body(peer, id).get("battery")) - float(body(peers[0], id).get("battery"))) < 0.02 \
				and absf(float(body(peer, id).get("stamina")) - float(body(peers[0], id).get("stamina"))) < 0.02)), 15.0), "six games agree on lights, batteries and stamina")
	check(peers.all(func(peer: Dictionary) -> bool: return body(peers[0], peer_id(peer)).global_position.distance_to(body(peer, peer_id(peer)).global_position) < 0.05), "and on where everybody stands")
	await stop_peers()
