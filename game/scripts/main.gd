extends Node3D
## Viewer: camera, mouse, keyboard, on-screen help and the benchmark mode.

const PITCH := 38.0
const QUALITY := ["низкое", "среднее", "высокое", "предельное"]

var world := World.new()
var sky := Sky3.new()
var fight := Fight.new()
var people := People.new()
var bag := Bag.new()
var hero: Walker
var effects := Effects.new()
var sounds := Sounds.new()
var camera := Camera3D.new()
var marker := MeshInstance3D.new()
var label := Label.new()

var yaw := 32.0
var yaw_goal := 32.0
var zoom := 18.0
var zoom_goal := 18.0
var focus := Vector3.ZERO
var following := true
var help := true

func _ready() -> void:
	add_child(world)
	var error := world.load_map(_argument("--map", "res://maps/salt_station.ashmap"))
	if error:
		push_error(error)
		OS.alert(error, "Ashgrid")
		get_tree().quit(1)
		return
	add_child(sky)
	sky.setup(world)
	add_child(fight)
	error = fight.setup(world, camera, int(_argument("--seed", str(randi() | 1))))
	if error:
		push_error(error)
		OS.alert(error, "Ashgrid")
		get_tree().quit(1)
		return
	hero = fight.hero()
	add_child(effects)
	effects.setup(world, sky, fight)
	add_child(people)
	people.setup(fight, camera, world)
	add_child(bag)
	bag.setup(fight, people, camera)
	add_child(sounds)
	if not OS.get_cmdline_user_args().is_empty():
		sounds.settings = ""
	sounds.setup(world, sky, fight, effects, people, bag)
	focus = hero.position
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 1.0
	camera.far = 160.0
	add_child(camera)
	_build_marker()
	_build_label()
	# Medium holds 60 frames on the baseline machine with integrated graphics; F2-F5 change it.
	var discrete := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
	sky.set_quality(2 if discrete else 1, get_viewport())
	_update_camera(1.0)
	# Automatic checks keep a steady sky, so that their pictures and numbers can be compared.
	sky.changing = OS.get_cmdline_user_args().is_empty()
	# A check must not catch what the person at the computer is typing elsewhere.
	for key: String in ["--bench", "--frames", "--tour", "--duel", "--story", "--loot", "--vest", "--figures", "--cost", "--listen", "--gait"]:
		if OS.get_cmdline_user_args().has(key) and not OS.get_cmdline_user_args().has("--focus"):
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
			AudioServer.set_bus_mute(0, true)
	if OS.get_cmdline_user_args().has("--bench"):
		_bench()
	elif OS.get_cmdline_user_args().has("--cost"):
		_cost()
	elif OS.get_cmdline_user_args().has("--frames"):
		_frames()
	elif _argument("--listen", ""):
		_listen(_argument("--listen", ""))
	elif _argument("--tour", ""):
		_tour(_argument("--tour", ""))
	elif _argument("--gait", ""):
		_gait(_argument("--gait", ""))
	elif _argument("--figures", ""):
		_figures(_argument("--figures", ""))
	elif _argument("--duel", ""):
		_duel(_argument("--duel", ""))
	elif _argument("--loot", ""):
		_loot(_argument("--loot", ""))
	elif _argument("--vest", ""):
		_vest(_argument("--vest", ""))
	elif _argument("--story", ""):
		_story(_argument("--story", ""))

func _quit(code := 0) -> void:
	if not OS.get_cmdline_user_args().is_empty():
		print("SOUNDS ", " ".join(sounds.played.keys()))
	sounds.silence()
	await get_tree().create_timer(0.35, true, false, true).timeout
	get_tree().quit(code)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		print("QUIT by closing the window")

func _argument(key: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _build_marker() -> void:
	var ring := CylinderMesh.new()
	ring.top_radius = 0.5 / cos(PI / 6.0)
	ring.bottom_radius = ring.top_radius
	ring.height = 0.02
	ring.radial_segments = 6
	ring.rings = 0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	marker.mesh = ring
	marker.material_override = material
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker)

func _build_label() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	label.position = Vector2(16, 12)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)

func ground_under(screen: Vector2) -> Vector2:
	return World.ground_under(camera, screen)

func walk_to(target: Vector2, run := false) -> bool:
	if fight.busy or fight.over or fight.game.in_combat() or people.talking():
		return false
	people.forget()
	bag.forget()
	var path := fight.game.peace_path(hero.next_stop(), target)
	if path.is_empty():
		return false
	hero.running = run
	hero.follow(path)
	following = true
	return true

