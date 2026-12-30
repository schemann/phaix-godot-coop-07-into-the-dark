extends CanvasLayer
## The battery of our own player, as a bar above the slots.

const Player := preload("player.gd")
const LOW := 0.2 ## Below this a bar is red.
const LOW_COLOR := Color(1.0, 0.3, 0.25)
const BATTERY_COLOR := Color(1.0, 0.82, 0.35)

@onready var player := get_parent() as Player
@onready var battery: ProgressBar = $Bars/Battery/Bar

func _ready() -> void:
	visible = player.is_mine()
	set_process(player.is_mine())

func _process(_delta: float) -> void:
	fill(battery, player.battery, BATTERY_COLOR)

func fill(bar: ProgressBar, value: float, color: Color) -> void:
	bar.value = value
	bar.modulate = LOW_COLOR if value < LOW else color
