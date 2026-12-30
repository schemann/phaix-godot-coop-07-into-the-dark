extends Node
## The run, once for everybody. Only the host changes it, and the synchronizer sends it to every game.

signal day_over ## Only the host's game acts on it.

const DAYS := 3 ## How many days there are to earn a quota.
const FIRST_QUOTA := 500
const MORE := 250 ## How much every new quota asks on top.
const CARD_SECONDS := 3.0 ## How long the card with the day covers the picture.

@export var day_seconds := 120.0 ## How long a day is.

var day := 1
var money := 0
var quota := FIRST_QUOTA
var over := false ## The quota was missed.
var time_left := 0.0 ## Every game counts it down by itself. Only the host ends the day.
var card_time := 0.0

@onready var day_label: Label = $"../UI/Run/Boxes/Day/Number"
@onready var time_label: Label = $"../UI/Run/Boxes/Time/Number"
@onready var quota_label: Label = $"../UI/Run/Boxes/Quota/Number"
@onready var money_label: Label = $"../UI/Run/Boxes/Money/Number"
@onready var card: Control = $"../UI/Card"
@onready var card_title: Label = $"../UI/Card/Box/Title"
@onready var card_line: Label = $"../UI/Card/Box/Line"
@onready var new_run: Button = $"../UI/Card/Box/NewRun"

## Before a run starts, and when the connection closes.
func reset() -> void:
	day = 1
	money = 0
	quota = FIRST_QUOTA
	over = false
	time_left = 0.0
	card_time = 0.0

func begin_day(seconds: float) -> void:
	time_left = seconds
	card_time = CARD_SECONDS

## Only the host, when a day is over. After the last day the quota is due.
func next_day() -> void:
	if day < DAYS:
		day += 1
	elif money >= quota:
		money -= quota
		quota += MORE
		day = 1
	else:
		over = true

func _process(delta: float) -> void:
	money_label.text = "$%d" % money
	day_label.text = "%d of %d" % [day, DAYS]
	quota_label.text = "$%d" % quota
	time_label.text = "%d:%02d" % [floori(time_left / 60.0), int(time_left) % 60]
	card_time -= delta
	card.visible = over or card_time > 0.0
	card_title.text = card_text()
	card_line.text = "$%d of $%d" % [money, quota]
	if day == 1 and quota > FIRST_QUOTA:
		var paid := quota - MORE # already paid, so the card adds it again
		card_line.text = "$%d of $%d" % [money + paid, paid]
	new_run.visible = over
	new_run.disabled = not over or not multiplayer.is_server()
	new_run.text = "The host starts the new run" if new_run.disabled else "New run"
	if time_left > 0.0:
		time_left = maxf(time_left - delta, 0.0)
		if time_left == 0.0 and multiplayer.is_server():
			day_over.emit()

func card_text() -> String:
	if over:
		return "QUOTA MISSED"
	if day == 1 and quota > FIRST_QUOTA:
		return "QUOTA MET"
	return "DAY %d of %d" % [day, DAYS]
