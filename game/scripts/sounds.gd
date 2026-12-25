class_name Sounds
extends Node3D
## Everything the player hears. The core computes the sounds, this script decides when and where they play.

const VOICES := 14
## Loudness in decibels; single sounds share one peak, loops share one average level.
const LEVEL := {
	"step_salt": -13.0, "step_clay": -14.0, "step_wood": -15.0, "step_tile": -14.0, "step_wet": -19.0, "step_claws": -20.0,
	"shot": -3.0, "swing": -11.0, "spit": -7.0, "bite": -7.0, "hit_soft": -5.0, "hit_shell": -5.0, "miss": -10.0,
	"wake_gnawer": -8.0, "wake_spitter": -11.0, "death_gnawer": -6.0, "death_spitter": -7.0, "death_hero": -5.0, "guard": -13.0, "heal": -11.0,
	"fight_start": -7.0, "fight_won": -13.0, "fight_lost": -11.0, "turn": -21.0, "news": -18.0,
	"click": -20.0, "cloth": -20.0, "take": -15.0, "salt": -19.0,
	"wind": -15.0, "storm": -6.0, "rain": -9.0, "rain_roof": -7.0, "night": -19.0,
	"pump": -6.0, "fire": -5.0, "water": -5.0, "mill": -7.0,
}
const SILENT := -60.0

var volume := 0.7
var muted := false
static var played := {} # how many times each sound was started, for the checks
var settings := "user://settings.cfg" # empty: remember nothing

var _world: World
var _sky: Sky3
var _fight: Fight
var _effects: Effects
var _ear := AudioListener3D.new()
var _spots: Array[AudioStreamPlayer3D] = []
var _flat: Array[AudioStreamPlayer] = []
var _weather := {} # loop name -> player heard everywhere
var _sources: Array[Dictionary] = [] # loops that stand somewhere: player, name, room
var _shore: PackedVector2Array
var _last := {} # name -> [take, time]
var _look := 0.0
static var _bank := {} # name -> takes; computed once, a restart of the scene keeps it
var _task := -1
var _made := {}

func setup(world: World, sky: Sky3, fight: Fight, effects: Effects, people: People, bag: Bag) -> void:
	_world = world
	_sky = sky
	_fight = fight
	_effects = effects
	_build_buses()
	add_child(_ear)
	_ear.make_current()
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		_place_voice(voice, "Effects")
		_spots.append(voice)
	for i in 6:
		var voice := AudioStreamPlayer.new()
		voice.bus = "Interface"
		add_child(voice)
		_flat.append(voice)
	fight.heard.connect(play)
	for actor in fight.actors:
		actor.stepped.connect(_step)
	people.ui.announced.connect(play)
	for window: CanvasItem in [people.ui.journal, bag.ui.bag, bag.ui.search]:
		window.visibility_changed.connect(play.bind("cloth"))
	for button: BaseButton in get_tree().root.find_children("*", "BaseButton", true, false):
		_listen_to(button)
	get_tree().node_added.connect(_listen_to)
	load_settings()
	if _bank.is_empty():
		_task = WorkerThreadPool.add_task(_compute, false, "sounds")
	else:
		_begin()

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)

## Stops everything; the mixer lets go of the sounds a moment later.
func silence() -> void:
	set_process(false)
	for player in find_children("*", "", true, false):
		if player is AudioStreamPlayer or player is AudioStreamPlayer3D:
			player.stop()

## Runs beside the game, about a second of work for one core.
func _compute() -> void:
	for info: Dictionary in AshMap.sound_list():
		var takes: Array[AudioStreamWAV] = []
		for i: int in info["variants"]:
			var wave := AudioStreamWAV.new()
			wave.format = AudioStreamWAV.FORMAT_16_BITS
			wave.mix_rate = AshMap.sound_rate()
			wave.data = AshMap.sound(info["name"], i)
			if info["loop"]:
				wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wave.loop_end = wave.data.size() / 2
			takes.append(wave)
		_made[info["name"]] = takes

