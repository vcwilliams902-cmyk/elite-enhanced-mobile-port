extends SceneTree

## Headless check for the procedural sounds: every recipe renders, is not silent or clipped,
## loops join without a jump, and the whole set bakes fast enough for a phone.
## With a folder after --, also writes each sound there as a .wav to listen to.
## Run: godot --headless --path <project> --script res://tests/sfx_synth_test.gd [-- <out_dir>]

const MAX_BAKE_MS := 4000.0

var failures := 0


func _initialize() -> void:
	var out_dir := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var total_ms := 0.0
	for sound in SfxSynth.NAMES:
		var t0 := Time.get_ticks_usec()
		var w := SfxSynth.make(sound)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		total_ms += ms
		if w == null:
			_check(sound + " renders", false, "null")
			continue
		var n := w.data.size() / 2
		var peak := 0
		for i in n:
			peak = maxi(peak, absi(w.data.decode_s16(i * 2)))
		_check(sound + " has sound", peak > 3000, "peak %d" % peak)
		_check(sound + " is not clipped", peak < 32700, "peak %d" % peak)
		if w.loop_mode == AudioStreamWAV.LOOP_FORWARD:
			# The seam may step no further than the sound already steps between neighbours.
			var max_step := 0
			for i in range(1, n):
				max_step = maxi(max_step, absi(w.data.decode_s16(i * 2) - w.data.decode_s16((i - 1) * 2)))
			var jump := absi(w.data.decode_s16(0) - w.data.decode_s16((n - 1) * 2))
			_check(sound + " loop joins", jump <= max_step + 200, "seam %d, largest step %d" % [jump, max_step])
		print("  %-14s %6.2f s  %6.1f ms" % [sound, float(n) / w.mix_rate, ms])
		if out_dir != "":
			w.save_to_wav(out_dir.path_join(sound + ".wav"))
	print("  total bake %.0f ms" % total_ms)
	_check("bake time", total_ms < MAX_BAKE_MS, "%.0f ms" % total_ms)
	print("SUMMARY: %s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures > 0 else 0)


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: %s (%s)" % [label, detail])