func _unhandled_input(event: InputEvent) -> void:
	if people.handle(event) or bag.handle(event):
		return
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_click(event.position, event.double_click or event.shift_pressed)
			MOUSE_BUTTON_WHEEL_UP:
				zoom_goal = maxf(zoom_goal / 1.12, 7.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				zoom_goal = minf(zoom_goal * 1.12, 48.0)
	elif event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
		following = false
		focus -= _on_ground(event.relative) * zoom / get_viewport().get_visible_rect().size.y
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_Q: yaw_goal -= 30.0
			KEY_E: yaw_goal += 30.0
			KEY_SPACE: following = true
			KEY_T: sky.hour += 1.5
			KEY_Y: sky.next_weather()
			KEY_1, KEY_2: fight.choose_weapon(event.physical_keycode - KEY_1)
			KEY_G: fight.guard()
			KEY_J:
				bag.close_bag()
				people.toggle_journal()
			KEY_I:
				people.ui.journal.visible = false
				bag.toggle()
			KEY_H: fight.heal()
			KEY_ENTER, KEY_KP_ENTER: fight.end_turn()
			KEY_R:
				if fight.over:
					get_tree().reload_current_scene()
			KEY_F2, KEY_F3, KEY_F4, KEY_F5: sky.set_quality(event.physical_keycode - KEY_F2, get_viewport())
			KEY_F1: help = not help
			KEY_M: sounds.toggle_mute()
			KEY_MINUS, KEY_KP_SUBTRACT: sounds.change_volume(-0.1)
			KEY_EQUAL, KEY_KP_ADD: sounds.change_volume(0.1)
			KEY_F11:
				var full := get_window().mode == Window.MODE_FULLSCREEN
				get_window().mode = Window.MODE_WINDOWED if full else Window.MODE_FULLSCREEN
			KEY_ESCAPE:
				print("QUIT by Esc")
				_quit()

func _click(screen: Vector2, run: bool) -> void:
	var foe := fight.foe_at(screen)
	if fight.players_turn():
		following = true
		if foe >= 0:
			fight.attack(foe)
		else:
			fight.walk(fight.hex_under(screen))
	elif foe < 0 or not fight.ambush(foe):
		var person := people.person_at(screen)
		var container := bag.container_at(screen) if person < 0 else -1
		if person >= 0 and people.approach(person, run):
			bag.forget()
			following = true
		elif container >= 0 and bag.approach(container, run):
			people.forget()
			following = true
		else:
			walk_to(ground_under(screen), run)

## Screen-space movement projected onto the ground.
func _on_ground(v: Vector2) -> Vector3:
	return Vector3(v.x, 0, v.y / sin(deg_to_rad(PITCH))).rotated(Vector3.UP, deg_to_rad(yaw))

func _process(delta: float) -> void:
	if hero == null:
		return
	var pan := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if pan != Vector2.ZERO:
		following = false
		focus += _on_ground(pan.normalized()) * zoom * 0.8 * delta
	_update_camera(delta)
	var point := world.map.snap(ground_under(get_viewport().get_mouse_position()))
	marker.position = Vector3(point.x, 0.03, point.y)
	marker.visible = fight.players_turn() or not (fight.busy or fight.over or people.talking())
	var allowed := fight.cost_to(point) > 0 if fight.game.in_combat() else not world.map.is_blocked(point)
	marker.material_override.albedo_color = Color(0.3, 0.95, 0.85, 0.35) if allowed else Color(0.9, 0.25, 0.2, 0.35)
	_update_label()

func _update_camera(delta: float) -> void:
	var ease_in := 1.0 - exp(-7.0 * delta)
	if following:
		focus = focus.lerp(people.focus() if people.talking() else fight.watched().position, ease_in)
	focus = focus.clamp(Vector3.ZERO, Vector3(world.size.x, 0, world.size.y))
	yaw = lerpf(yaw, yaw_goal, ease_in)
	zoom = lerpf(zoom, minf(zoom_goal, 11.0) if people.talking() else zoom_goal, ease_in)
	camera.size = zoom
	camera.rotation_degrees = Vector3(-PITCH, yaw, 0)
	var to_camera := camera.basis.z
	camera.position = focus + Vector3(0, 0.8, 0) + to_camera * 70.0
	world.update_view(hero.position, to_camera, delta)
	sky.apply(world.lamps, focus, zoom, camera)
	sounds.follow(focus, yaw, zoom)

func _update_label() -> void:
	var text := "%s   %02d:%02d, %s   соль: %d   здоровье: %d   %d FPS   качество: %s   звук: %s" % [world.map.info()["name"], int(sky.hour), int(fmod(sky.hour, 1.0) * 60.0), sky.weather, fight.game.story_var("salt"), fight.game.units()[0]["health"], Engine.get_frames_per_second(), QUALITY[sky.quality], sounds.describe()]
	if help and not people.talking():
		text += "\n\nЛКМ: идти, двойной щелчок: бежать\nКолесо: масштаб   Q / E: поворот\nWASD или правая кнопка: сдвиг   Пробел: к герою\nT: время суток   Y: погода   F2–F5: качество\n- / =: громкость   M: без звука\nF11: во весь экран   F1: скрыть подсказку\nЩелчок по жителю: разговор, по ящику или телу: обыск\nI: сумка   J: дела\nВ бою: щелчок по врагу: атака, по земле: шаг   H: лечиться"
	label.text = text

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

## Automatic check: walks through the location and saves pictures.
func _tour(folder: String) -> void:
	var stops := [
		["start", Vector2(25, 24.5), 17.0, 22.0, 0.0], ["workshop", Vector2(13, 12), 12.0, 14.0, 0.0],
		["pump", Vector2(35, 11.5), 9.0, 14.0, 0.0], ["night", Vector2(23, 23), 22.5, 24.0, 0.0],
		["canteen", Vector2(14, 29), 19.0, 15.0, 60.0], ["hull", Vector2(48, 38), 18.0, 26.0, -30.0],
		["overview", Vector2(30, 26), 14.0, 48.0, 0.0],
		["pools", Vector2(14.5, 36), 10.0, 20.0, 0.0], ["storm", Vector2(27, 25), 16.0, 24.0, 0.0, "соляная буря"],
		["rain", Vector2(26, 26), 18.0, 24.0, 0.0, "дождь"], ["rain_night", Vector2(24, 25), 22.0, 20.0, 0.0, "дождь"],
	]
	fight.peaceful = true
	print("QUALITY at start: ", QUALITY[sky.quality])
	sky.set_quality(1, get_viewport())
	await get_tree().create_timer(0.5).timeout
	await _check_mouse()
	for stop: Array in stops:
		zoom_goal = stop[3]
		yaw_goal = 32.0 + stop[4]
		sky.hour = stop[2]
		sky.set_weather(stop[5] if stop.size() > 5 else "ясно", true)
		hero.running = true
		if hero.next_stop().distance_to(stop[1]) > 1.0:
			if not walk_to(stop[1], true):
				push_error("no way to " + stop[0])
				continue
			Engine.time_scale = 5.0
			await hero.arrived
			Engine.time_scale = 1.0
		await get_tree().create_timer(0.9).timeout
		await _shot(folder.path_join(stop[0] + ".png"))
	_quit()

## Walk and run from the side, eight moments of one cycle, with the numbers that tell a good gait from a bad one.
func _gait(folder: String) -> void:
	fight.peaceful = true
	help = false
	following = false
	sky.set_quality(1, get_viewport())
	sky.hour = 10.0
	var middle := Vector3(34, 0, 35.5)
	focus = middle
	hero.visible = false
	var side := Camera3D.new()
	side.projection = Camera3D.PROJECTION_ORTHOGONAL
	side.size = 5.0
	add_child(side)
	side.position = middle + Vector3(-14, 2.6, 0)
	side.look_at(middle + Vector3(0, 0.75, 0))
	side.make_current()
	var row: Array[Human] = []
	for i in 8:
		var figure := Walker.new(world.figure_material)
		add_child(figure)
		figure.set_process(false)
		figure.position = middle + Vector3(0, 0, (i - 3.5) * 1.08)
		row.append(figure)
	for run in 2:
		for i in 8:
			row[i]._go = 1.0
			row[i]._run = float(run)
			row[i]._phase = i * TAU / 8.0
			row[i].pose()
		await get_tree().create_timer(0.6).timeout
		await _shot(folder.path_join("gait_%s.png" % ["walk", "run"][run]))
		var figure := row[0]
		var gait: Dictionary = Human.RUNNING if run else Human.WALKING
		var most := 0.0 # knee bend in degrees while the foot is loaded and at any time
		var most_loaded := 0.0
		var straightest := 180.0
		var airborne := 0
		var elbow := Vector2(180.0, 0.0) # least and most bent
		var gap := 0.0
		var gap_at := 0.0
		var slide := 0.0
		var deepest := 0.0
		var before := {}
		for k in 400:
			figure._phase = k * TAU / 400.0
			figure.pose()
			var lowest := 1.0
			for i in 2:
				var thigh := figure._legs[i * 3]
				var shin := figure._legs[i * 3 + 1]
				var foot := figure._legs[i * 3 + 2]
				var bent := rad_to_deg(thigh.basis.y.angle_to(shin.basis.y))
				most = maxf(most, bent)
				var arm := rad_to_deg(figure._arms[i * 2].basis.y.angle_to(figure._arms[i * 2 + 1].basis.y))
				elbow = Vector2(minf(elbow.x, arm), maxf(elbow.y, arm))
				var short := (shin.transform * Vector3(0, -Human.SHIN, 0)).distance_to(foot.position)
				var p := fposmod(k / 400.0 + i * 0.5, 1.0)
				if short > gap:
					gap = short
					gap_at = p
				var heel := foot.transform * Vector3(0, -Human.ANKLE, Human.HEEL)
				var ball := foot.transform * Vector3(0, -Human.ANKLE, Human.BALL)
				lowest = minf(lowest, minf(heel.y, ball.y))
				if p > gait["duty"] * 0.35 and p < gait["duty"] * 0.65:
					most_loaded = maxf(most_loaded, bent)
					straightest = minf(straightest, bent)
				# On the ground the ball of the foot travels back exactly as fast as the body goes forward.
				var key := i
				if p > gait["duty"] * 0.2 and p < gait["duty"] * 0.98:
					if before.has(key):
						slide = maxf(slide, absf(before[key] - ball.z - gait["stride"] / 400.0))
					before[key] = ball.z
				else:
					before.erase(key)
			deepest = minf(deepest, lowest)
			airborne += int(lowest > 0.012)
		print("GAIT %s: knee under load %.0f-%.0f deg, at most %.0f, elbow %.0f-%.0f, both feet in the air %.0f%%, slide %.1f mm, leg too short by %.1f mm at %.2f, sole below ground %.1f mm" % [
			["walk", "run"][run], straightest, most_loaded, most, elbow.x, elbow.y, airborne / 4.0, slide * 1000.0, gap * 1000.0, gap_at, -deepest * 1000.0])
		if gap > 0.004 or slide > 0.002 or deepest < -0.012 or (airborne > 0) != (run == 1) or most_loaded > (50.0 if run else 25.0):
			push_error("the gait is broken")
	# The hero himself through the camera of the game, slowed down: from standing to a full stop.
	for figure in row:
		figure.queue_free()
	hero.visible = true
	camera.make_current()
	following = true
	zoom_goal = 6.0
	for run: bool in [false, true]:
		hero.position = Vector3(34, 0, 33)
		focus = hero.position
		await get_tree().create_timer(1.2).timeout
		walk_to(Vector2(34, 37), run)
		Engine.time_scale = 0.2
		for i in 12:
			await get_tree().create_timer(0.10 if run else 0.13).timeout
			await _shot(folder.path_join("film_%s_%02d.png" % ["run" if run else "walk", i]))
		Engine.time_scale = 1.0
		while hero.is_walking():
			await get_tree().process_frame
	_quit()

## Records what the player would hear in different places, one file each.
func _listen(folder: String) -> void:
	var recorder := AudioEffectRecord.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Game"), recorder)
	await get_tree().create_timer(2.5).timeout # until the sounds are computed
	var record := func(title: String, begin: bool) -> void:
		if begin:
			sounds.played.clear()
			recorder.set_recording_active(true)
			return
		recorder.set_recording_active(false)
		recorder.get_recording().save_to_wav(folder.path_join("listen_%s.wav" % title))
		print("LISTEN %s: %s" % [title, sounds.played])
	if _argument("--part", "") == "fight":
		record.call("fight", true)
		await _approach(1)
		await _play(folder, 1)
		await get_tree().create_timer(2.0).timeout
		record.call("fight", false)
		_quit()
		return
	fight.peaceful = true
	if _argument("--part", "") == "steps":
		# There and back on every kind of ground, first walking, then running.
		for stop: Array in [["1_salt", Vector2(34, 30), Vector2(34, 37), "ясно"], ["2_clay", Vector2(25, 24), Vector2(25, 31), "ясно"],
			["3_wood", Vector2(14.5, 37.6), Vector2(14.5, 44.6), "ясно"], ["4_tile", Vector2(31.5, 7.5), Vector2(31.5, 13), "ясно"], ["5_wet", Vector2(25, 24), Vector2(25, 31), "дождь"]]:
			hero.follow(PackedVector2Array())
			hero.position = Vector3(stop[1].x, 0, stop[1].y)
			focus = hero.position
			sky.hour = 12.0
			sky.set_weather(stop[3], true)
			await get_tree().create_timer(1.3).timeout
			record.call("steps_" + stop[0], true)
			for run: bool in [false, true]:
				if walk_to(stop[1] if run else stop[2], run):
					await hero.arrived
				else:
					push_error("no way in " + stop[0])
			await get_tree().create_timer(0.4).timeout
			record.call("steps_" + stop[0], false)
		_quit()
		return
	await _check_volume()
	for stop: Array in [
		["clay", Vector2(25, 24), Vector2(25, 34), 12.0, "ясно"], ["salt", Vector2(34, 30), Vector2(34, 40), 12.0, "ясно"],
		["canteen", Vector2(14, 33.5), Vector2(14, 30), 12.0, "ясно"], ["pump", Vector2(35, 12), Vector2(32, 7.5), 12.0, "ясно"],
		["pools", Vector2(14.5, 37), Vector2(14.5, 44), 12.0, "ясно"], ["night", Vector2(30, 30), Vector2(30, 34), 23.0, "ясно"],
		["rain", Vector2(25, 24), Vector2(25, 34), 12.0, "дождь"], ["rain_roof", Vector2(14, 33.5), Vector2(14, 30), 12.0, "дождь"],
		["storm", Vector2(25, 24), Vector2(25, 34), 12.0, "соляная буря"]]:
		hero.halt()
		hero.position = Vector3(stop[1].x, 0, stop[1].y)
		hero.follow(PackedVector2Array())
		focus = hero.position
		sky.hour = stop[3]
		sky.set_weather(stop[4], true)
		await get_tree().create_timer(1.6).timeout
		record.call(stop[0], true)
		await get_tree().create_timer(1.5).timeout # the place alone
		if not walk_to(stop[2], true):
			push_error("no way in " + stop[0])
		await get_tree().create_timer(2.2).timeout
		record.call(stop[0], false)
	_quit()

## The volume keys, and that the choice survives a restart.
func _check_volume() -> void:
	sounds.settings = "user://check.cfg"
	var seen: Array[String] = []
	for key: Key in [KEY_MINUS, KEY_M, KEY_M, KEY_EQUAL, KEY_EQUAL, KEY_M]:
		_send_key(key)
		for i in 3:
			await get_tree().process_frame
		seen.append(sounds.describe())
	sounds.volume = 0.1
	sounds.muted = false
	sounds.load_settings()
	seen.append("%.1f %s" % [sounds.volume, sounds.muted])
	DirAccess.remove_absolute(sounds.settings)
	sounds.settings = ""
	if ",".join(seen) != ",".join(["60%", "выкл", "60%", "70%", "80%", "выкл", "0.8 true"]):
		push_error("volume keys: %s" % [seen])
	else:
		print("LISTEN volume keys ok")

## Everyone in a row, close up: standing, moving, striking and fallen.
func _figures(folder: String) -> void:
	fight.peaceful = true
	following = false
	help = false
	sky.set_quality(1, get_viewport())
	var middle := Vector3(38, 0, 35.5)
	var across := Vector3(1, 0, 0).rotated(Vector3.UP, deg_to_rad(yaw))
	var row: Array[Actor] = []
	var line := func(actors: Array, gap: float) -> void:
		for old in row:
			old.queue_free()
		row.clear()
		for i in actors.size():
			row.append(actors[i])
			add_child(actors[i])
			actors[i].position = middle + across * gap * (i - (actors.size() - 1) / 2.0)
			actors[i].rotation.y = deg_to_rad(yaw + 25.0)
	var worker := func(first: String, second: String, vest: bool, armed: bool) -> Walker:
		var figure := Walker.new(world.figure_material)
		figure.hold([first, second] as Array[String], 0)
		figure.wear_vest(vest)
		figure.armed = armed
		return figure
	var snap := func(title: String, wait: float) -> void:
		await get_tree().create_timer(wait).timeout
		await _shot(folder.path_join("figures_%s.png" % title))
	focus = middle
	zoom_goal = 5.4
	sky.hour = 10.0
	line.call([worker.call("gun", "scraper", false, false), worker.call("gun", "", true, true), worker.call("hook", "", false, true), worker.call("scraper", "gun", false, true), worker.call("", "", false, true)], 1.5)
	await snap.call("hero", 1.2)
	for figure in row:
		figure.rotation.y += PI
	await snap.call("back", 0.5)
	for figure in row:
		figure.rotation.y += PI * 0.5
		figure.prepare()
	await get_tree().create_timer(0.3).timeout
	for figure in row:
		figure.strike(0.35)
	await snap.call("blow", 0.17)
	line.call(["rada", "osten", "tavia", "ilm"].map(func(id: String) -> Actor: return Resident.new(id, 0, world.figure_material)), 1.6)
	await snap.call("people", 0.6)
	for figure: Resident in row:
		figure.speaking = true
	await snap.call("talk", 1.3)
	line.call([Creature.new("gnawer", world.figure_material), Creature.new("spitter", world.figure_material), Creature.new("gnawer", world.figure_material)], 2.2)
	row[2].rotation.y += PI
	await snap.call("creatures", 0.6)
	sky.hour = 23.0
	await snap.call("creatures_night", 0.6)
	sky.hour = 10.0
	line.call([worker.call("gun", "scraper", false, false), worker.call("gun", "scraper", false, true), Creature.new("gnawer", world.figure_material), Creature.new("spitter", world.figure_material)], 1.8)
	for i in row.size():
		var back := row[i].position - Vector3(0.6, 0, 1.0) * 1.9
		var ahead := Vector2(row[i].position.x, row[i].position.z) + Vector2(0.6, 1.0) * 4.0
		row[i].position = back
		row[i].running = i > 0
		row[i].follow(PackedVector2Array([ahead]))
	for i in 3:
		await snap.call("move_%d" % i, 0.35 if i == 0 else 0.10)
	line.call([worker.call("gun", "", false, true), Resident.new("rada", 0, world.figure_material), Creature.new("gnawer", world.figure_material), Creature.new("spitter", world.figure_material)], 1.9)
	await get_tree().create_timer(0.5).timeout
	for figure in row:
		figure.collapse()
	await snap.call("fallen", 0.9)
	# The hero himself, at normal speed: footprints, dust, splashes.
	following = true
	zoom_goal = 9.0
	for weather: String in ["ясно", "дождь"]:
		sky.set_weather(weather, true)
		walk_to(Vector2(38, 33) if weather == "ясно" else Vector2(25, 27), true)
		await snap.call("run_dry" if weather == "ясно" else "run_wet", 2.4)
		while hero.is_walking():
			await get_tree().process_frame
	_quit()

## Sends a real click at a known spot and expects the hero to end up there.
func _check_mouse() -> void:
	var goal := world.map.snap(hero.ground_position() + Vector2(3, 1))
	_send_click(camera.unproject_position(Vector3(goal.x, 0, goal.y)))
	await get_tree().process_frame
	await get_tree().process_frame
	var walked := not hero.running
	await get_tree().create_timer(4.5).timeout
	var miss := hero.ground_position().distance_to(goal)
	print("MOUSE ", "ok" if miss < 0.05 else "FAILED, off by %.2f m" % miss)
	# The second press of a double click turns the walk into a run.
	goal = world.map.snap(hero.ground_position() - Vector2(6, 2))
	await get_tree().create_timer(0.6).timeout
	var at := camera.unproject_position(Vector3(goal.x, 0, goal.y))
	_send_click(at)
	await get_tree().create_timer(0.12).timeout
	var first := hero.is_walking() and not hero.running
	_send_click(at, true)
	await get_tree().create_timer(0.7).timeout
	print("CLICKS ", "ok" if walked and first and hero.is_walking() and hero.running else "FAILED: %s %s %s" % [walked, first, hero.running])
	while hero.is_walking():
		await get_tree().process_frame

func _send_click(at: Vector2, double := false) -> void:
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.double_click = double and pressed
		click.position = get_viewport().get_screen_transform() * at
		click.global_position = click.position
		Input.parse_input_event(click)

func _send_key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.keycode = code
		key.pressed = pressed
		Input.parse_input_event(key)

# ---- automatic search, dressing and trade ----

func _loot(folder: String) -> void:
	var game := fight.game
	fight.peaceful = true
	sky.hour = 15.0
	sky.set_quality(1, get_viewport())
	await get_tree().create_timer(0.5).timeout
	# A crate in the workshop: one thing by click, the rest with Enter.
	var darts := game.count("darts")
	if await _open_container(1):
		await _shot(folder.path_join("loot_crate.png"))
		_send_click(bag.ui.item_center(0))
		await get_tree().create_timer(0.3).timeout
	print("LOOT bandages after a click: ", game.count("bandage"))
	if await _open_container(0):
		_send_key(KEY_ENTER)
		await get_tree().create_timer(0.3).timeout
	print("LOOT darts %d -> %d, window closed: %s" % [darts, game.count("darts"), not bag.searching()])
	# The road gnawer, then its body.
	fight.peaceful = false
	Engine.time_scale = 4.0
	await _approach(1)
	await _play(folder, 1)
	fight.peaceful = true
	var body := game.containers().size() - 1
	if fight.over or game.containers()[body]["unit"] != 1:
		push_error("no body to search")
	elif await _open_container(body):
		await _shot(folder.path_join("loot_body.png"))
		_send_key(KEY_ENTER)
		await get_tree().create_timer(0.5).timeout
	print("LOOT plates %d, crystals %d" % [game.count("plate"), game.count("crystal")])
	# Sell a crystal to Rada.
	if await _visit(0):
		for words: String in ["Просто иду", "", "кристаллы", "Держи один"]:
			if words.is_empty():
				await get_tree().create_timer(1.0).timeout
				await _visit(0)
				continue
			var options := game.replies()
			for i in options.size():
				if options[i].contains(words):
					_send_key((KEY_1 + i) as Key)
			await get_tree().create_timer(0.6).timeout
		people.stop()
	print("LOOT salt %d, crystals %d" % [game.story_var("salt"), game.count("crystal")])
	# The chest near the wreck: the hook goes into the second hand through the bag window.
	if await _open_container(4):
		_send_key(KEY_ENTER)
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	_send_key(KEY_I)
	await get_tree().create_timer(0.5).timeout
	_send_click(bag.ui.button_center("hook", 2))
	await get_tree().create_timer(0.5).timeout
	await _shot(folder.path_join("bag.png"))
	print("LOOT second weapon: ", game.weapons(0)[1]["name"])
	_quit()

## The long way: remedies, three fights, three plates, a vest from Osten.
func _vest(folder: String) -> void:
	var game := fight.game
	sky.hour = 15.0
	sky.set_quality(0, get_viewport())
	await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 4.0
	for box: int in [3, 1, 0]:
		if await _open_container(box):
			_send_key(KEY_ENTER)
			await get_tree().create_timer(0.4).timeout
	for foe: int in [1, 4, 3]:
		if game.units()[foe]["health"] > 0:
			await _approach(foe)
			await _play(folder, 10 + foe)
		if fight.over:
			print("VEST the hero died, try another seed")
			break
		for i in game.containers().size():
			if game.containers()[i]["unit"] > 0 and not game.containers()[i]["items"].is_empty() and await _open_container(i):
				_send_key(KEY_ENTER)
				await get_tree().create_timer(0.4).timeout
		Engine.time_scale = 12.0
		await get_tree().create_timer(60.0).timeout
		Engine.time_scale = 4.0
	print("VEST plates %d, crystals %d, darts %d" % [game.count("plate"), game.count("crystal"), game.count("darts")])
	if not fight.over and await _open_container(4):
		_send_key(KEY_ENTER)
		await get_tree().create_timer(0.4).timeout
	if not fight.over and await _visit(1):
		for words: String in ["панцирные пластины", "Три уже", "Впору"]:
			var options := game.replies()
			for i in options.size():
				if options[i].contains(words):
					_send_key((KEY_1 + i) as Key)
			await get_tree().create_timer(0.6).timeout
		Engine.time_scale = 1.0
		_send_key(KEY_I)
		await get_tree().create_timer(0.4).timeout
		_send_click(bag.ui.button_center("vest", 3))
		await get_tree().create_timer(0.6).timeout
		print("VEST armor %d, bag fits: %s %s" % [game.armor(), get_viewport().get_visible_rect().encloses(bag.ui.bag_rect()), bag.ui.bag_rect()])
		await _shot(folder.path_join("vest.png"))
	_quit()

func _open_container(index: int) -> bool:
	var box: Dictionary = fight.game.containers()[index]
	if not bag.approach(index, true):
		push_error("no way to " + box["name"])
		return false
	var speed := Engine.time_scale
	Engine.time_scale = 5.0
	while hero.is_walking() and hero.ground_position().distance_to(box["at"]) > 5.0:
		await get_tree().process_frame
	Engine.time_scale = speed
	hero.halt()
	bag.forget()
	following = true
	await get_tree().create_timer(1.2 * Engine.time_scale).timeout
	if not bag.searching():
		_send_click(camera.unproject_position(Vector3(box["at"].x, 0.35, box["at"].y)))
	var waited := 0.0
	while not bag.searching() and waited < 6.0:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	await get_tree().create_timer(0.4).timeout
	if not bag.searching():
		push_error("could not search " + box["name"])
	return bag.searching()

# ---- automatic conversations, chosen by the words of the replies ----

func _story(folder: String) -> void:
	fight.peaceful = true
	sky.hour = 16.5
	sky.set_quality(1, get_viewport())
	await get_tree().create_timer(0.5).timeout
	var game := fight.game
	# Person, replies to pick in turn, picture name (taken at the first line).
	var plan := [
		[0, ["Работа", "Как с ним", "Берусь"], "talk_rada"],
		[1, ["Что с ним", "Поищу"], "talk_osten"],
		[2, ["Платить", "Что слышно", "Он скучает"], "talk_tavia"],
		[3, ["Остену", "Белую Марту", "Она будет"], "talk_ilm"],
		[1, ["Держи свой"], "talk_fixed"],
	]
	for step: Array in plan:
		if not await _visit(step[0]):
			push_error("no conversation with person %d" % step[0])
			continue
		var frame := people.ui.panel_rect()
		if not get_viewport().get_visible_rect().encloses(frame) or frame.size.y > 420.0:
			push_error("conversation panel does not fit: %s" % frame)
		await _shot(folder.path_join(step[2] + ".png"))
		var by_key := false
		for words: String in step[1] + ["*"]:
			var options := game.replies()
			var index := options.size() - 1 if words == "*" else -1
			for i in options.size():
				if options[i].contains(words):
					index = i
			if index < 0:
				push_error("no reply '%s' among %s" % [words, options])
				break
			var before := game.talk_text()
			if by_key:
				_send_key((KEY_1 + index) as Key)
			else:
				_send_click(people.ui.reply_center(index))
			by_key = not by_key
			await get_tree().create_timer(0.35).timeout
			if game.talking() and game.talk_text() == before:
				push_error("reply '%s' had no effect" % words)
		if game.talking():
			push_error("conversation did not end")
			people.stop()
	_send_key(KEY_J)
	await get_tree().create_timer(0.8).timeout
	await _shot(folder.path_join("journal.png"))
	print("STORY road %d, valve %d, accuracy +%d, errands %d" % [game.story_var("road"), game.story_var("valve"), game.story_var("hero_accuracy"), game.journal().size()])
	_send_key(KEY_J)
	# The errand is finished by a real fight, then the reward is collected.
	fight.peaceful = false
	Engine.time_scale = 4.0
	await _approach(1)
	await _play(folder, 1)
	if not fight.over and await _visit(0):
		Engine.time_scale = 1.0
		await get_tree().create_timer(0.3).timeout
		await _shot(folder.path_join("talk_reward.png"))
		print("STORY after the fight: road %d, salt %d" % [game.story_var("road"), game.story_var("salt")])
	_quit()

## Clicks on a resident and waits for the conversation to open.
func _visit(person: int) -> bool:
	# Come closer first when the resident is indoors or off the screen.
	people.approach(person, true)
	var speed := Engine.time_scale
	Engine.time_scale = 5.0
	var spot := people.residents[person].ground_position()
	while hero.is_walking() and hero.ground_position().distance_to(spot) > 6.0:
		await get_tree().process_frame
	Engine.time_scale = speed
	hero.halt()
	people.forget()
	await get_tree().create_timer(1.2).timeout
	if people.talking():
		return true
	var actor := people.residents[person]
	_send_click(camera.unproject_position(actor.position + Vector3(0, actor.chest * 0.6, 0)))
	var waited := 0.0
	while not people.talking() and waited < 6.0:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	await get_tree().create_timer(1.0).timeout
	return people.talking()

# ---- automatic fight, played with real mouse and keyboard events ----

static var _duels := 0

func _duel(folder: String) -> void:
	_duels += 1
	sky.hour = 17.0
	sky.set_quality(1, get_viewport())
	await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 4.0
	if _duels == 1:
		# First life: do nothing and lose, then restart with R.
		await _approach(1)
		await _shot(folder.path_join("fight_start.png"))
		var turns := 0
		while not fight.over and turns < 40:
			if fight.players_turn():
				turns += 1
				_send_key(KEY_ENTER)
			await get_tree().create_timer(0.3).timeout
		await get_tree().create_timer(1.0).timeout
		await _shot(folder.path_join("fight_lost.png"))
		print("DUEL lost as planned: ", fight.over, " after ", turns, " turns; restarting")
		_send_key(KEY_R)
		await get_tree().create_timer(4.0).timeout
		push_error("R did not restart the game")
		_quit(1)
		return
	var full: int = fight.game.units()[0]["max_health"]
	print("DUEL restarted, health ", fight.game.units()[0]["health"], " of ", full)
	for foe: int in [1, 3]:
		if fight.over or fight.game.units()[foe]["health"] <= 0:
			continue
		await _approach(foe, foe == 1)
		await _play(folder, foe)
		if fight.over:
			break
		if foe == 1:
			Engine.time_scale = 12.0
			await get_tree().create_timer(full * 2.0).timeout # rest until healthy
			Engine.time_scale = 4.0
			print("DUEL rested to ", fight.game.units()[0]["health"])
	Engine.time_scale = 1.0
	await _shot(folder.path_join("fight_end.png"))
	_quit()

func _approach(foe: int, ambush := false) -> void:
	var goal := fight.actors[foe].ground_position()
	for radius in range(2, 6):
		if walk_to(goal + Vector2(-radius, 0), true) or walk_to(goal + Vector2(0, radius), true):
			break
	var waited := 0.0
	while not fight.players_turn() and not fight.over and waited < 60.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
		if ambush and not fight.busy and fight.game.can_ambush(foe):
			hero.halt()
			await get_tree().create_timer(2.5).timeout # let the camera settle
			var at := camera.unproject_position(fight.actors[foe].position + Vector3(0, fight.actors[foe].chest * 0.6, 0))
			_send_click(at)
			await get_tree().process_frame
			await get_tree().process_frame
			print("DUEL ambush by click ", "ok" if fight.busy or fight.game.in_combat() else "FAILED")
			ambush = false
	if not fight.players_turn():
		push_error("no fight with unit %d" % foe)

func _play(folder: String, number: int) -> void:
	var steps := 0
	var shots := 0
	var clicks := { "attack": 0, "walk": 0, "guard": 0, "end": 0 }
	while fight.showing and steps < 80:
		if not fight.players_turn():
			await get_tree().process_frame
			continue
		# The camera has to settle before the aim is taken from the screen.
		await get_tree().create_timer(1.6).timeout
		steps += 1
		var units := fight.game.units()
		for i in units.size():
			if units[i]["health"] != fight.ui.shown_health(i):
				push_error("shown health of unit %d differs from the rules" % i)
		var before := [units[0]["at"], units[0]["actions"]]
		var nearest := -1
		for i: int in fight.game.order():
			if i > 0 and units[i]["health"] > 0 and (nearest < 0 or units[i]["at"].distance_to(before[0]) < units[nearest]["at"].distance_to(before[0])):
				nearest = i
		_send_key(KEY_2 if units[nearest]["at"].distance_to(before[0]) < 1.1 else KEY_1)
		await get_tree().process_frame
		await get_tree().process_frame
		if units[0]["health"] <= 24 and before[1] >= 3 and not fight.remedy().is_empty():
			_send_key(KEY_H)
			# Whole frames, not time: a sped-up timer can end before the key is read.
			for i in 3:
				await get_tree().process_frame
			if fight.game.units()[0]["health"] <= units[0]["health"]:
				push_error("the remedy did not help")
			clicks["heal"] = clicks.get("heal", 0) + 1
			continue
		var action := "end"
		var aim := fight.game.aim(nearest, fight.weapon)
		var actor := fight.actors[nearest]
		var at := camera.unproject_position(actor.position + Vector3(0, actor.chest * 0.6, 0))
		if clicks["walk"] == 0 and before[1] == 8:
			# One short step first, so that walking by click is always covered.
			for spot: Vector3 in fight.game.reach(0):
				if spot.z == 1.0:
					action = "walk"
					at = camera.unproject_position(Vector3(spot.x, 0, spot.y))
					break
		elif aim["problem"] == "":
			action = "attack"
		elif before[1] >= 5:
			action = "walk"
			var best := Vector2.INF
			for spot: Vector3 in fight.game.reach(0):
				var point := Vector2(spot.x, spot.y)
				if point.distance_to(units[nearest]["at"]) < best.distance_to(units[nearest]["at"]):
					best = point
			at = camera.unproject_position(Vector3(best.x, 0, best.y))
		elif before[1] >= 2 and clicks["end"] > 0:
			action = "guard"
		Input.warp_mouse(get_viewport().get_screen_transform() * at)
		if shots < 2 and action == "attack":
			await get_tree().process_frame
			await get_tree().process_frame
			shots += 1
			await _shot(folder.path_join("fight_%d_%d.png" % [number, shots]))
		match action:
			"attack", "walk": _send_click(at)
			"guard": _send_key(KEY_G)
			"end": _send_click(fight.ui.end_button_center())
		clicks[action] += 1
		await get_tree().process_frame
		await get_tree().process_frame
		if fight.players_turn() and fight.game.units()[0]["actions"] == before[1] and fight.game.units()[0]["at"] == before[0]:
			push_error("order '%s' had no effect" % action)
		if action == "attack" and shots == 1:
			await get_tree().create_timer(0.35).timeout
			await _shot(folder.path_join("fight_%d_blow.png" % number))
			shots += 1
	print("DUEL with unit %d: hero health %d, orders %s, still fighting %s" % [number, fight.game.units()[0]["health"], clicks, fight.game.in_combat()])

## What the frame time is spent on: switches one thing off at a time and shows what that saves.
func _cost() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var view := get_viewport()
	RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
	fight.peaceful = true
	sky.hour = 19.0
	zoom_goal = 18.0
	var all := world.find_children("*", "GeometryInstance3D", true, false)
	var of := func(shaders: Array) -> Array:
		return all.filter(func(node: GeometryInstance3D) -> bool:
			var material := node.material_override as ShaderMaterial
			return material != null and shaders.has(material.shader))
	var props := all.filter(func(node: GeometryInstance3D) -> bool: return not node.material_override is ShaderMaterial and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	var show := func(nodes: Array, on: bool) -> void:
		for node: Node3D in nodes:
			node.visible = on
	var env := sky.environment
	var switches := {
		"ничего": func(_on: bool) -> void: pass,
		"тень солнца": func(on: bool) -> void: sky.sun.shadow_enabled = on,
		"фонари": func(on: bool) -> void: show.call(world.lamps, on),
		"сглаживание": func(on: bool) -> void: view.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X][sky.quality] if on else Viewport.MSAA_DISABLED,
		"SSAO": func(on: bool) -> void: env.ssao_enabled = on and sky.quality >= 3,
		"свечение": func(on: bool) -> void: env.glow_enabled = on and sky.quality >= 2,
		"земля": func(on: bool) -> void: show.call(world.ground, on),
		"стены и крыши": func(on: bool) -> void: show.call(of.call([World.STRUCTURE]), on),
		"предметы": func(on: bool) -> void: show.call(props + of.call([World.TALL]), on),
		"фигуры": func(on: bool) -> void: show.call(fight.actors + people.residents, on),
		"половина разрешения": func(on: bool) -> void: view.scaling_3d_scale = view.scaling_3d_scale * (2.0 if on else 0.5),
	}
	await get_tree().create_timer(1.5).timeout
	for level: int in [1, 2]:
		sky.set_quality(level, view)
		await get_tree().create_timer(0.7).timeout
		var base := 0.0
		for title: String in switches:
			switches[title].call(false)
			await get_tree().create_timer(0.25).timeout
			var frames := 0
			var gpu := 0.0
			var cpu := 0.0
			var script := 0.0
			var begin := Time.get_ticks_usec()
			while Time.get_ticks_usec() - begin < 1_700_000:
				await get_tree().process_frame
				frames += 1
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(view.get_viewport_rid())
				cpu += RenderingServer.viewport_get_measured_render_time_cpu(view.get_viewport_rid())
				script += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			var ms := (Time.get_ticks_usec() - begin) / 1000.0 / frames
			switches[title].call(true)
			if title == "ничего":
				base = ms
				print("COST %s: кадр %.1f мс, видеокарта %.1f, отрисовка на процессоре %.1f, скрипты %.1f" % [QUALITY[level], ms, gpu / frames, cpu / frames, script / frames])
			else:
				print("COST %s, без «%s»: %.1f мс, экономия %+.1f" % [QUALITY[level], title, ms, base - ms])
	_quit()

## Frame pacing: how evenly frames arrive with and without vertical sync.
func _frames() -> void:
	for level in 3:
		sky.set_quality(level, get_viewport())
		for synced: bool in [true] if OS.get_cmdline_user_args().has("--synced") else [false, true]:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if synced else DisplayServer.VSYNC_DISABLED)
			await get_tree().create_timer(1.5).timeout
			var frames: Array[float] = []
			var last := Time.get_ticks_usec()
			while frames.size() < 300:
				await get_tree().process_frame
				yaw_goal += 0.05
				var now := Time.get_ticks_usec()
				frames.append((now - last) / 1000.0)
				last = now
			var row := ""
			for i in range(100, 124):
				row += "%.0f " % frames[i]
			var late := frames.filter(func(ms: float) -> bool: return ms > 25.0).size()
			frames.sort()
			print("FRAMES %s, синхронизация %s: медиана %.1f, 99%% %.1f, худший %.1f мс, дольше 25 мс: %d из 300 | %s" % [QUALITY[level], "вкл" if synced else "выкл", frames[150], frames[297], frames[299], late, row])
	_quit()

