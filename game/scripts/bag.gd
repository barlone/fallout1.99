class_name Bag
extends Node3D
## The hero's things and everything that can be searched on the map.

var ui := BagUi.new()

var _fight: Fight
var _people: People
var _camera: Camera3D
var _boxes: Array[Dictionary] = []
var _labels: Array[Label3D] = []
var _wanted := -1
var _open := -1

func setup(fight: Fight, people: People, camera: Camera3D) -> void:
	_fight = fight
	_people = people
	_camera = camera
	add_child(ui)
	ui.taken.connect(take)
	ui.equip.connect(_equip)
	ui.use.connect(_use)
	_fight.ended.connect(_refresh)
	_refresh()

func _refresh() -> void:
	_boxes = _fight.game.containers()
	while _labels.size() < _boxes.size():
		var box := _boxes[_labels.size()]
		_labels.append(_people.name_label(Vector3(box["at"].x, 1.15 if box["unit"] < 0 else 0.9, box["at"].y), box["name"], self))
	_fight.hero().wear_vest(_fight.game.armor() > 1)
	if ui.bag.visible:
		ui.fill_bag(_fight.game)

func searching() -> bool:
	return _open >= 0

func _free() -> bool:
	return not (_fight.busy or _fight.over or _fight.game.in_combat() or _people.talking())

func container_at(screen: Vector2) -> int:
	var best := -1
	var closest := 0.7 * get_viewport().get_visible_rect().size.y / _camera.size
	for i in _boxes.size():
		if _boxes[i]["items"].is_empty():
			continue
		var gap := _camera.unproject_position(Vector3(_boxes[i]["at"].x, 0.35, _boxes[i]["at"].y)).distance_to(screen)
		if gap < closest:
			closest = gap
			best = i
	return best

func approach(container: int, run: bool) -> bool:
	if not _free():
		return false
	forget()
	var path := _fight.game.search_path(_fight.hero().next_stop(), container)
	if path.is_empty():
		return false
	_fight.hero().running = run
	_fight.hero().follow(path)
	_wanted = container
	return true

## Drops the intention to search and closes the search window.
func forget() -> void:
	_wanted = -1
	_open = -1
	ui.close_search()

func _process(_delta: float) -> void:
	if _fight == null:
		return
	var free := _free()
	var hero := _fight.hero()
	var hovered := container_at(get_viewport().get_mouse_position()) if free else -1
	for i in _labels.size():
		var spot := Vector2(_boxes[i]["at"])
		_labels[i].visible = free and i != _open and not _boxes[i]["items"].is_empty() and (i == hovered or spot.distance_to(hero.ground_position()) < 3.5)
	if not free:
		if _wanted >= 0 or _open >= 0:
			forget()
	elif _wanted >= 0 and not hero.is_walking():
		var container := _wanted
		_wanted = -1
		_fight.game.place_hero(hero.ground_position())
		if _fight.game.can_search(hero.ground_position(), container):
			_open = container
			hero.face(_boxes[container]["at"])
			ui.open_search(_boxes[container])

func take(item: String) -> void:
	if not searching():
		return
	var found: Array = _boxes[_open]["items"]
	if not _fight.game.take(_open, item):
		return
	for thing: Dictionary in found:
		if item.is_empty() or thing["id"] == item:
			_people.ui.news("Взято: %s" % thing["name"] + (" ×%d" % thing["count"] if thing["count"] > 1 else ""), "take")
	_refresh()
	_people.announce()
	if _boxes[_open]["items"].is_empty():
		forget()
	else:
		ui.open_search(_boxes[_open])

func toggle() -> void:
	ui.bag.visible = not ui.bag.visible
	_refresh()

func close_bag() -> void:
	ui.bag.visible = false

func _equip(item: String, slot: int) -> void:
	if _fight.equip(item, slot):
		_refresh()

func _use(item: String) -> void:
	if _fight.heal(item):
		_refresh()

## Keyboard of the search window; returns true when the event is used up.
func handle(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	match event.physical_keycode:
		KEY_ENTER, KEY_KP_ENTER:
			if searching():
				take("")
				return true
		KEY_ESCAPE:
			if searching() or ui.bag.visible:
				forget()
				close_bag()
				return true
	return false
