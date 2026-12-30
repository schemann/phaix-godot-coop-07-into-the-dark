extends CanvasLayer
## What a player looks at, and its four slots. The player's own game asks, the host answers.

const Player := preload("player.gd")
const Scrap := preload("scrap.gd")
const Terminal := preload("terminal.gd")
const SLOTS := 4
## Metres from the player's feet to the piece. The ray is shorter: on a bad connection
## the body on the host is still a few steps behind.
const REACH := 4.0

var looked_at: Scrap = null ## The piece in the middle of our view, or null.
var terminal: Terminal = null ## The terminal in the ship, while we look at it.
var asked: Scrap = null ## The piece we asked the host for, until the answer is here.
var message := "" ## What we read after the host said no ...
var message_time := 0.0 ## ... and for how many more seconds.

@onready var player := get_parent() as Player
@onready var ray: RayCast3D = $"../Head/Camera3D/Ray"
@onready var scrap: Node3D = $"../../../Scrap" ## The node in main.tscn with every piece in it.
@onready var prompt: Label = $Prompt
@onready var slots: HBoxContainer = $Slots

func _ready() -> void:
	# Every body has this node in every game. Only our own body looks around and reads our keys.
	visible = player.is_mine()
	ray.enabled = player.is_mine()
	set_physics_process(player.is_mine())

func _physics_process(delta: float) -> void:
	looked_at = ray.get_collider() as Scrap
	terminal = ray.get_collider() as Terminal
	if Input.is_action_just_pressed("next_slot"):
		player.held_slot = posmod(player.held_slot + 1, SLOTS)
	if Input.is_action_just_pressed("previous_slot"):
		player.held_slot = posmod(player.held_slot - 1, SLOTS)
	if Input.is_action_just_pressed("interact") and looked_at != null and asked == null:
		asked = looked_at
		message_time = 0.0
		ask_to_take.rpc_id(1, asked.name, player.held_slot)
	if Input.is_action_just_pressed("interact") and terminal != null:
		terminal.ask_to_sell.rpc_id(1)
	if Input.is_action_just_pressed("drop"):
		ask_to_drop.rpc_id(1, player.held_slot)
	message_time -= delta
	prompt.text = prompt_text()
	draw_slots()

## The piece in one of this player's slots, or null. We keep no list: every piece knows
## who holds it, and in which slot.
func piece_in(slot: int) -> Scrap:
	for piece: Scrap in scrap.get_children():
		if piece.holder == player.player_id and piece.slot == slot:
			return piece
	return null

## Where a new piece goes: the wanted slot, or the first empty one when that is taken.
## With all four full it is the wanted one again.
func slot_for_new_piece(wanted: int) -> int:
	if piece_in(wanted) != null:
		for slot: int in SLOTS:
			if piece_in(slot) == null:
				return slot
	return wanted

## True on the host, for a message from the player this body belongs to.
func is_from_our_player() -> bool:
	return multiplayer.is_server() and multiplayer.get_remote_sender_id() == player.player_id

## The player's game asks, the host decides. The first message to arrive gets the piece,
## and every message gets an answer.
@rpc("any_peer", "call_local", "reliable")
func ask_to_take(piece_name: String, wanted: int) -> void:
	var piece := scrap.get_node_or_null(piece_name) as Scrap
	if piece == null or not is_from_our_player():
		return
	var near := player.position.distance_to(piece.spot.origin) < REACH
	if piece.holder == 0 and near:
		var slot := slot_for_new_piece(clampi(wanted, 0, SLOTS - 1))
		var old := piece_in(slot)
		if old != null:
			# Every slot is full: the old piece lies down where the new one lay.
			old.spot = piece.spot
			old.holder = 0
		piece.slot = slot
		piece.holder = player.player_id
	answer.rpc_id(player.player_id, piece.holder, piece.slot)

## The host's answer, in the game that asked: `holder` is the player who has the piece now,
## or 0 when it still lies on the floor.
@rpc("authority", "call_local", "reliable")
func answer(holder: int, slot: int) -> void:
	asked = null
	if holder == player.player_id:
		player.held_slot = slot # we hold the new piece
		return
	var other := player.get_node_or_null("../%d" % holder) as Player
	message = "Out of reach" if other == null else "%s was faster" % other.tag_text
	message_time = 3.0

@rpc("any_peer", "call_local", "reliable")
func ask_to_drop(slot: int) -> void:
	if is_from_our_player() and piece_in(slot) != null:
		put_down(piece_in(slot))

## On the host: the piece lies on the floor again.
func put_down(piece: Scrap) -> void:
	piece.spot.origin = free_spot()
	piece.holder = 0

## A place on the floor around the player where no other piece lies. The body itself could
## step there, so it is never inside a wall.
func free_spot() -> Vector3:
	for distance: float in [0.4, 0.8, 1.2]:
		for i: int in 6:
			var yaw := player.rotation.y + i * TAU / 6.0
			var step := Vector3.FORWARD.rotated(Vector3.UP, yaw) * distance
			if not player.test_move(player.transform, step) and is_free(player.position + step):
				return player.position + step
	return player.position

func is_free(place: Vector3) -> bool:
	return not scrap.get_children().any(func(piece: Scrap) -> bool:
			return piece.holder == 0 and piece.spot.origin.distance_to(place) < 0.38)

## On the host, when the player leaves the game: every piece stays, on the floor.
func drop_all() -> void:
	for slot: int in SLOTS:
		if piece_in(slot) != null:
			put_down(piece_in(slot))

func prompt_text() -> String:
	if message_time > 0.0:
		return message
	if asked != null:
		return "Taking the %s ..." % asked.title()
	if terminal != null:
		return terminal.offer()
	if looked_at == null:
		return ""
	var old := piece_in(slot_for_new_piece(player.held_slot))
	if old != null:
		return "Slots full: E swaps the %s for the %s" % [old.title(), looked_at.title()]
	return "E  take the %s, $%d" % [looked_at.title(), looked_at.value]

## The bar shows what the pieces say: the picture and the name of the piece in each slot.
func draw_slots() -> void:
	for slot: int in SLOTS:
		var piece := piece_in(slot)
		var box := slots.get_child(slot) as Control
		(box.get_node("Rows/Icon") as TextureRect).texture = piece.icon() if piece != null else null
		(box.get_node("Rows/Title") as Label).text = piece.title() if piece != null else ""
		box.modulate.a = 1.0 if slot == player.held_slot else 0.45
