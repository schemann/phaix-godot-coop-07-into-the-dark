extends CharacterBody3D

const SPRINT_SECONDS := 5.0 ## How long a full stamina lasts.
const REST_SECONDS := 8.0 ## How long an empty one takes to fill up again.
## The looks a body can wear: the five skins of the pack.
const SKINS: Array[Texture2D] = [
	preload("res://character/Skins/adventurer.png"),
	preload("res://character/Skins/criminal-masculine.png"),
	preload("res://character/Skins/cyborg-feminine.png"),
	preload("res://character/Skins/skater-feminine.png"),
	preload("res://character/Skins/skater-masculine.png"),
]
## Seconds. The other players are drawn this far in the past, so there is a snapshot
## on both sides of the moment we draw.
const DELAY := 0.2
## On the host: when more inputs than this wait,
## it applies two in one tick until the queue is short again.
const BACKLOG := 4
## Every input message carries the last few inputs, so one lost packet loses no step.
const RESEND := 3

@export var walk_speed := 3.0
@export var sprint_speed := 5.0
@export var turn_speed := 10.0 ## How fast the body turns to where it is going.
@export var blend_speed := 12.0 ## How fast the blend position follows the real speed, in metres per second, per second.
@export var mouse_sensitivity := 0.002 ## Radians per pixel.
@export var stick_look_speed := 3.0 ## Radians per second.
@export_range(0.0, 90.0) var max_pitch := 89.0 ## Degrees.

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var blend_position := 0.0 ## What the blend space sees. It follows the speed, so the legs never snap.
var tag_text := "" ## The name from the lobby. make_player sets it.
var look := 0 ## Which of the SKINS this body wears. The host picks it when the body spawns.
## What the synchronizer sends, once per tick: [tick, position, yaw, body yaw, blend,
## the number of the last input the host applied, the slot in the hand, the light, the pitch,
## the battery, the stamina].
var snapshot: Array = []
var snapshots: Array[Array] = [] ## The snapshots that arrived, oldest first.
## The fewest ticks a snapshot was ever behind our own clock:
## how long the connection takes, without its jitter.
var behind := INF
## The peer whose player this is. That player steers the body, the host moves it.
var player_id := 0
## On the host: the inputs of this player that wait for their tick, oldest first.
## [number, move, yaw, the slot in the hand, the light, the pitch, sprint]
var inputs: Array[Array] = []
var queued := 0 ## On the host: the number of the newest input in the queue.
## On the host: the number of the last input it applied. Every snapshot carries it.
var applied := 0
var sent := 0 ## On the player's own game: the number of the last input it made.
## On the player's own game: the inputs the host has not applied yet.
var pending: Array[Array] = []
## On the player's own game: a snapshot of the host arrived since the last tick.
var answered := false
## How far the host's answer moved our own body the last time, in metres.
var correction := 0.0
## The slot in the hand. The player's own game picks it and sends it with every input.
var held_slot := 0
## The switch of the flashlight. It belongs to the player, like the slot in the hand.
var light_on := false
## From 1 (full) to 0 (empty). Only the host counts it, every other game reads it.
var battery := 1.0
## From 1 (rested) to 0 (out of breath). It decides how fast we walk, so our own game
## counts it too, and takes the host's number with every answer.
var stamina := 1.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var body: Node3D = $Body
@onready var animation_tree: AnimationTree = $Body/AnimationTree
@onready var tag: Label3D = $Tag
@onready var mesh: MeshInstance3D = $Body/Root/Skeleton3D/characterMedium
@onready var sync: MultiplayerSynchronizer = $Sync
@onready var view_hand: Node3D = $Head/Camera3D/Hand
@onready var body_hand: Node3D = $Body/Root/Skeleton3D/RightHand/Hand

## The body's name is the peer id of the player it belongs to. The authority stays with
## the host, peer 1: the host moves every body.
func _enter_tree() -> void:
	player_id = name.to_int()

## True in the game of the player this body belongs to.
func is_mine() -> bool:
	return player_id == multiplayer.get_unique_id()

## Where a carried piece is drawn: in front of our own camera, or in the right hand
## of the figure the others see.
func hand() -> Node3D:
	return view_hand if is_mine() else body_hand

func _ready() -> void:
	tag.text = tag_text
	camera.current = is_mine()
	# Every camera of a body skips layer 3, so you never see your own body from inside. The others go on layer 1, where you see them.
	if not is_mine():
		mesh.layers = 1
		tag.layers = 1
	var skin := StandardMaterial3D.new()
	skin.albedo_texture = SKINS[look % SKINS.size()]
	mesh.set_surface_override_material(0, skin)
	sync.synchronized.connect(_on_synchronized)

