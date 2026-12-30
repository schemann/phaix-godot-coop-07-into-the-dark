extends Node3D
## The ship: the one room that stays when the facility goes. What lies in here can be sold.

const HALF := 5.0 ## Metres from the middle of the ship to its walls.

## True for a place on board.
func holds(place: Vector3) -> bool:
	var inside := to_local(place)
	return absf(inside.x) < HALF and absf(inside.z) < HALF
