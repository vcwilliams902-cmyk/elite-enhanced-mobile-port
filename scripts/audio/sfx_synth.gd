class_name SfxSynth
extends RefCounted

## Makes every sound in the game from code: no audio files.
## Each sound is rendered once into an AudioStreamWAV, then played and bent live with
## pitch_scale, volume and bus filters. This works the same on web, Android and desktop,
## unlike AudioStreamGenerator, which the web export does not handle well.
##
## Loops: tones use frequencies that fit a whole number of cycles into the loop, and
## noise is crossfaded end into start, so the loops have no click.

const LOOP_RATE := 22050   # engine beds: nothing above ~5 kHz matters there
const SHOT_RATE := 32000   # lasers, clunks and UI blips want the extra top end

const NAMES := [
	"engine_core", "engine_rumble", "engine_whine", "warp_bed",
	"laser_0", "laser_1", "laser_2", "laser_3",
	"sc_charge", "sc_engage", "sc_drop", "boost",
	"clamp", "release", "impact",
	"blip", "blip_down", "select", "chime", "warn",
	"honk", "probe", "cannon", "missile", "chaff", "scoop_tick", "scan_warn", "hail",
	"voices_of_spring", "radio_squelch", "pad_hydraulic", "elevator_chime",
]


static func make(sound: String) -> AudioStreamWAV:
	match sound:
		"engine_core": return _engine_core()
		"engine_rumble": return _engine_rumble()
		"engine_whine": return _engine_whine()
		"warp_bed": return _warp_bed()
		"laser_0", "laser_1", "laser_2", "laser_3": return _laser(int(sound.right(1)))
		"sc_charge": return _sc_charge()
		"sc_engage": return _sc_engage()
		"sc_drop": return _sc_drop()
		"boost": return _boost()
		"clamp": return _clamp()
		"release": return _release()
		"impact": return _impact()
		"blip": return _blip([1046.5, 1568.0])
		"blip_down": return _blip([1568.0, 1046.5])
		"select": return _blip([1396.9], 0.035)
		"chime": return _chime()
		"warn": return _warn()
		"honk": return _honk()
		"probe": return _probe()
		"cannon": return _cannon()
		"missile": return _missile()
		"chaff": return _chaff()
		"scoop_tick": return _blip([1760.0, 2093.0], 0.03)
		"scan_warn": return _blip([880.0, 659.2, 880.0], 0.07)
		"hail": return _blip([784.0, 987.8, 1318.5], 0.08)
		"voices_of_spring": return _voices_of_spring()
		"radio_squelch": return _radio_squelch()
		"pad_hydraulic": return _pad_hydraulic()
		"elevator_chime": return _elevator_chime()
	push_warning("SfxSynth: no recipe for '%s'" % sound)
	return null


# --- Engine loops -----------------------------------------------------------------------

## The drive's body: a low tone beating against a detuned copy, with a slow throb.
## 2 s loop, so every frequency is a multiple of 0.5 Hz.
static func _engine_core() -> AudioStreamWAV:
	var n := LOOP_RATE * 2
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / LOOP_RATE
		var s := 0.55 * sin(TAU * 55.0 * t) + 0.35 * sin(TAU * 55.5 * t)
		s += 0.25 * sin(TAU * 110.0 * t) + 0.12 * sin(TAU * 165.5 * t) + 0.07 * sin(TAU * 220.0 * t)
		s *= 0.85 + 0.15 * sin(TAU * 3.0 * t)
		out[i] = tanh(s * 1.4)
	return _wav(_normalize(out, 0.8), LOOP_RATE, true)


## Low noise for thrust: brown noise, low-passed.
static func _engine_rumble() -> AudioStreamWAV:
	var rng := _rng(11)
	var n := LOOP_RATE * 3
	var xf := LOOP_RATE / 4
	var raw := PackedFloat32Array()
	raw.resize(n + xf)
	var brown := 0.0
	var lp := 0.0
	var a := _lp_coef(180.0, LOOP_RATE)
	for i in raw.size():
		brown = brown * 0.996 + rng.randf_range(-1.0, 1.0) * 0.06
		lp += a * (brown - lp)
		raw[i] = lp
	return _wav(_normalize(_loop_crossfade(raw, n, xf), 0.8), LOOP_RATE, true)


