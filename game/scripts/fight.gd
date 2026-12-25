class_name Fight
extends Node3D
## Shows what the core decides: watches for foes in peace, passes the player's orders on
## and plays the resulting events one after another.

signal ended
signal heard(sound: String, at: Vector3) # no place: Vector3.INF

const HERO := 0

var game := AshGame.new()
var ui := FightUi.new()
var effects: Effects
var actors: Array[Actor] = []
var weapon := 0
var start_units: Array[Dictionary] = [] # state when the current fight began
var busy := false
var acting := HERO # whose turn is on screen
var showing := false # from the start event to the end event
var peaceful := false # automatic checks may switch the foes off
var over := false # the hero is dead

var _world: World
var _camera: Camera3D
var _hero_hex := Vector2.INF
var _reach := {} # hex centre -> cost
var _tiles := MultiMeshInstance3D.new()
var _rest := 0.0

func setup(world: World, camera: Camera3D, random_seed: int) -> String:
	_world = world
	_camera = camera
	var error := game.load_story(FileAccess.get_file_as_string("res://data/story.txt"))
	if error:
		return "story.txt, " + error
	error = game.load_items(FileAccess.get_file_as_string("res://data/items.txt"))
	if error:
		return "items.txt, " + error
	error = game.setup(world.map, FileAccess.get_file_as_string("res://data/units.txt"), random_seed)
	if error:
		return error
	for unit: Dictionary in game.units():
		var actor: Actor = Walker.new(world.figure_material) if actors.is_empty() else Creature.new(unit["kind"], world.figure_material)
		actor.position = Vector3(unit["at"].x, 0, unit["at"].y)
		add_child(actor)
		actors.append(actor)
	show_weapons()
	_build_tiles()
	add_child(ui)
	ui.setup(self, camera)
	ui.weapon_chosen.connect(choose_weapon)
	ui.guard_pressed.connect(guard)
	ui.end_pressed.connect(end_turn)
	ui.remedy_pressed.connect(heal)
	return ""

func _build_tiles() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.46 / cos(PI / 6.0)
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	disc.radial_segments = 6
	disc.rings = 0
	disc.cap_bottom = false
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = disc
	_tiles.multimesh = many
	_tiles.material_override = material
	_tiles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tiles)

func hero() -> Walker:
	return actors[HERO] as Walker

func watched() -> Actor:
	return actors[acting] if showing else hero()

func players_turn() -> bool:
	return game.in_combat() and not busy and game.current() == HERO

# ---- peace ----

func _process(delta: float) -> void:
	if busy or over or peaceful or game.in_combat():
		return
	var at := _world.map.snap(hero().ground_position())
	if at != _hero_hex:
		_hero_hex = at
		if game.hero_noticed(at):
			_begin()
			return
		game.place_hero(at)
	_rest += delta
	if _rest > 2.0:
		_rest = 0.0
		game.rest(1)

## The player opens the fight; possible when the foe is close and in plain view.
func ambush(target: int) -> bool:
	if busy or over or game.in_combat() or not game.can_ambush(target):
		return false
	_begin()
	return true

func _begin() -> void:
	busy = true
	if hero().is_walking():
		hero().halt()
		await hero().arrived
	game.place_hero(hero().ground_position())
	start_units = game.units()
	game.start_combat()
	if game.in_combat():
		await _advance()
	else:
		busy = false

# ---- orders ----

func choose_weapon(index: int) -> void:
	if index < game.weapons(HERO).size():
		weapon = index
		show_weapons()
		_refresh_tiles()

## Gives the hero's model what lies in the two weapon slots.
func show_weapons() -> void:
	var ids: Array[String] = ["", ""]
	for thing: Dictionary in game.bag():
		if thing["slot"] in [1, 2]:
			ids[thing["slot"] - 1] = thing["id"]
	hero().hold(ids, weapon)

func walk(to: Vector2) -> bool:
	return players_turn() and _after(game.move(to))

func attack(target: int) -> bool:
	return players_turn() and _after(game.attack(target, weapon))

