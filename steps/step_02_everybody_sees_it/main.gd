extends Node3D

const PORT := 7777 ## Any free port above 1024. The host and every client use the same one.
const MAX_PLAYERS := 6 ## The host and five clients.
const NAME_LENGTH := 16 ## The longest name the host keeps.
const PLAYER := preload("res://steps/step_02_everybody_sees_it/player.tscn")
const Facility := preload("facility.gd")
const Lag := preload("lag.gd")
const Scrap := preload("scrap.gd")
const ScrapScene := preload("scrap.tscn")
const Inventory := preload("inventory.gd")
const Door := preload("door.gd")
const Run := preload("run.gd")
const Player := preload("player.gd")
const Ship := preload("ship.gd")
const READY_COLOR := Color(0.45, 0.9, 0.55)
const WAITING_COLOR := Color(0.62, 0.64, 0.7)
const MAX_SEED := 999999 ## The largest seed the host picks: six digits at most.
const SCRAP_PER_ROOM := 2 ## How many pieces of scrap the host puts into every room.

## Where this game is. The host decides, every client follows.
enum State { MENU, LOBBY, RUN }

var state := State.MENU
## Who is in the lobby: peer id -> { "name": String, "ready": bool }. Only the host changes it, and every game gets a copy.
var lobby: Dictionary = {}
var piece_number := 0 ## The host counts every piece it ever made, so no two get the same name.
var lag: Lag = null ## The lag of this client, while it plays through one.

@onready var menu: Control = $UI/Menu
@onready var player_name: LineEdit = $UI/Menu/Box/Name
@onready var address: LineEdit = $UI/Menu/Box/Address
@onready var bad_connection: CheckBox = $UI/Menu/Box/BadConnection
@onready var status: Label = $UI/Status
@onready var lobby_panel: Control = $UI/Lobby
@onready var title: Label = $UI/Lobby/Box/Title
@onready var list: VBoxContainer = $UI/Lobby/Box/List
@onready var ready_button: Button = $UI/Lobby/Box/Ready
@onready var start_button: Button = $UI/Lobby/Box/Start
@onready var players: Node3D = $Players
@onready var spawns: Node3D = $Spawns
@onready var spawner: MultiplayerSpawner = $PlayerSpawner
@onready var facility: Facility = $Facility
@onready var scrap: Node3D = $Scrap
@onready var scrap_spawner: MultiplayerSpawner = $ScrapSpawner
@onready var hud: Control = $UI/Run
@onready var run: Run = $Run
@onready var ship: Ship = $Ship

func _ready() -> void:
	spawner.spawn_function = make_player
	scrap_spawner.spawn_function = make_scrap
	run.day_over.connect(end_day)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

## The Host button: this game opens the port and waits for clients.
func host() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT)
	if error != OK:
		status.text = "Could not host: %s" % error_string(error)
		return
	multiplayer.multiplayer_peer = peer
	menu.hide()
	state = State.LOBBY
	lobby = { 1: { "name": clean_name(player_name.text), "ready": true } } ## The host's peer id is always 1.
	publish()

## The Join button: connect to the host at the address in the field.
## With the box ticked, the client connects to a lag on this computer,
## and the lag passes everything on to the host.
func join() -> void:
	var peer := ENetMultiplayerPeer.new()
	var host_address := address.text
	var port := PORT
	if bad_connection.button_pressed:
		lag = Lag.new()
		add_child(lag)
		port = lag.open(address.text, PORT)
		host_address = "127.0.0.1"
	var error := peer.create_client(host_address, port)
	if error != OK:
		status.text = "Could not join: %s" % error_string(error)
		return
	multiplayer.multiplayer_peer = peer
	menu.hide()
	status.text = "Joining %s ..." % address.text

func show_status() -> void:
	var role := "Host" if multiplayer.is_server() else "Client"
	var peer_id := multiplayer.get_unique_id()
	status.text = "%s, peer %d" % [role, peer_id]
	if lag != null:
		status.text += ", bad connection"

## The host looks at every new game as it connects. In the middle of a run it sends the run along.
func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		if check_join(id) and state == State.RUN:
			send_run(id)

## A client is connected: it tells the host its name.
func _on_connected_to_server() -> void:
	send_name.rpc_id(1, player_name.text)