## Fixed camera orbit at every quality level; prints average and slow frames.
func _bench() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	print("BENCH ", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_current_rendering_method(), " | ", get_window().size)
	var part := _argument("--part", "")
	for level in (4 if part in ["", "views"] else 0):
		for view: Array in [["обычный", 18.0], ["дальний", 48.0]]:
			sky.set_quality(level, get_viewport())
			sky.hour = 19.0
			zoom_goal = view[1]
			await get_tree().create_timer(1.0).timeout
			await _measure(view[0])
			if view[1] < 20.0 and _argument("--shots", ""):
				await _shot(_argument("--shots", "").path_join("quality_%d.png" % (level + 1)))
	for pair: Array in [] if part not in ["", "weather"] else [["соляная буря", 0], ["соляная буря", 1], ["дождь", 0], ["дождь", 1], ["дождь", 2]]:
		var kind: String = pair[0]
		sky.set_quality(pair[1], get_viewport())
		sky.set_weather(kind, true)
		zoom_goal = 18.0
		await get_tree().create_timer(1.0).timeout
		await _measure(kind)
	sky.set_weather("ясно", true)
	# The player's turn in a fight, with the interface and the reachable hexes on screen.
	zoom_goal = 18.0
	if part not in ["", "fight"]:
		_quit()
		return
	await _approach(1)
	for level in 3:
		sky.set_quality(level, get_viewport())
		await get_tree().create_timer(1.5).timeout
		await _measure("бой")
	_quit()

func _measure(view: String) -> void:
	var frames: Array[float] = []
	var begin := Time.get_ticks_usec()
	var last := begin
	while last - begin < 4_000_000:
		await get_tree().process_frame
		yaw_goal += 0.05
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
	frames.sort()
	var average := (last - begin) / 1000.0 / frames.size()
	print("BENCH %s, вид %s: %.0f FPS, кадр %.1f мс, худший 1%% %.1f мс, вызовов %d, треугольников %d" % [
		QUALITY[sky.quality], view, 1000.0 / average, average, frames[int(frames.size() * 0.99)],
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
