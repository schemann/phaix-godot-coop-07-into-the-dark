extends Node
## A bad connection on purpose. It stands between this client and the host: the client's
## ENet talks to a port of the lag on this computer, and the lag passes every packet on,
## to the host and back, after a wait. Some packets it never passes on.

## Seconds every packet waits, on the way to the host and on the way back.
@export var delay := 0.15
@export var jitter := 0.1 ## Up to this many seconds more, different for every packet.
@export_range(0.0, 1.0) var loss := 0.05 ## The share of packets that never arrive.

## The client's ENet sends here and hears the host's answers from here.
var from_client := PacketPeerUDP.new()
var to_host := PacketPeerUDP.new() ## Sends to the host's port and hears its answers.
var client_port := 0 ## The port the client's packets come from. The first packet tells us.
## The packets on their way, oldest first: { "time", "to_host", "bytes" }.
var waiting: Array[Dictionary] = []
var clock := 0.0 ## Seconds since the lag opened, counted in game frames.
var rng := RandomNumberGenerator.new()

## Opens the lag in front of the host and returns the port the client connects to instead.
func open(host_address: String, host_port: int) -> int:
	from_client.bind(0, "127.0.0.1") # port 0: the system picks a free one
	to_host.connect_to_host(host_address, host_port)
	return from_client.get_local_port()

func _process(delta: float) -> void:
	clock += delta
	while from_client.get_available_packet_count() > 0:
		var bytes := from_client.get_packet()
		client_port = from_client.get_packet_port()
		hold(bytes, true)
	while to_host.get_available_packet_count() > 0:
		hold(to_host.get_packet(), false)
	# Every packet whose wait is over goes on.
	while not waiting.is_empty() and waiting[0].time <= clock:
		var packet: Dictionary = waiting.pop_front()
		if packet.to_host:
			to_host.put_packet(packet.bytes)
		else:
			from_client.set_dest_address("127.0.0.1", client_port)
			from_client.put_packet(packet.bytes)

## A packet gets lost, or it waits its time.
## It never overtakes the one before it, as on a real connection.
func hold(bytes: PackedByteArray, towards_host: bool) -> void:
	if rng.randf() < loss:
		return
	var time := clock + delay + rng.randf() * jitter
	if not waiting.is_empty():
		time = maxf(time, waiting.back().time)
	waiting.append({ "time": time, "to_host": towards_host, "bytes": bytes })

func _exit_tree() -> void:
	from_client.close()
	to_host.close()