## The turbine whine on top, which rises with speed and boost.
static func _engine_whine() -> AudioStreamWAV:
	var n := LOOP_RATE * 2
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / LOOP_RATE
		var s := 0.6 * sin(TAU * 1320.0 * t) + 0.4 * sin(TAU * 1323.0 * t) + 0.15 * sin(TAU * 2640.5 * t)
		s *= 0.8 + 0.2 * sin(TAU * 6.5 * t)
		out[i] = s
	return _wav(_normalize(out, 0.7), LOOP_RATE, true)


## Supercruise: stacked low fifths that beat slowly, plus a wind band that sweeps up and down.
## 4 s loop, frequencies in steps of 0.25 Hz.
static func _warp_bed() -> AudioStreamWAV:
	var rng := _rng(23)
	var n := LOOP_RATE * 4
	var xf := LOOP_RATE / 2
	var raw := PackedFloat32Array()
	raw.resize(n + xf)
	var svf := [0.0, 0.0]
	for i in raw.size():
		var t := float(i) / LOOP_RATE
		var tone := 0.5 * sin(TAU * 41.25 * t) + 0.4 * sin(TAU * 61.75 * t) + 0.3 * sin(TAU * 62.0 * t)
		tone += 0.25 * sin(TAU * 82.5 * t) + 0.12 * sin(TAU * 123.75 * t)
		tone += 0.06 * sin(TAU * 660.0 * t) * (0.5 + 0.5 * sin(TAU * 0.5 * t))
		var cutoff := 550.0 + 350.0 * sin(TAU * 0.25 * t)
		var wind := _svf_band(svf, rng.randf_range(-1.0, 1.0), cutoff, 0.35, LOOP_RATE)
		raw[i] = tanh(tone * 0.9) + wind * 0.9
	return _wav(_normalize(_loop_crossfade(raw, n, xf), 0.85), LOOP_RATE, true)


# --- One-shots --------------------------------------------------------------------------