func _unhandled_input(event: InputEvent) -> void:
	if not is_mine():
		return
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed("capture_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_view((event as InputEventMouseMotion).relative * mouse_sensitivity)

func _physics_process(delta: float) -> void:
	if is_mine():
		var look_input := Input.get_vector("look_left", "look_right",
				"look_up", "look_down")
		rotate_view(look_input * stick_look_speed * delta)
		if answered and not is_multiplayer_authority():
			reconcile()
		var move := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var sprint := Input.is_action_pressed("sprint") and move != Vector2.ZERO
		sent += 1
		pending.append([
			sent, move, rotation.y, held_slot, light_on, head.rotation.x, sprint,
		])
		send_input.rpc_id(1, pending.slice(-RESEND))
		if not is_multiplayer_authority():
			# Prediction: we walk at once with the same code the host runs,
			# and do not wait for its answer.
			walk(move, rotation.y, sprint, delta)
			animate(delta)
	if is_multiplayer_authority():
		# One input per tick, as fast as the player made them.
		# A long queue gets two, so the wait never grows.
		var steps := 2 if inputs.size() > BACKLOG else 1
		while steps > 0 and not inputs.is_empty():
			var input: Array = inputs.pop_front()
			walk(input[1], input[2], input[6], delta)
			held_slot = input[3]
			light_on = input[4]
			head.rotation.x = input[5]
			applied = input[0]
			steps -= 1
		animate(delta)
		if is_mine():
			pending.clear() # the host's own inputs are applied in the tick they are made
		snapshot = [
			Engine.get_physics_frames(), position, rotation.y, body.rotation.y,
			blend_position, applied, held_slot, light_on, head.rotation.x, battery, stamina,
		]
	elif not is_mine():
		show_the_past()

## The player's game sends its last inputs to the host, every tick.
## The host queues the ones it does not have yet. Only that player may steer this body.
@rpc("any_peer", "call_local", "unreliable_ordered")
func send_input(last: Array) -> void:
	if multiplayer.get_remote_sender_id() != player_id:
		return
	for input: Array in last:
		if input[0] > queued:
			inputs.append(input)
			queued = input[0]

## One tick of walking: the view's yaw, gravity, the stick's direction, the slide.
## The host runs it for every body.
func walk(move: Vector2, yaw: float, sprint: bool, delta: float) -> void:
	rotation.y = yaw
	var speed := walk_speed
	if sprint and stamina > 0.0:
		speed = sprint_speed
		stamina = maxf(stamina - delta / SPRINT_SECONDS, 0.0)
	elif not sprint: # out of breath: it fills up only when the key is let go
		stamina = minf(stamina + delta / REST_SECONDS, 1.0)
	if not is_on_floor():
		velocity.y -= gravity * delta
	# get_vector returns (x: left/right, y: forward/back); the basis turns it into
	# the direction the player is facing.
	var direction := transform.basis * Vector3(move.x, 0.0, move.y)
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	move_and_slide()

## A snapshot arrived.
## We keep it, and the fastest one so far tells us how long the connection takes.
func _on_synchronized() -> void:
	if snapshot.is_empty():
		return # the body has not had its first tick yet
	if is_mine():
		battery = snapshot[9]
		# the correction runs in the next tick, where walking takes one tick's time
		answered = true
		return
	if not snapshots.is_empty() and snapshots[-1][0] == snapshot[0]:
		return # a fast host draws two frames in one tick, and sends that tick twice
	behind = minf(behind, Engine.get_physics_frames() - snapshot[0])
	snapshots.append(snapshot)

## Other players are drawn DELAY seconds in the past,
## between the two snapshots around that moment.
func show_the_past() -> void:
	var tick := (
			Engine.get_physics_frames() - behind - DELAY * Engine.physics_ticks_per_second
	)
	while snapshots.size() > 2 and snapshots[1][0] <= tick:
		snapshots.pop_front()
	if snapshots.size() < 2:
		return
	var a: Array = snapshots[0]
	var b: Array = snapshots[1]
	var weight := clampf(inverse_lerp(a[0], b[0], tick), 0.0, 1.0)
	position = a[1].lerp(b[1], weight)
	if not is_mine():
		# our own view turns at once, never with the host
		rotation.y = lerp_angle(a[2], b[2], weight)
	body.rotation.y = lerp_angle(a[3], b[3], weight)
	animation_tree.set("parameters/blend_position", lerpf(a[4], b[4], weight))
	held_slot = a[6]
	light_on = a[7]
	head.rotation.x = lerpf(a[8], b[8], weight)
	battery = a[9]
	stamina = a[10]

## The host's answer for our own body: we take its position and walk the inputs it has
## not applied yet again on top.
func reconcile() -> void:
	answered = false
	var applied_by_host: int = snapshot[5]
	while not pending.is_empty() and pending[0][0] <= applied_by_host:
		pending.pop_front()
	var predicted := position
	# the mouse may have turned the view since the last input:
	# the walk again must not turn it back
	var view := rotation.y
	position = snapshot[1]
	stamina = snapshot[10] # walking the inputs again costs stamina again
	for input: Array in pending:
		walk(input[1], input[2], input[6], get_physics_process_delta_time())
	rotation.y = view
	correction = predicted.distance_to(position)

## The speed goes into the blend space. A moving body turns to where it is going.
func animate(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	blend_position = move_toward(blend_position, speed, blend_speed * delta)
	animation_tree.set("parameters/blend_position", blend_position)
	if speed > 0.1:
		var heading := atan2(velocity.x, velocity.z) # the figure was built facing +Z
		body.global_rotation.y = lerp_angle(body.global_rotation.y, heading, turn_speed * delta)

## Yaw turns the whole body (so "forward" follows the view), pitch only tilts the head.
## amount is (yaw, pitch) in radians, positive = right / down.
func rotate_view(amount: Vector2) -> void:
	rotation.y -= amount.x
	var limit := deg_to_rad(max_pitch)
	head.rotation.x = clampf(head.rotation.x - amount.y, -limit, limit)