## Game sounds meet in one bus, which the checks can record; the player's volume comes after it.
func _build_buses() -> void:
	if AudioServer.get_bus_index("Game") >= 0:
		return
	for title: String in ["Game", "Outside", "Effects", "Interface"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, title)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master" if title == "Game" else "Game")
	var walls := AudioEffectLowPassFilter.new()
	walls.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Outside"), walls)
	# Rooms answer with a short, dull echo.
	var echo := AudioEffectReverb.new()
	echo.room_size = 0.22
	echo.damping = 0.75
	echo.spread = 0.6
	echo.hipass = 0.15
	echo.predelay_msec = 12.0
	echo.predelay_feedback = 0.1
	echo.wet = 0.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Effects"), echo)
	var ceiling := AudioEffectHardLimiter.new()
	ceiling.ceiling_db = -1.0
	ceiling.pre_gain_db = 7.0 # the table above leaves room for many sounds at once
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Game"), ceiling)

func _place_voice(voice: AudioStreamPlayer3D, bus: String) -> void:
	voice.bus = bus
	voice.unit_size = 9.0
	voice.max_distance = 60.0
	voice.max_db = 2.0
	voice.panning_strength = 0.7
	voice.attenuation_filter_cutoff_hz = 20500.0
	add_child(voice)

## Weather is heard everywhere, stoves, pumps and mills stand where the map has them.
func _begin() -> void:
	for kind: String in ["wind", "storm", "rain", "rain_roof", "night"]:
		var player := AudioStreamPlayer.new()
		player.bus = "Effects" if kind == "rain_roof" else "Outside"
		player.stream = _bank[kind][0]
		player.volume_db = SILENT
		add_child(player)
		_weather[kind] = player
	var pumps := {}
	for prop: Dictionary in _world.map.props():
		var at: Vector2 = prop["at"]
		match prop["kind"]:
			"chimney":
				var room := _world.room_at(at, 1.5)
				if room >= 0:
					var inside: Rect2 = _world.room(room).grow(-1.0)
					_source("fire", at.clamp(inside.position, inside.end), 0.6, room)
			"tank":
				var room := _world.room_at(at)
				if not pumps.has(room): # one engine drives all tanks of a room
					pumps[room] = true
					_source("pump", at, 0.8, room)
			"windmill":
				_source("mill", at, 5.0, -1)
	_shore = _effects.brine()
	if not _shore.is_empty():
		_source("water", _shore[0], 0.0, -1)

func _source(kind: String, at: Vector2, height: float, room: int) -> void:
	var player := AudioStreamPlayer3D.new()
	_place_voice(player, "Outside" if room < 0 else "Effects")
	player.unit_size = 5.0
	player.max_distance = 26.0
	player.stream = _bank[kind][0]
	player.volume_db = SILENT
	player.position = Vector3(at.x, height, at.y)
	_sources.append({ "player": player, "name": kind, "room": room })