func guard() -> bool:
	return players_turn() and _after(game.guard())

## Uses the given remedy, or the first one in the bag.
func heal(item := "") -> bool:
	if item.is_empty():
		item = remedy().get("id", "")
	if item.is_empty() or busy or over:
		return false
	if game.in_combat():
		return players_turn() and _after(game.use(item))
	if not game.use(item):
		return false
	heard.emit("heal", hero().chest_position())
	return true

func remedy() -> Dictionary:
	for thing: Dictionary in game.bag():
		if thing["kind"] == "remedy":
			return thing
	return {}

func equip(item: String, slot: int) -> bool:
	if busy or over or (game.in_combat() and not players_turn()):
		return false
	if not game.equip(item, slot):
		return false
	show_weapons()
	_refresh_tiles()
	return true

func end_turn() -> bool:
	return players_turn() and _after(game.end_turn())

func _after(done: bool) -> bool:
	if done:
		_advance()
	return done

## Foe under a screen point, or -1.
func foe_at(screen: Vector2) -> int:
	var units := game.units()
	return Actor.pick(actors, _camera, screen, func(i: int) -> bool: return i != HERO and units[i]["health"] > 0)

func cost_to(point: Vector2) -> int:
	return _reach.get(_key(point), -1)

func hex_under(screen: Vector2) -> Vector2:
	return _world.map.snap(World.ground_under(_camera, screen))

func _key(point: Vector2) -> Vector2i:
	return Vector2i((point * 100.0).round())

# ---- show ----

func _advance() -> void:
	busy = true
	_refresh_tiles()
	while true:
		for event: Dictionary in game.take_events():
			await _show(event)
		if not game.in_combat() or game.current() == HERO:
			break
		game.play_turn()
	busy = false
	_refresh_tiles()

func _refresh_tiles() -> void:
	_reach.clear()
	var many := _tiles.multimesh
	many.instance_count = 0
	if not players_turn():
		return
	var spots := game.reach(HERO)
	var left: int = game.units()[HERO]["actions"]
	var price: int = game.weapons(HERO)[weapon]["cost"]
	many.instance_count = spots.size()
	for i in spots.size():
		_reach[_key(Vector2(spots[i].x, spots[i].y))] = int(spots[i].z)
		many.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(spots[i].x, 0.02, spots[i].y)))
		# Brighter where an attack is still affordable after the walk.
		many.set_instance_color(i, Color(0.1, 0.72, 0.62, 0.42) if left - int(spots[i].z) >= price else Color(0.95, 0.55, 0.12, 0.26))

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _show(event: Dictionary) -> void:
	var units := game.units()
	var id: int = event["unit"]
	match event["type"]:
		"start":
			showing = true
			show_weapons()
			hero().armed = true
			ui.begin()
			ui.note("Бой начался")
			ui.banner("БОЙ")
			heard.emit("fight_start", Vector3.INF)
			for foe: int in game.order():
				if foe != HERO:
					heard.emit("wake_" + String(units[foe]["kind"]), actors[foe].position)
			await _wait(0.7)
		"turn":
			acting = id
			ui.turn(id, event["value"])
			if id == HERO:
				heard.emit("turn", Vector3.INF)
			await _wait(0.1 if id == HERO else 0.35)
		"move":
			actors[id].running = true
			actors[id].follow(event["path"])
			await actors[id].arrived
		"attack":
			await _show_attack(event, units)
		"death":
			actors[id].collapse()
			heard.emit("death_" + String(units[id]["kind"]), actors[id].position)
			ui.note("%s: гибель" % units[id]["name"])
			await _wait(0.6)
		"remedy":
			ui.heal(id, event["value"])
			heard.emit("heal", actors[id].chest_position())
			ui.note("%s: +%d здоровья" % [units[id]["name"], event["value"]])
			_float(actors[id], "+%d" % event["value"], Color("8fe3a8"))
			await _wait(0.35)
		"guard":
			ui.note("%s занимает оборону" % units[id]["name"])
			_float(actors[id], "оборона", Color("9fe0ff"))
			heard.emit("guard", actors[id].chest_position())
			await _wait(0.25)
		"end":
			acting = HERO
			showing = false
			if event["value"] < 0:
				over = true
				heard.emit("fight_lost", Vector3.INF)
				ui.banner("Солевар погиб\nR: начать заново", true)
			else:
				hero().armed = false
				ui.banner("Победа" if event["value"] > 0 else "Вы оторвались")
				ui.note("Бой окончен")
				if event["value"] > 0:
					heard.emit("fight_won", Vector3.INF)
				ended.emit()