## A pulse-laser shot: a fast falling sweep, a hard edge and a crack of noise. Four seeds
## give four slightly different shots, so rapid fire does not sound like a loop.
static func _laser(variant: int) -> AudioStreamWAV:
	var rng := _rng(101 + variant * 7)
	var dur := 0.3
	var n := int(SHOT_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var f_start := rng.randf_range(2300.0, 2900.0)
	var f_end := rng.randf_range(140.0, 220.0)
	var k := rng.randf_range(15.0, 21.0)
	var ph := 0.0
	var hp_lp := 0.0
	var a_hp := _lp_coef(1500.0, SHOT_RATE)
	for i in n:
		var t := float(i) / SHOT_RATE
		var f := f_end + (f_start - f_end) * exp(-t * k)
		ph += TAU * f / SHOT_RATE
		var body := tanh(2.6 * sin(ph)) * 0.7 + 0.3 * sin(2.0 * ph) + 0.25 * sin(0.5 * ph)
		var env := minf(1.0, t / 0.002) * exp(-t * 11.0)
		var white := rng.randf_range(-1.0, 1.0)
		hp_lp += a_hp * (white - hp_lp)
		var crack := (white - hp_lp) * exp(-t * 120.0) * 0.6
		out[i] = body * env + crack
	return _wav(_fade_tail(_normalize(out, 0.9), 0.03), SHOT_RATE)


## The drive charging for supercruise: rising tone and wind, tremolo speeding up. 2.2 s,
## a little longer than the 2 s spool, so the boom lands on its peak.
static func _sc_charge() -> AudioStreamWAV:
	var rng := _rng(31)
	var dur := 2.2
	var n := int(SHOT_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var svf := [0.0, 0.0]
	var ph := 0.0
	var trem_ph := 0.0
	for i in n:
		var t := float(i) / SHOT_RATE
		var u := t / dur
		var f := 70.0 + 360.0 * u * u
		ph += TAU * f / SHOT_RATE
		trem_ph += TAU * (4.0 + 20.0 * u) / SHOT_RATE
		var tone := (sin(ph) + 0.4 * sin(ph * 2.0) + 0.2 * sin(ph * 3.01)) * (0.75 + 0.25 * sin(trem_ph))
		var wind := _svf_band(svf, rng.randf_range(-1.0, 1.0), 200.0 + 2800.0 * u * u, 0.3, SHOT_RATE)
		var env := minf(1.0, t / 0.15) * (0.2 + 0.8 * u * u)
		out[i] = (tanh(tone * 0.8) * 0.7 + wind * 1.1) * env
	return _wav(_fade_tail(_normalize(out, 0.8), 0.04), SHOT_RATE)


## The jump into supercruise: a deep falling boom with a crack on top.
static func _sc_engage() -> AudioStreamWAV:
	var rng := _rng(37)
	var dur := 1.8
	var n := int(SHOT_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	var a := _lp_coef(600.0, SHOT_RATE)
	for i in n:
		var t := float(i) / SHOT_RATE
		var f := 28.0 + 70.0 * exp(-t * 3.0)
		ph += TAU * f / SHOT_RATE
		var boom := tanh(2.0 * sin(ph)) * exp(-t * 2.2)
		var white := rng.randf_range(-1.0, 1.0)
		lp += a * (white - lp)
		var rush := lp * 3.0 * exp(-t * 4.0)
		var crack := white * exp(-t * 60.0) * 0.5
		out[i] = (boom + rush + crack) * minf(1.0, t / 0.004)
	return _wav(_fade_tail(_normalize(out, 0.95), 0.1), SHOT_RATE)


## Dropping out of supercruise: a falling whoosh.
static func _sc_drop() -> AudioStreamWAV:
	var rng := _rng(41)
	var dur := 1.4
	var n := int(SHOT_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var svf := [0.0, 0.0]
	var ph := 0.0
	for i in n:
		var t := float(i) / SHOT_RATE
		var u := t / dur
		ph += TAU * (300.0 * pow(0.18, u)) / SHOT_RATE
		var wind := _svf_band(svf, rng.randf_range(-1.0, 1.0), 3000.0 * pow(0.05, u), 0.4, SHOT_RATE)
		var env := minf(1.0, t / 0.05) * exp(-t * 2.4)
		out[i] = (wind * 1.2 + sin(ph) * 0.5) * env
	return _wav(_fade_tail(_normalize(out, 0.8), 0.08), SHOT_RATE)


## Boost kicking in: a short rising rush.
static func _boost() -> AudioStreamWAV:
	var rng := _rng(43)
	var dur := 0.9
	var n := int(SHOT_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var svf := [0.0, 0.0]
	for i in n:
		var t := float(i) / SHOT_RATE
		var u := t / dur
		var wind := _svf_band(svf, rng.randf_range(-1.0, 1.0), 400.0 + 2100.0 * u, 0.4, SHOT_RATE)
		out[i] = wind * pow(sin(PI * u), 1.5)
	return _wav(_normalize(out, 0.75), SHOT_RATE)


## Docking clamps: a heavy clunk, then a smaller latch.
static func _clamp() -> AudioStreamWAV:
	var rng := _rng(53)
	var n := int(SHOT_RATE * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_hit(out, rng, 0.0, 1.0, 70.0, [212.0, 517.0, 1133.0, 1789.0])
	_add_hit(out, rng, 0.22, 0.45, 110.0, [389.0, 941.0, 1602.0, 2410.0])
	return _wav(_fade_tail(_normalize(out, 0.9), 0.05), SHOT_RATE)


## Clamps letting go: a clunk and a hiss of air.
static func _release() -> AudioStreamWAV:
	var rng := _rng(59)
	var n := int(SHOT_RATE * 1.3)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_hit(out, rng, 0.0, 0.7, 80.0, [233.0, 571.0, 1240.0])
	var lp := 0.0
	var a := _lp_coef(2500.0, SHOT_RATE)
	for i in n:
		var t := float(i) / SHOT_RATE
		var white := rng.randf_range(-1.0, 1.0)
		lp += a * (white - lp)
		out[i] += (white - lp) * minf(1.0, t / 0.01) * exp(-t * 3.0) * 0.5
	return _wav(_fade_tail(_normalize(out, 0.85), 0.08), SHOT_RATE)


## Hull hitting the station: a low thud with crunch and a ring of metal.
static func _impact() -> AudioStreamWAV:
	var rng := _rng(61)
	var n := int(SHOT_RATE * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_hit(out, rng, 0.0, 1.0, 48.0, [143.0, 377.0, 811.0, 1307.0])
	var lp := 0.0
	var a := _lp_coef(1500.0, SHOT_RATE)
	for i in n:
		var t := float(i) / SHOT_RATE
		lp += a * (rng.randf_range(-1.0, 1.0) - lp)
		out[i] += lp * 2.5 * exp(-t * 9.0)
	return _wav(_fade_tail(_normalize(out, 0.95), 0.08), SHOT_RATE)


## UI beeps: soft sine notes in a row.
static func _blip(notes: Array, note_len: float = 0.045) -> AudioStreamWAV:
	var n := int(SHOT_RATE * note_len * notes.size()) + 64
	var out := PackedFloat32Array()
	out.resize(n)
	var per := int(SHOT_RATE * note_len)
	for k in notes.size():
		var f: float = notes[k]
		for j in per:
			var t := float(j) / SHOT_RATE
			var env := minf(1.0, t / 0.003) * minf(1.0, (note_len - t) / 0.008)
			out[k * per + j] = (sin(TAU * f * t) + 0.2 * sin(TAU * 2.0 * f * t)) * env
	return _wav(_normalize(out, 0.6), SHOT_RATE)


## Notice chime: a quick rising arpeggio that rings out.
static func _chime() -> AudioStreamWAV:
	var notes := [880.0, 1318.5, 1760.0]
	var n := int(SHOT_RATE * 0.55)
	var out := PackedFloat32Array()
	out.resize(n)
	for k in notes.size():
		var f: float = notes[k]
		var start := int(SHOT_RATE * 0.06 * k)
		for i in range(start, n):
			var t := float(i - start) / SHOT_RATE
			var tri := asin(sin(TAU * f * t)) * (2.0 / PI)
			out[i] += tri * minf(1.0, t / 0.004) * exp(-t * 9.0) * 0.5
	return _wav(_fade_tail(_normalize(out, 0.55), 0.03), SHOT_RATE)


## Warning: two low alternating tones, square-ish.
static func _warn() -> AudioStreamWAV:
	var n := int(SHOT_RATE * 0.6)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SHOT_RATE
		var f := 587.3 if fmod(t, 0.3) < 0.15 else 440.0
		var seg := fmod(t, 0.15)
		var env := minf(1.0, seg / 0.005) * minf(1.0, (0.15 - seg) / 0.01)
		out[i] = tanh(3.0 * sin(TAU * f * t)) * env
	return _wav(_normalize(out, 0.5), SHOT_RATE)


static func _honk() -> AudioStreamWAV:
	var n := int(SHOT_RATE * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SHOT_RATE
		var f := lerpf(165.0, 82.0, minf(1.0, t / 0.55))
		var env := minf(1.0, t / 0.025) * exp(-t * 3.4)
		out[i] = tanh(1.8 * (sin(TAU * f * t) + 0.45 * sin(TAU * f * 1.5 * t))) * env
	return _wav(_fade_tail(_normalize(out, 0.8), 0.06), SHOT_RATE)


static func _probe() -> AudioStreamWAV:
	var n := int(SHOT_RATE * 0.35)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SHOT_RATE
		var f := lerpf(420.0, 1480.0, minf(1.0, t / 0.22))
		var env := minf(1.0, t / 0.006) * exp(-t * 9.0)
		out[i] = sin(TAU * f * t) * env
	return _wav(_fade_tail(_normalize(out, 0.65), 0.03), SHOT_RATE)


static func _cannon() -> AudioStreamWAV:
	var rng := _rng(77)
	var n := int(SHOT_RATE * 0.16)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SHOT_RATE
		var f := lerpf(210.0, 58.0, minf(1.0, t / 0.08))
		var thud := sin(TAU * f * t) * exp(-t * 24.0)
		var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 48.0) * 0.7
		out[i] = tanh(1.6 * (thud + crack))
	return _wav(_fade_tail(_normalize(out, 0.85), 0.02), SHOT_RATE)


static func _missile() -> AudioStreamWAV:
	var rng := _rng(89)
	var n := int(SHOT_RATE * 0.65)
	var out := PackedFloat32Array()
	out.resize(n)
	var svf := [0.0, 0.0]
	for i in n:
		var t := float(i) / SHOT_RATE
		var cutoff := lerpf(420.0, 2200.0, minf(1.0, t / 0.3))
		var hiss := _svf_band(svf, rng.randf_range(-1.0, 1.0), cutoff, 0.4, SHOT_RATE)
		var env := minf(1.0, t / 0.015) * exp(-t * 3.8)
		out[i] = (hiss + 0.3 * sin(TAU * 130.0 * t)) * env
	return _wav(_fade_tail(_normalize(out, 0.8), 0.05), SHOT_RATE)


static func _chaff() -> AudioStreamWAV:
	var rng := _rng(95)
	var n := int(SHOT_RATE * 0.28)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SHOT_RATE
		var ping := sin(TAU * 2450.0 * t) * 0.25 + sin(TAU * 3120.0 * t) * 0.15
		out[i] = (rng.randf_range(-1.0, 1.0) * 0.7 + ping) * exp(-t * 14.0)
	return _wav(_fade_tail(_normalize(out, 0.7), 0.03), SHOT_RATE)


# --- Building blocks --------------------------------------------------------------------

## A struck metal part: a low thud, a set of inharmonic ringing modes and a click of noise.
static func _add_hit(out: PackedFloat32Array, rng: RandomNumberGenerator, at_s: float, gain: float,
		thud_hz: float, modes: Array) -> void:
	var start := int(at_s * SHOT_RATE)
	for i in range(start, out.size()):
		var t := float(i - start) / SHOT_RATE
		var s := sin(TAU * thud_hz * t) * exp(-t * 14.0)
		for m in modes.size():
			var f: float = modes[m]
			s += sin(TAU * f * t) * exp(-t * (9.0 + 6.0 * m)) * (0.5 / (1.0 + m))
		s += rng.randf_range(-1.0, 1.0) * exp(-t * 90.0) * 0.6
		out[i] += s * gain * minf(1.0, t / 0.001)


static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


## One-pole low-pass coefficient.
static func _lp_coef(cutoff_hz: float, rate: int) -> float:
	return 1.0 - exp(-TAU * cutoff_hz / rate)


## State-variable band-pass, one sample. state = [low, band]; q is damping (lower rings more).
static func _svf_band(state: Array, x: float, cutoff_hz: float, q: float, rate: int) -> float:
	var f := 2.0 * sin(PI * minf(cutoff_hz, rate * 0.2) / rate)
	var low: float = state[0] + f * float(state[1])
	var high := x - low - q * float(state[1])
	var band: float = state[1] + f * high
	state[0] = low
	state[1] = band
	return band


## Fold the extra xf samples past n back over the start, so the loop joins without a click.
static func _loop_crossfade(raw: PackedFloat32Array, n: int, xf: int) -> PackedFloat32Array:
	var out := raw.slice(0, n)
	for i in xf:
		var w := float(i) / xf
		out[i] = raw[n + i] * sqrt(1.0 - w) + raw[i] * sqrt(w)
	return out


static func _normalize(buf: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for v in buf:
		m = maxf(m, absf(v))
	if m < 1e-6:
		return buf
	var g := peak / m
	for i in buf.size():
		buf[i] *= g
	return buf


static func _fade_tail(buf: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	var k := mini(buf.size(), int(seconds * SHOT_RATE))
	for i in k:
		buf[buf.size() - 1 - i] *= float(i) / k
	return buf


static func _wav(samples: PackedFloat32Array, rate: int, loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


# --- Auto-Dock Waltz ("Voices of Spring" / Frühlingsstimmen, Op. 410) & Station SFX -----

static func _midi_hz(m: int) -> float:
	return 440.0 * pow(2.0, float(m - 69) / 12.0)


## 16-bar 3/4 Viennese waltz synth inspired by Johann Strauss II's "Voices of Spring" (Bb major).
## Seamless looping AudioStreamWAV rendered once at LOOP_RATE for Auto-Dock guidance.
static func _voices_of_spring() -> AudioStreamWAV:
	var beat_s := 0.345  # ~174 BPM 3/4 waltz pulse
	var bars := 16
	var total_beats := bars * 3
	var total_s := float(total_beats) * beat_s
	var n := int(roundf(total_s * float(LOOP_RATE)))
	var buf := PackedFloat32Array()
	buf.resize(n)

	# Melody events: [start_beat, dur_beats, midi_note] (Bb major soaring waltz theme)
	var melody := [
		# Bars 1-2: rising Bb major triad arpeggio -> soaring F5
		[0.0, 1.0, 70], [1.0, 1.0, 74], [2.0, 1.0, 77],
		[3.0, 2.5, 82], [5.5, 0.5, 81],
		# Bars 3-4: graceful chromatic turn around G5 -> F5 -> Eb5 -> D5
		[6.0, 1.0, 79], [7.0, 1.0, 77], [8.0, 1.0, 75],
		[9.0, 2.0, 74], [11.0, 1.0, 72],
		# Bars 5-6: dominant F7 answer (C5 -> D5 -> C5 -> Bb4 -> A4)
		[12.0, 1.0, 72], [13.0, 1.0, 74], [14.0, 1.0, 72],
		[15.0, 2.0, 70], [17.0, 1.0, 69],
		# Bars 7-8: joyful climb back to tonic Bb
		[18.0, 1.0, 65], [19.0, 1.0, 69], [20.0, 1.0, 72],
		[21.0, 2.0, 74], [23.0, 1.0, 77],
		# Bars 9-10: sparkling Eb subdominant lift
		[24.0, 1.5, 79], [25.5, 0.5, 81], [26.0, 1.0, 82],
		[27.0, 2.0, 79], [29.0, 1.0, 75],
		# Bars 11-12: radiant Bb return
		[30.0, 1.0, 74], [31.0, 1.0, 77], [32.0, 1.0, 82],
		[33.0, 2.0, 77], [35.0, 1.0, 74],
		# Bars 13-14: sweeping F7 cadence
		[36.0, 1.0, 75], [37.0, 1.0, 74], [38.0, 1.0, 72],
		[39.0, 2.0, 69], [41.0, 1.0, 72],
		# Bars 15-16: warm tonic resolution + pickup into Bar 1
		[42.0, 3.0, 70],
		[45.0, 2.0, 70], [47.0, 1.0, 65],
	]

	# Classic waltz oom-pah-pah chords per bar: [bass_midi, chord_m1, chord_m2, chord_m3]
	var chords := [
		[46, 58, 62, 65], [46, 58, 62, 65], [41, 57, 60, 63], [41, 57, 60, 63],
		[41, 57, 60, 63], [41, 57, 60, 63], [46, 58, 62, 65], [46, 58, 62, 65],
		[51, 58, 63, 67], [51, 58, 63, 67], [46, 58, 62, 65], [46, 58, 62, 65],
		[41, 57, 60, 63], [41, 57, 60, 63], [46, 58, 62, 65], [41, 57, 60, 63],
	]

	# Render warm string/music-box melody
	for ev: Array in melody:
		var t0 := float(ev[0]) * beat_s
		var dur := float(ev[1]) * beat_s
		var hz := _midi_hz(int(ev[2]))
		var i0 := clampi(int(t0 * LOOP_RATE), 0, n - 1)
		var i1 := clampi(int((t0 + dur + 0.12) * LOOP_RATE), 0, n)
		for i in range(i0, i1):
			var lt := float(i - i0) / float(LOOP_RATE)
			var env := minf(1.0, lt / 0.025) * exp(-maxf(0.0, lt - dur * 0.65) * 4.5)
			if lt > dur:
				env *= exp(-(lt - dur) * 14.0)
			var vib := 1.0 + 0.004 * sin(TAU * 5.2 * lt)
			var ph := TAU * hz * vib * lt
			var sig := sin(ph) * 0.68 + sin(ph * 2.0) * 0.24 + sin(ph * 3.0) * 0.08
			buf[i] += sig * env * 0.34

	# Render oom-pah-pah accompaniment (beat 0 = cello bass, beats 1 & 2 = pizzicato/harp triad)
	for b in bars:
		var ch: Array = chords[b]
		var bar_t := float(b * 3) * beat_s
		# Beat 1: warm cello bass
		var b0 := clampi(int(bar_t * LOOP_RATE), 0, n - 1)
		var b1 := clampi(int((bar_t + beat_s * 1.1) * LOOP_RATE), 0, n)
		var bhz := _midi_hz(int(ch[0]))
		for i in range(b0, b1):
			var lt := float(i - b0) / float(LOOP_RATE)
			var env := minf(1.0, lt / 0.015) * exp(-lt * 4.2)
			var ph := TAU * bhz * lt
			buf[i] += (sin(ph) * 0.75 + sin(ph * 2.0) * 0.25) * env * 0.30
		# Beats 2 & 3: light waltz chord pulses
		for sub in [1, 2]:
			var st := bar_t + float(sub) * beat_s
			var s0 := clampi(int(st * LOOP_RATE), 0, n - 1)
			var s1 := clampi(int((st + beat_s * 0.72) * LOOP_RATE), 0, n)
			for i in range(s0, s1):
				var lt := float(i - s0) / float(LOOP_RATE)
				var env := minf(1.0, lt / 0.012) * exp(-lt * 9.0)
				var chord_s := 0.0
				for k in range(1, 4):
					chord_s += sin(TAU * _midi_hz(int(ch[k])) * lt)
				buf[i] += chord_s * env * 0.085

	return _wav(_normalize(buf, 0.72), LOOP_RATE, true)


## Crisp VHF / subspace radio squelch crackle + soft roger chirp.
static func _radio_squelch() -> AudioStreamWAV:
	var n := int(0.28 * SHOT_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4109
	var st := [0.0, 0.0]
	for i in n:
		var t := float(i) / float(SHOT_RATE)
		var nz := _svf_band(st, rng.randf_range(-1.0, 1.0), 2100.0, 0.35, SHOT_RATE)
		var burst := exp(-t * 14.0) if t < 0.14 else exp(-(t - 0.14) * 24.0) * 0.55
		var chirp := sin(TAU * 1860.0 * t) * exp(-absf(t - 0.18) * 55.0) * 0.45
		buf[i] = nz * burst * 0.65 + chirp
	return _wav(_fade_tail(_normalize(buf, 0.65), 0.03), SHOT_RATE)


## Heavy hydraulic hangar pad descent hiss + mechanical deck-lock clunk.
static func _pad_hydraulic() -> AudioStreamWAV:
	var n := int(1.45 * SHOT_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731
	var st := [0.0, 0.0]
	for i in n:
		var t := float(i) / float(SHOT_RATE)
		var sweep_hz := lerpf(980.0, 260.0, clampf(t / 1.15, 0.0, 1.0))
		var hiss := _svf_band(st, rng.randf_range(-1.0, 1.0), sweep_hz, 0.45, SHOT_RATE)
		var motor := sin(TAU * lerpf(88.0, 54.0, clampf(t / 1.2, 0.0, 1.0)) * t) * 0.45
		var env := minf(1.0, t / 0.12) * (1.0 - smoothstep(1.05, 1.35, t))
		var clunk := 0.0
		if t >= 1.12:
			var ct := t - 1.12
			clunk = (sin(TAU * 62.0 * ct) * 0.8 + sin(TAU * 145.0 * ct) * 0.35) * exp(-ct * 16.0)
		buf[i] = (hiss * 0.55 + motor) * env + clunk * 0.9
	return _wav(_fade_tail(_normalize(buf, 0.80), 0.05), SHOT_RATE)


## Warm starport two-tone elevator ding (E5 -> C#5).
static func _elevator_chime() -> AudioStreamWAV:
	var n := int(0.75 * SHOT_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var notes := [[0.0, 659.25], [0.22, 554.37]]
	for note: Array in notes:
		var t0 := float(note[0])
		var hz := float(note[1])
		var i0 := int(t0 * SHOT_RATE)
		for i in range(i0, n):
			var lt := float(i - i0) / float(SHOT_RATE)
			var env := minf(1.0, lt / 0.008) * exp(-lt * 5.8)
			buf[i] += (sin(TAU * hz * lt) * 0.72 + sin(TAU * hz * 2.0 * lt) * 0.22 + sin(TAU * hz * 3.0 * lt) * 0.06) * env * 0.55
	return _wav(_fade_tail(_normalize(buf, 0.72), 0.04), SHOT_RATE)