## Only the host reacts: someone left. Its body goes, and while we are in the lobby the list loses it.
func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server():
		lobby.erase(id)
		remove_player(id)
		if state == State.LOBBY:
			publish()

## The Leave button. On a client this leaves the lobby, on the host it ends it.
func leave() -> void:
	close_connection("You left the game.")

## Every client hears this when the host's connection goes.
func _on_server_disconnected() -> void:
	close_connection("The host left the game.")

## Close the connection and go back to the menu, with a line that says why.
func close_connection(message: String) -> void:
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	close_lag()
	state = State.MENU
	lobby.clear()
	for body: Node in players.get_children():
		body.queue_free()
	for piece: Node in scrap.get_children():
		piece.free() # at once: a piece must not outlive the connection
	facility.clear()
	run.reset()
	lobby_panel.hide()
	hud.hide()
	menu.show()
	status.text = message

func _on_connection_failed() -> void:
	multiplayer.multiplayer_peer = null
	close_lag()
	menu.show()
	status.text = "Could not connect to %s" % address.text

## The lag goes with the connection.
func close_lag() -> void:
	if lag != null:
		lag.queue_free()
		lag = null

## A client sends its name. Any peer may call this on the host, so the host cleans the name and takes the sender from the connection.
@rpc("any_peer", "reliable")
func send_name(text: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if lobby.has(id) or not check_join(id):
		return
	lobby[id] = { "name": clean_name(text), "ready": false }
	if state == State.RUN:
		add_player(id)
	else:
		publish()

## The host's list goes to every game, the host's own included, and every game draws it.
@rpc("authority", "call_local", "reliable")
func show_lobby(entries: Dictionary) -> void:
	lobby = entries
	state = State.LOBBY
	lobby_panel.show()
	show_status()
	redraw()

func publish() -> void:
	show_lobby.rpc(lobby)

## The host keeps names short, never empty, and different from each other.
func clean_name(text: String) -> String:
	var base := text.strip_edges().substr(0, NAME_LENGTH)
	if base.is_empty():
		base = "Player"
	var taken: Array = lobby.values().map(func(entry: Dictionary) -> String: return entry.name)
	var clean := base
	var number := 2
	while clean in taken:
		clean = "%s %d" % [base, number]
		number += 1
	return clean

## The Ready button on a client: ask the host to flip our flag.
func toggle_ready() -> void:
	var me := multiplayer.get_unique_id()
	if lobby.has(me):
		set_ready.rpc_id(1, not lobby[me].ready)

## A client sends its flag. The host reads who sent it from the connection, so nobody can set the flag of somebody else.
@rpc("any_peer", "reliable")
func set_ready(value: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or state != State.LOBBY or not lobby.has(id):
		return
	lobby[id].ready = value
	publish()

## The host is ready by itself, so the game can start when every flag is up.
func everyone_ready() -> bool:
	return lobby.values().all(func(entry: Dictionary) -> bool: return entry.ready)

## Draws the list and the two buttons: Ready for a client, Start for the host, grey until everyone is ready.
func redraw() -> void:
	title.text = "Lobby: %d of %d" % [lobby.size(), MAX_PLAYERS]
	for row: Node in list.get_children():
		row.queue_free()
	for id: int in lobby:
		var row := Label.new()
		row.text = "%s    %s" % [lobby[id].name, "host" if id == 1 else ("ready" if lobby[id].ready else "not ready")]
		row.modulate = READY_COLOR if lobby[id].ready else WAITING_COLOR
		list.add_child(row)
	var me := multiplayer.get_unique_id()
	ready_button.visible = not multiplayer.is_server()
	ready_button.text = "Not ready" if lobby.has(me) and lobby[me].ready else "Ready"
	start_button.visible = multiplayer.is_server()
	start_button.disabled = not everyone_ready()

## The Start button, host only: every game builds the facility first, then everyone in the lobby gets a body.
func start_run() -> void:
	if not multiplayer.is_server() or state != State.LOBBY or not everyone_ready():
		return
	state = State.RUN
	run.reset()
	land()
	for id: int in lobby:
		add_player(id)

## The host starts a day: a new facility for every game, and new scrap in it.
func land() -> void:
	begin_day.rpc(randi_range(1, MAX_SEED), run.day_seconds)
	scatter_scrap()

## Every game builds the facility of the day from the seed the host sent, and starts its clock.
@rpc("authority", "call_local", "reliable")
func begin_day(facility_seed: int, seconds: float) -> void:
	state = State.RUN
	facility.build(facility_seed)
	run.begin_day(seconds)
	lobby_panel.hide()
	hud.show()
	show_status()
	status.text += ", seed %d" % facility.layout_seed

## Only in the host's game, when the time is up: what is on board stays, what is outside is lost.
func end_day() -> void:
	for player: Player in players.get_children():
		if not ship.holds(player.position):
			(player.get_node("Inventory") as Inventory).drop_all()
			player.position = spawns.get_child(player.look).global_position
	for piece: Scrap in scrap.get_children():
		if piece.holder == 0 and not ship.holds(piece.spot.origin):
			piece.free()
	run.next_day()
	if run.over:
		for piece: Node in scrap.get_children():
			piece.free() # nothing is left to sell, and every slot is empty
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	land()

## The New run button, host only. The connection, the bodies and the ship stay as they are.
func new_run() -> void:
	if multiplayer.is_server() and run.over:
		run.reset()
		land()

## The run for a player who joins in the middle of it: the facility from the same seed, and the doors that stand open.
## The bodies and the scrap come from the two spawners, with the values they have now.
## The day and the money come from the run's synchronizer.
func send_run(id: int) -> void:
	begin_day.rpc_id(id, facility.layout_seed, run.time_left)
	for door: Door in facility.doors:
		if door.opened_from != 0:
			door.swing.rpc_id(id, door.opened_from)

## Why a new game may not join, or "" when it may: a game holds six players.
func join_refusal() -> String:
	if lobby.size() >= MAX_PLAYERS:
		return "The game is full: the limit is %d players." % MAX_PLAYERS
	return ""

## The host checks a new game. A game that is turned away is told why.
func check_join(id: int) -> bool:
	var reason := join_refusal()
	if reason != "":
		refuse.rpc_id(id, reason)
	return reason == ""

## The reason arrives on the game that was turned away, and the game closes its connection. It waits for the end of the frame: closing the connection inside its own message would cut it off while the code that reads the message is still running.
@rpc("authority", "reliable")
func refuse(reason: String) -> void:
	close_connection.call_deferred(reason)

## Only the host spawns. The spawner then makes the same body on every client.
func add_player(id: int) -> void:
	spawner.spawn([id, free_place(), lobby[id].name])

## The first of the six places no player has. A player who left gives its place and its skin back.
func free_place() -> int:
	var place := 0
	while players.get_children().any(func(player: Node) -> bool:
			return not player.is_queued_for_deletion() and player.get("look") == place):
		place += 1
	return place

func remove_player(id: int) -> void:
	var player := players.get_node_or_null(str(id))
	if player != null:
		(player.get_node("Inventory") as Inventory).drop_all()
		player.queue_free()

## Runs on the host and on every client, with the same data: [peer id, slot, name].
func make_player(data: Array) -> Node:
	var player := PLAYER.instantiate() as Node3D
	player.name = str(data[0])
	player.transform = spawns.get_child(data[1]).transform
	player.set("tag_text", data[2])
	player.set("look", data[1])
	return player

## Only the host: every room gets its scrap on places marked in room.tscn, different ones every run.
func scatter_scrap() -> void:
	for room: Node3D in facility.rooms.values():
		var places := room.get_node("ScrapPlaces").get_children()
		places.shuffle()
		for i: int in SCRAP_PER_ROOM:
			var place := places[i] as Marker3D
			var spot := Transform3D(Basis(Vector3.UP, randf_range(-PI, PI)), place.global_position)
			var kind := randi_range(0, Scrap.KINDS.size() - 1)
			var value := randi_range(10, 40)
			scrap_spawner.spawn([piece_number, kind, spot, value])
			piece_number += 1

## Runs on the host and on every client, with the same data: [number, kind, spot, value].
func make_scrap(data: Array) -> Node:
	var piece := ScrapScene.instantiate() as Scrap
	piece.name = "Scrap%d" % data[0]
	piece.kind = data[1]
	piece.spot = data[2]
	piece.value = data[3]
	return piece