func _process(delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_bank = _made
		_begin()
	if _weather.is_empty():
		return
	var room := _world.room_at(_fight.hero().ground_position())
	var under := _world.under_roof()
	var wind := _sky.wind()
	var rain := _sky.rainfall()
	var filter := AudioServer.get_bus_effect(AudioServer.get_bus_index("Outside"), 0) as AudioEffectLowPassFilter
	filter.cutoff_hz = 20000.0 * pow(0.05, under)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Outside"), -5.0 * under)
	(AudioServer.get_bus_effect(AudioServer.get_bus_index("Effects"), 0) as AudioEffectReverb).wet = 0.16 * under
	var storm := smoothstep(1.9, 3.8, wind)
	_loop(_weather["wind"], "wind", clampf(0.55 + 0.30 * (wind - 1.0), 0.0, 1.0) * (1.0 - 0.6 * storm), delta)
	_loop(_weather["storm"], "storm", storm, delta)
	_loop(_weather["rain"], "rain", rain, delta)
	_loop(_weather["rain_roof"], "rain_roof", rain * under, delta)
	# Insects stay quiet in the rain and in strong wind.
	_loop(_weather["night"], "night", _sky.night() * (1.0 - rain) * (1.0 - smoothstep(1.4, 2.4, wind)), delta)
	for source in _sources:
		# Through a wall only a little of a stove is left.
		var open: float = 1.0 if source["room"] < 0 or source["room"] == room else 0.16
		_loop(source["player"], source["name"], open, delta)
	_look -= delta
	if _look <= 0.0 and not _shore.is_empty():
		_look = 0.3
		var here := Vector2(_ear.position.x, _ear.position.z)
		var best := _shore[0]
		for spot in _shore:
			if spot.distance_squared_to(here) < best.distance_squared_to(here):
				best = spot
		_sources.back()["player"].position = Vector3(best.x, 0.0, best.y)

func _loop(player: Node, kind: String, share: float, delta: float) -> void:
	var goal := maxf(LEVEL[kind] + linear_to_db(maxf(share, 0.0001)), SILENT)
	player.volume_db = lerpf(player.volume_db, goal, 1.0 - exp(-4.0 * delta))
	var wanted: bool = player.volume_db > SILENT + 5.0
	if wanted and not player.playing:
		# Not from the beginning, or several mills would creak as one.
		player.play(randf() * player.stream.get_length())
		played[kind] = played.get(kind, 0) + 1
	elif not wanted and player.playing:
		player.stop()

## The ear hangs over the middle of the screen, higher when the camera is far.
func follow(focus: Vector3, yaw: float, zoom: float) -> void:
	_ear.position = focus + Vector3(0, 1.0 + zoom * 0.28, 0)
	_ear.rotation_degrees = Vector3(0, yaw, 0)

## Without a place the sound belongs to the interface.
func play(kind: String, at := Vector3.INF, softer := 0.0, pitch := 1.0) -> void:
	if not _bank.has(kind):
		if not _bank.is_empty():
			push_error("no such sound: " + kind)
		return
	var now := Time.get_ticks_msec()
	var before: Array = _last.get(kind, [-1, -1000])
	if now - int(before[1]) < 45:
		return
	var takes: Array = _bank[kind]
	var take := randi() % takes.size()
	if take == before[0]:
		take = (take + 1) % takes.size()
	_last[kind] = [take, now]
	played[kind] = played.get(kind, 0) + 1
	var voice: Node
	if at == Vector3.INF:
		voice = _free_voice(_flat)
	else:
		voice = _free_voice(_spots)
		voice.position = at
		voice.pitch_scale = pitch * randf_range(0.94, 1.06)
	voice.stream = takes[take]
	voice.volume_db = LEVEL[kind] - softer
	voice.play()

func _free_voice(voices: Array) -> Node:
	var oldest: Node = voices[0]
	for voice: Node in voices:
		if not voice.playing:
			return voice
		if voice.get_playback_position() > oldest.get_playback_position():
			oldest = voice
	return oldest

func _step(actor: Actor, side: float) -> void:
	if actor is Creature:
		play("step_claws", actor.position)
		return
	var ground := _effects.surface(actor.ground_position())
	# No two steps are equally heavy, and the two boots are not quite the same.
	var softer := randf_range(0.0, 2.5) + (0.0 if actor.running else 3.5)
	var pitch := (1.05 if actor.running else 0.97) + 0.02 * side
	play("step_" + ground, actor.position, softer, pitch)
	if ground in ["salt", "clay"] and _sky.wetness() > 0.4:
		play("step_wet", actor.position, softer)

func _listen_to(node: Node) -> void:
	if node is BaseButton and not node.pressed.is_connected(_clicked):
		node.pressed.connect(_clicked)

func _clicked() -> void:
	play("click")

# ---- volume ----

func change_volume(step: float) -> void:
	volume = clampf(snappedf(volume + step, 0.1), 0.0, 1.0)
	muted = false
	_apply_volume()
	play("click")

func toggle_mute() -> void:
	muted = not muted
	_apply_volume()

func describe() -> String:
	return "выкл" if muted or volume <= 0.0 else "%d%%" % roundi(volume * 100.0)

func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume * volume, 0.0001))) # squared: even steps to the ear
	AudioServer.set_bus_mute(0, muted or volume <= 0.0)
	if settings:
		var file := ConfigFile.new()
		file.load(settings)
		file.set_value("sound", "volume", volume)
		file.set_value("sound", "muted", muted)
		file.save(settings)

func load_settings() -> void:
	var file := ConfigFile.new()
	if settings and file.load(settings) == OK:
		volume = clampf(float(file.get_value("sound", "volume", volume)), 0.0, 1.0)
		muted = bool(file.get_value("sound", "muted", muted))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume * volume, 0.0001)))
	AudioServer.set_bus_mute(0, muted or volume <= 0.0)
