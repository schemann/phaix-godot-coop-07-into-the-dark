extends CanvasLayer
## The battery and the stamina of our own player, as bars above the slots.

const Player := preload("player.gd")
const LOW := 0.2 ## Below this a bar is red.
const LOW_COLOR := Color(1.0, 0.3, 0.25)
const BATTERY_COLOR := Color(1.0, 0.82, 0.35)
const STAMINA_COLOR := Color(0.45, 0.85, 1.0)

@onready var player := get_parent() as Player
@onready var battery: ProgressBar = $Bars/Battery/Bar
@onready var stamina: ProgressBar = $Bars/Stamina/Bar

func _ready() -> void:
	visible = player.is_mine()
	set_process(player.is_mine())

func _process(_delta: float) -> void:
	fill(battery, player.battery, BATTERY_COLOR)
	fill(stamina, player.stamina, STAMINA_COLOR)

func fill(bar: ProgressBar, value: float, color: Color) -> void:
	bar.value = value
	bar.modulate = LOW_COLOR if value < LOW else color
