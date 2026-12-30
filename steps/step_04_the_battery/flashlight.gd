extends Node3D
## The flashlight of a player. The player's own game reads the key, the host counts the battery,
## and every game shows the light.

const Player := preload("player.gd")
const Ship := preload("ship.gd")
const BATTERY_SECONDS := 60.0 ## How long a full battery shines.
const CHARGE_SECONDS := 10.0 ## How long an empty one takes to fill up in the ship.
const LOW := 0.2 ## Below this the light gets weaker, and everybody sees it coming.

@onready var player: Player = $"../.."
@onready var ship: Ship = $"../../../../Ship"
@onready var light: SpotLight3D = $Light
@onready var full_energy := light.light_energy
@onready var lens: MeshInstance3D = $Lens
@onready var click: AudioStreamPlayer3D = $Click
@onready var empty: AudioStreamPlayer3D = $Empty

func _ready() -> void:
	# As with the body: our own camera skips layer 3, so the lamp on our head is not in our view.
	if not player.is_mine():
		lens.layers = 1
		($Barrel as MeshInstance3D).layers = 1

func _physics_process(delta: float) -> void:
	if player.is_mine() and Input.is_action_just_pressed("flashlight"):
		player.light_on = not player.light_on
	if multiplayer.is_server():
		use_battery(delta)
	light.light_energy = full_energy * minf(player.battery / LOW, 1.0)
	shine(player.light_on and player.battery > 0.0)

## Only on the host. The ship charges the battery, the light drains it.
func use_battery(delta: float) -> void:
	if ship.holds(player.position):
		player.battery = minf(player.battery + delta / CHARGE_SECONDS, 1.0)
	elif player.light_on:
		player.battery = maxf(player.battery - delta / BATTERY_SECONDS, 0.0)

func shine(on: bool) -> void:
	if on == light.visible:
		return
	light.visible = on
	lens.visible = on
	if player.battery > 0.0:
		click.play()
	else:
		empty.play()
