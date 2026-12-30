extends Node3D
## The facility of a run: one room per cell of the layout. The same seed builds the same facility in every game.

const Layout := preload("layout.gd")
const Room := preload("room.gd")
const RoomScene := preload("room.tscn")
const Door := preload("door.gd")
const DoorScene := preload("door.tscn")

@export var room_count := 12
@export var cell_size := 10.0

var layout_seed := 0
var layout: Layout
var rooms: Dictionary[Vector2i, Room] = {}
var doors: Array[Door] = []

## Frees the last facility, then grows a new one from the seed.
func build(new_seed: int) -> void:
	clear()
	layout_seed = new_seed
	layout = Layout.generate(layout_seed, room_count)
	for cell: Vector2i in layout.cells:
		var room := RoomScene.instantiate() as Room
		room.position = Vector3(cell.x, 0.0, cell.y) * cell_size
		add_child(room)
		rooms[cell] = room

	# Open the doorway on both sides of every connection.
	for door: Array in layout.doors:
		var from: Vector2i = door[0]
		var to: Vector2i = door[1]
		rooms[from].open_door(to - from)
		rooms[to].open_door(from - to)
	rooms[Vector2i.ZERO].open_door(Vector2i.DOWN) # the way to the ship

	# One door per connection. The name is the same in every game, because an RPC finds its node by path.
	for index: int in layout.doors.size():
		var connection: Array = layout.doors[index]
		var from: Vector2i = connection[0]
		var to: Vector2i = connection[1]
		var door := DoorScene.instantiate() as Door
		door.name = "Door%d" % index
		door.position = Vector3(from.x + to.x, 0.0, from.y + to.y) * cell_size / 2.0
		if from.x != to.x:
			door.rotation.y = PI / 2.0
		add_child(door)
		doors.append(door)

## At once: an old door that waits for the end of the frame would keep its name, and the new one
## would get another name in this game.
func clear() -> void:
	for room: Room in rooms.values():
		room.free()
	rooms.clear()
	# The doors go too, so a new run starts without the old ones.
	for door: Door in doors:
		door.free()
	doors.clear()