func _show_attack(event: Dictionary, units: Array) -> void:
	var from := actors[event["unit"]]
	var to := actors[event["target"]]
	var tool: Dictionary = game.weapons(event["unit"])[event["weapon"]]
	await from.face(to.ground_position())
	if tool["range"] > 1:
		await from.prepare()
		from.strike(-0.12)
		await _fly(from, to, event["hit"], event["unit"] == HERO)
	else:
		if event["unit"] == HERO:
			heard.emit("swing", from.chest_position())
		await from.strike(0.35)
		if event["unit"] != HERO:
			heard.emit("bite", from.chest_position())
	if event["hit"]:
		to.flinch()
		heard.emit("hit_shell" if units[event["target"]]["kind"] == "gnawer" else "hit_soft", to.chest_position())
		effects.burst(to.chest_position(), Color("b8604e") if event["target"] == HERO else Color("e9d9cf"), 14, 2.6)
		ui.hurt(event["target"], event["value"])
		_float(to, "-%d" % event["value"], Color("ff8a6a"))
		ui.note("%s, %s: %d урона" % [units[event["unit"]]["name"], String(tool["name"]).to_lower(), event["value"]])
	else:
		_float(to, "мимо", Color("e8e2d8"))
		if tool["range"] > 1:
			heard.emit("miss", to.position)
		ui.note("%s, %s: мимо" % [units[event["unit"]]["name"], String(tool["name"]).to_lower()])
	await _wait(0.35)

func _fly(from: Actor, to: Actor, hit: bool, dart: bool) -> void:
	var shape := Shapes.new()
	if dart:
		shape.tube(0.025, 0.025, 0.7, Vector3.ZERO, Shapes.BONE, Vector3(90, 0, 0), 6)
		shape.tube(0.07, 0.0, 0.18, Vector3(0, 0, 0.42), Shapes.COPPER, Vector3(90, 0, 0), 6)
	else:
		shape.ball(0.11, Vector3.ZERO, Color("a9f0cf")).ball(0.07, Vector3(0, 0, -0.18), Color("a9f0cf"))
	var shot := MeshInstance3D.new()
	shot.mesh = shape.done()
	shot.material_override = _world.prop_material
	add_child(shot)
	var start := from.muzzle()
	heard.emit("shot" if dart else "spit", start)
	effects.burst(start, Color("f2efe8") if dart else Color("a9f0cf"), 9, 1.5)
	var finish := to.chest_position()
	if not hit:
		var ahead := finish - start
		finish += ahead.normalized() * 1.6 + Vector3(-ahead.z, 0, ahead.x).normalized() * 0.5
		finish.y = 0.1
	shot.position = start
	shot.look_at(finish, Vector3.UP, true)
	await create_tween().tween_property(shot, "position", finish, start.distance_to(finish) / (24.0 if dart else 13.0)).finished
	shot.queue_free()

func _float(actor: Actor, text: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.modulate = color
	label.outline_modulate = Color(0.08, 0.06, 0.06, 0.9)
	label.outline_size = 16
	label.font_size = 64
	label.pixel_size = 0.0085
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = actor.position + Vector3(0, actor.chest + 0.9, 0)
	add_child(label)
	var tween := create_tween()
	tween.tween_property(label, "position:y", label.position.y + 0.8, 0.9)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 0.4).set_delay(0.5)
	tween.parallel().tween_property(label, "outline_modulate:a", 0.0, 0.4).set_delay(0.5)
	tween.tween_callback(label.queue_free)
