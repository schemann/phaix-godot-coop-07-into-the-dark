extends StaticBody3D
## The terminal in the ship. It sells everything that lies on board.

const Player := preload("player.gd")
const Scrap := preload("scrap.gd")
const Ship := preload("ship.gd")
const Run := preload("run.gd")
const REACH := 4.0 ## Metres from the player's feet to the terminal, as for a piece of scrap.
const NEWS_SECONDS := 4.0 ## How long we read who sold something.

var news_time := 0.0

@onready var ship := get_parent() as Ship
@onready var scrap: Node3D = $"../../Scrap"
@onready var players: Node3D = $"../../Players"
@onready var run: Run = $"../../Run"
@onready var news: Label = $"../../UI/News"
@onready var sell_sound: AudioStreamPlayer3D = $SellSound

func _process(delta: float) -> void:
	news_time -= delta
	news.visible = news_time > 0.0

## Every piece that lies on the floor of the ship.
func on_board() -> Array[Scrap]:
	var pieces: Array[Scrap] = []
	for piece: Scrap in scrap.get_children():
		if piece.holder == 0 and ship.holds(piece.spot.origin):
			pieces.append(piece)
	return pieces

func worth() -> int:
	var total := 0
	for piece: Scrap in on_board():
		total += piece.value
	return total

func offer() -> String:
	if on_board().is_empty():
		return "Drop scrap in the ship to sell it"
	return "E  sell the scrap on board: $%d" % worth()

## A player's game asks, the host sells.
@rpc("any_peer", "call_local", "reliable")
func ask_to_sell() -> void:
	var seller := players.get_node_or_null(str(multiplayer.get_remote_sender_id())) as Player
	if not multiplayer.is_server() or seller == null:
		return
	if seller.global_position.distance_to(global_position) > REACH or on_board().is_empty():
		return
	var total := worth()
	for piece: Scrap in on_board():
		piece.free() # at once: the next request may arrive in this very frame
	run.money += total
	tell.rpc(seller.tag_text, total)

## Every game reads who sold something. It is only a message: the money is in the run.
@rpc("authority", "call_local", "reliable")
func tell(seller: String, total: int) -> void:
	var line := "%s sold scrap for $%d" % [seller, total]
	news.text = news.text + "\n" + line if news_time > 0.0 else line
	news_time = NEWS_SECONDS
	sell_sound.play()
