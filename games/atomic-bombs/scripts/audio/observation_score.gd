extends RefCounted
## Quiet opening at the observation desk. The shift shares the scene's
## remaining-time clock and can be interrupted before any of the cues.

const Bank := preload("res://scripts/audio/sound_bank.gd")
const LEAD := 9.4
const CUES := [
	[9.35, "bunker/watch_switch", "Desk", -32.0],
	[8.19, "bunker/watch_sleeve", "Desk", -32.0],
	[5.83, "bunker/watch_relay", "Monitor", -30.5],
	[3.52, "bunker/watch_exhale", "Body", -33.25],
]
var players: Array[AudioStreamPlayer] = []
var running := false
var previous := 0.0


func begin(parent: Node) -> void:
	cancel()
	if players.is_empty():
		for cue: Array in CUES:
			var pl := AudioStreamPlayer.new()
			pl.name = String(cue[1]).get_file()
			pl.stream = Bank.stream(cue[1])
			pl.volume_db = Bank.vol(cue[1], cue[3])
			pl.bus = cue[2]
			parent.add_child(pl)
			players.append(pl)
	previous = INF
	running = true


func cancel() -> void:
	running = false
	for pl in players:
		pl.stop()
		pl.stream_paused = false


func update(remaining: float, rate: float, paused: bool) -> void:
	if not running:
		return
	if not is_finite(remaining) or remaining <= 0.0:
		cancel()
		return
	var hold := paused or not is_finite(rate) or rate <= 0.0
	var jump := remaining > previous + 0.001 or previous - remaining > 0.25
	for i in players.size():
		var cue: Array = CUES[i]
		var pl := players[i]
		if pl.stream == null:
			continue
		var clock := float(cue[0]) + Bank.pre_roll(cue[1])
		var offset := clock - remaining
		if not hold:
			pl.pitch_scale = clampf(rate, 0.05, 8.0)
		if jump:
			pl.stop()
		if (jump or previous > clock) and offset >= -0.00001 and offset < pl.stream.get_length():
			pl.play(maxf(offset, 0.0))
		pl.stream_paused = hold
	previous = remaining
