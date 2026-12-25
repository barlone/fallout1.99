class_name People
extends Node3D
## Residents of the location and everything around talking to them.

var residents: Array[Actor] = []
var ui := TalkUi.new()

var _fight: Fight
var _camera: Camera3D
var _world: World
var _names: Array[String] = []
var _labels: Array[Label3D] = []
var _wanted := -1 # whom the hero is walking to
var _partner := -1
var _known := {} # errand id -> last text shown, to announce news

func setup(fight: Fight, camera: Camera3D, world: World) -> void:
	_fight = fight
	_camera = camera
	_world = world
	for person: Dictionary in fight.game.people():
		var actor := Resident.new(person["id"], person["yaw"], world.figure_material)
		actor.position = Vector3(person["at"].x, 0, person["at"].y)
		add_child(actor)
		residents.append(actor)
		_names.append(person["name"])
		_labels.append(name_label(actor.position + Vector3(0, 2.15, 0), person["name"], self))
	add_child(ui)
	ui.reply_chosen.connect(answer)
	fight.ended.connect(announce)

static func name_label(at: Vector3, text: String, parent: Node3D) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 48
	label.outline_size = 14
	label.pixel_size = 0.0075
	label.modulate = Color("f2e8da")
	label.outline_modulate = Color(0.08, 0.06, 0.06, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = at
	label.visible = false
	parent.add_child(label)
	return label

func talking() -> bool:
	return _partner >= 0

## Point between the two who talk, moved down the screen to leave room for the panel.
func focus() -> Vector3:
	var middle := (residents[_partner].position + _fight.hero().position) / 2.0
	var down := Vector3(_camera.basis.z.x, 0, _camera.basis.z.z).normalized()
	return middle + down * 2.2

func person_at(screen: Vector2) -> int:
	return Actor.pick(residents, _camera, screen, func(_i: int) -> bool: return true)

func approach(person: int, run: bool) -> bool:
	if talking() or _fight.busy or _fight.over or _fight.game.in_combat():
		return false
	var path := _fight.game.talk_path(_fight.hero().next_stop(), person)
	if path.is_empty():
		return false
	_fight.hero().running = run
	_fight.hero().follow(path)
	_wanted = person
	return true

func forget() -> void:
	_wanted = -1

func _process(_delta: float) -> void:
	if _fight == null:
		return
	var hero := _fight.hero()
	var free := not (_fight.busy or _fight.over or _fight.game.in_combat())
	var hovered := person_at(get_viewport().get_mouse_position()) if free and not talking() else -1
	for i in residents.size():
		_labels[i].visible = free and not talking() and (i == hovered or residents[i].position.distance_to(hero.position) < 5.0)
	if not free:
		_wanted = -1
	elif _wanted >= 0 and not hero.is_walking():
		var person := _wanted
		_wanted = -1
		_begin(person)

func _begin(person: int) -> void:
	_fight.game.place_hero(_fight.hero().ground_position())
	if not _with_news(_fight.game.talk.bind(person)):
		return
	_partner = person
	var actor := residents[person] as Resident
	actor.speaking = true
	actor.face(_fight.hero().ground_position())
	_fight.hero().face(actor.ground_position())
	_show()

func answer(index: int) -> void:
	if talking() and _with_news(_fight.game.reply.bind(index)):
		_show()

## Runs a step of the conversation and announces what the hero gained or paid.
func _with_news(step: Callable) -> bool:
	var salt := _fight.game.story_var("salt")
	var health: int = _fight.game.units()[Fight.HERO]["health"]
	var accuracy := _fight.game.story_var("hero_accuracy")
	var before := {}
	for thing: Dictionary in _fight.game.bag():
		before[thing["id"]] = thing["count"]
	if not step.call():
		return false
	for thing: Dictionary in _fight.game.bag():
		var more: int = thing["count"] - before.get(thing["id"], 0)
		if more > 0:
			ui.news("Получено: %s" % thing["name"] + (" ×%d" % more if more > 1 else ""), "take")
	var change := _fight.game.story_var("salt") - salt
	if change != 0:
		ui.news("Соль: %+d" % change, "salt")
	change = int(_fight.game.units()[Fight.HERO]["health"]) - health
	if change > 0:
		ui.news("Здоровье: %+d" % change)
	change = _fight.game.story_var("hero_accuracy") - accuracy
	if change > 0:
		ui.news("Меткость: %+d%%" % change)
	return true

func _show() -> void:
	announce()
	if _fight.game.talking():
		ui.open(_names[_partner], _fight.game.talk_text(), _fight.game.replies())
	else:
		stop()

func stop() -> void:
	_fight.game.leave_talk()
	ui.close()
	if _partner < 0:
		return
	var actor := residents[_partner] as Resident
	_partner = -1
	actor.speaking = false
	actor.create_tween().tween_property(actor, "rotation:y", actor.rotation.y + angle_difference(actor.rotation.y, actor.home_yaw), 0.8).set_delay(1.0)

## Tells about new and changed errands; also called after fights.
func announce() -> void:
	for entry: Dictionary in _fight.game.journal():
		var before: String = _known.get(entry["id"], "")
		if before == entry["text"]:
			continue
		_known[entry["id"]] = entry["text"]
		ui.news(("Новое дело: %s" if before.is_empty() else "Дело сделано: %s" if entry["done"] else "Дело: %s") % entry["title"])
	ui.fill_journal(_fight.game.journal())

func toggle_journal() -> void:
	ui.fill_journal(_fight.game.journal())
	ui.journal.visible = not ui.journal.visible

## Keyboard during a conversation; returns true when the event is used up.
func handle(event: InputEvent) -> bool:
	if not talking():
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_9:
			answer(event.physical_keycode - KEY_1)
			return true
		if event.physical_keycode == KEY_ESCAPE:
			stop()
			return true
	return event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
