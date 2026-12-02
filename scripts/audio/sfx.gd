extends Node

## Sfx autoload: one place to play the procedural sounds from SfxSynth.
## Sounds are made the first time they are asked for and kept. Buses:
##   Ship - engines and ship one-shots; a low-pass muffles it when you are walking inside
##   UI   - beeps and chimes, never muffled

const POOL_SIZE := 12
const SHIP_BUS := "Ship"
const UI_BUS := "UI"
const MUFFLE_OPEN_HZ := 20000.0
const MUFFLE_CLOSED_HZ := 650.0

var _cache: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _ship_lp: AudioEffectLowPassFilter = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ship_lp = AudioEffectLowPassFilter.new()
	_ship_lp.cutoff_hz = MUFFLE_OPEN_HZ
	_ensure_bus(SHIP_BUS, [_ship_lp])
	_ensure_bus(UI_BUS, [])
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "SfxVoice%d" % i
		add_child(p)
		_pool.append(p)


const AUDIO_ASSET_DIR := "res://assets/audio/"


func stream(sound: String) -> AudioStream:
	if not _cache.has(sound):
		var loaded: AudioStream = null
		for ext: String in [".ogg", ".wav"]:
			var path := AUDIO_ASSET_DIR + sound + ext
			if ResourceLoader.exists(path):
				loaded = load(path) as AudioStream
				if loaded != null:
					break
		_cache[sound] = loaded if loaded != null else SfxSynth.make(sound)
	return _cache[sound]


## Make a list of sounds now, so the first play does not stall a frame.
func warm(sounds: Array) -> void:
	for s in sounds:
		stream(String(s))


func play(sound: String, volume_db: float = 0.0, pitch: float = 1.0, bus: String = SHIP_BUS) -> AudioStreamPlayer:
	var s := stream(sound)
	if s == null:
		return null
	var p := _free_voice()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.bus = bus
	p.play()
	return p


func ui(sound: String = "blip", volume_db: float = -12.0) -> void:
	play(sound, volume_db, 1.0, UI_BUS)


## 0 = open (at the helm), 1 = muffled through the hull (walking about inside).
func set_ship_muffle(amount: float) -> void:
	if _ship_lp != null:
		_ship_lp.cutoff_hz = lerpf(MUFFLE_OPEN_HZ, MUFFLE_CLOSED_HZ, pow(clampf(amount, 0.0, 1.0), 0.5))


func _free_voice() -> AudioStreamPlayer:
	for i in _pool.size():
		var p := _pool[(_next + i) % _pool.size()]
		if not p.playing:
			_next = (_next + i + 1) % _pool.size()
			return p
	# All busy: take the oldest
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	return p


func _ensure_bus(bus_name: String, effects: Array) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	for e in effects:
		AudioServer.add_bus_effect(idx, e)
