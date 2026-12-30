extends Area3D
## One piece of scrap. It lies on the floor or in the hand of one player, never both.

const Player := preload("player.gd")
## What a piece can be. Each name is a scene in the folder scrap.
const KINDS: Array[String] = ["gear", "bolt", "radio", "toaster", "bottle"]

var kind := 0 ## Which of the KINDS this piece is. The host picks it when the piece spawns.
var value := 0 ## What the ship pays for it. The host picks it, too.
var spot := Transform3D.IDENTITY ## Where it lies on the floor, and how it is turned.
## The peer id of the player who holds it. 0: it lies on the floor.
## The host sets it, the synchronizer sets it in every other game: each one plays the sound.
var holder := 0:
	set(value):
		if is_node_ready() and value != holder:
			if value != 0:
				take_sound.play()
			else:
				drop_sound.play()
		holder = value
var slot := 0 ## The slot of the holder it is in.

@onready var shape: CollisionShape3D = $CollisionShape3D
@onready var take_sound: AudioStreamPlayer3D = $TakeSound
@onready var drop_sound: AudioStreamPlayer3D = $DropSound

func _ready() -> void:
	var model := load("res://scrap/%s.tscn" % KINDS[kind]) as PackedScene
	add_child(model.instantiate())

## Every game draws the piece from what it knows about it: on its spot,
## or in the hand of the player who holds it.
func _process(_delta: float) -> void:
	shape.disabled = holder != 0 # a piece in a hand is out of the ray's way
	if holder == 0:
		transform = spot
		show()
		return
	var carrier := get_node_or_null("../../Players/%d" % holder) as Player
	visible = carrier != null and carrier.held_slot == slot
	if visible:
		global_transform = carrier.hand().global_transform

func title() -> String:
	return KINDS[kind]

## The picture of this kind for the slot.
func icon() -> Texture2D:
	return load("res://scrap/icons/%s.png" % KINDS[kind])
