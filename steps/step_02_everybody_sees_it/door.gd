extends Node3D
## A hinged door. It swings away from the player who walks up to it.

const OPEN_ANGLE := PI / 2.0
const SWING_TIME := 0.5 ## Seconds.

var opened_from := 0
var near := 0 ## The bodies in the trigger. The door closes when the last one leaves.

var _tween: Tween

@onready var hinge: AnimatableBody3D = $Hinge
@onready var trigger: Area3D = $Trigger

func _ready() -> void:
	# The host's trigger decides when a door opens and closes.
	# A client's trigger only looks out for its own body, which it walks ahead of the host.
	trigger.body_entered.connect(_on_trigger_body_entered)
	trigger.body_exited.connect(_on_trigger_body_exited)

## Only the host calls it, and it runs in every game, the host's too. side 0 closes the door.
@rpc("authority", "call_local", "reliable")
func swing(side: int) -> void:
	opened_from = side
	if _tween != null:
		_tween.kill()
	# Physics process mode: the door's collider moves in step with the physics.
	_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_tween.tween_property(hinge, "rotation:y", -side * OPEN_ANGLE, SWING_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _on_trigger_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server():
		# Our own walk is predicted, so the door it reaches is predicted too:
		# it swings here at once, and the host's swing follows.
		if body.call("is_mine") and opened_from == 0:
			swing(1 if to_local(body.global_position).z > 0.0 else -1)
		return
	near += 1
	if opened_from == 0:
		swing.rpc(1 if to_local(body.global_position).z > 0.0 else -1)

func _on_trigger_body_exited(_body: Node3D) -> void:
	# The host is leaving: its connection is gone before the bodies are.
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	near -= 1
	if near == 0:
		swing.rpc(0)
