extends RefCounted
## Shared diegetic timing. The instruments are on a separate low-voltage supply.
## A long wait gives the room enough silence to hear the changeover. Short
## scenes keep their existing physical light response and a single chain tap.

const STARTER := 1.86
const LINK := 4.16
const GRIT := 3.24
const COAST := .51
const SEEK_DELAY := 5.17
const SEEK_RELEASE := 1.07


## One blind attempt to find sync. Never squeeze this into a short
## encounter, across the initial silence or into the arrival itself.
static func rescan(cut: float, arrival: float) -> float:
	if not is_finite(cut) or cut < 0. or arrival - cut < SEEK_DELAY + SEEK_RELEASE + 5.:
		return INF
	return cut + SEEK_DELAY


static func transfer(delay: float) -> float:
	return smoothstep(14., 28., delay)


static func loading(ts: float, delay: float) -> float:
	var amount := transfer(delay) * smoothstep(.012,.082,ts)
	if amount <= 0.:
		return 1.
	var s := ts - STARTER
	var strike := .46 * smoothstep(.095, .118, s) * (1. - smoothstep(.18,.275,s))
	var second := .17 * smoothstep(.413,.437,s) * (1. - smoothstep(.45,.541,s))
	var stable := .71 * smoothstep(.697,.777,s) + .065*smoothstep(.82,1.34,s)
	return lerpf(1., .022 + strike + second + stable, amount)


static func emergency(ts: float, delay: float) -> float:
	return transfer(delay) * smoothstep(.22,.62,ts) * (1. - smoothstep(STARTER+.72,STARTER+1.38,ts))
