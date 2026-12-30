extends Node3D
## The flashlight of a player. The key switches it in the player's own game.

const Player := preload("player.gd")

@onready var player: Player = $"../.."
@onready var light: SpotLight3D = $Light
@onready var lens: MeshInstance3D = $Lens
@onready var click: AudioStreamPlayer3D = $Click

func _ready() -> void:
	# As with the body: our own camera skips layer 3, so the lamp on our head is not in our view.
	if not player.is_mine():
		lens.layers = 1
		($Barrel as MeshInstance3D).layers = 1

func _physics_process(_delta: float) -> void:
	if player.is_mine() and Input.is_action_just_pressed("flashlight"):
		shine(not light.visible)

func shine(on: bool) -> void:
	if on == light.visible:
		return
	light.visible = on
	lens.visible = on
	click.play()
