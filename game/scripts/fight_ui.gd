class_name FightUi
extends CanvasLayer
## Combat panel, turn order, health bars, hints under the cursor and the message log.

signal weapon_chosen(index: int)
signal guard_pressed
signal end_pressed
signal remedy_pressed

const INK := Color("f2e8da")
const PANEL := Color(0.13, 0.11, 0.11, 0.88)
const ACCENT := Color("7fd0c2")
const HURT := Color("e0765a")

var _fight: Fight
var _camera: Camera3D
var _overlay := Control.new()
var _panel := PanelContainer.new()
var _status := Label.new()
var _weapons: Array[Button] = []
var _guard := Button.new()
var _end := Button.new()
var _remedy := Button.new()
var _log := Label.new()
var _banner := Label.new()
var _lines: PackedStringArray = []
# The rules run ahead of the picture, so the interface keeps what has been shown so far.
var _health: Array[int] = []
var _order := PackedInt32Array()
var _banner_tween: Tween

func setup(fight: Fight, camera: Camera3D) -> void:
	_fight = fight
	_camera = camera
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)

	_panel.add_theme_stylebox_override("panel", _box(PANEL, 14))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 18)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	_panel.add_child(rows)
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_color", INK)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_status)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	rows.add_child(buttons)
	var tools := fight.game.weapons(Fight.HERO)
	for i in tools.size():
		var button := Button.new()
		button.toggle_mode = true
		button.pressed.connect(weapon_chosen.emit.bind(i))
		_weapons.append(button)
	_guard.text = "G  Оборона\n2 действ.   по вам -20%"
	_guard.pressed.connect(guard_pressed.emit)
	_remedy.pressed.connect(remedy_pressed.emit)
	_end.text = "Enter\nКонец хода"
	_end.pressed.connect(end_pressed.emit)
	for button: Button in _weapons + ([_guard, _remedy, _end] as Array[Button]):
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 15)
		button.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.07), 10))
		button.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.15), 10))
		button.add_theme_stylebox_override("pressed", _box(Color(ACCENT, 0.35), 10))
		button.add_theme_stylebox_override("disabled", _box(Color(1, 1, 1, 0.03), 10))
		buttons.add_child(button)

	_log.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 18)
	_log.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_outline(_log, 15)
	add_child(_log)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 110)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outline(_banner, 44)
	add_child(_banner)

func _box(color: Color, margin: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.set_content_margin_all(margin)
	return box

func _outline(label: Label, size: int) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", INK)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", maxi(6, size / 4))

func end_button_center() -> Vector2:
	return _end.get_global_rect().get_center()

func note(text: String) -> void:
	_lines.append(text)
	if _lines.size() > 7:
		_lines.remove_at(0)
	_log.text = "\n".join(_lines)

func banner(text: String, stay := false) -> void:
	if _banner_tween:
		_banner_tween.kill()
	_banner.text = text
	_banner.modulate.a = 1.0
	if not stay:
		_banner_tween = create_tween()
		_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.6).set_delay(1.0)

func begin() -> void:
	_lines.clear()
	_health.clear()
	for unit: Dictionary in _fight.start_units:
		_health.append(unit["health"])

func shown_health(unit: int) -> int:
	return _health[unit]

func turn(unit: int, round_number: int) -> void:
	if not _fight.game.order().is_empty():
		_order = _fight.game.order()
	if unit == Fight.HERO:
		note("Раунд %d, ваш ход" % round_number)

func heal(unit: int, health: int) -> void:
	_health[unit] += health

func hurt(unit: int, damage: int) -> void:
	_health[unit] = maxi(0, _health[unit] - damage)

func _process(_delta: float) -> void:
	if _fight == null:
		return
	var mine := _fight.players_turn()
	var fighting := _fight.showing
	_panel.visible = fighting
	_log.visible = fighting or _fight.over
	if fighting:
		var units := _fight.game.units()
		var me: Dictionary = units[Fight.HERO]
		var health := _health[Fight.HERO]
		_status.text = "Здоровье %d / %d      Действия %s" % [health, me["max_health"], "●".repeat(me["actions"]) + "○".repeat(me["max_actions"] - me["actions"])] if mine else "Здоровье %d / %d      Ход противника" % [health, me["max_health"]]
		var tools := _fight.game.weapons(Fight.HERO)
		for i in _weapons.size():
			_weapons[i].set_pressed_no_signal(i == _fight.weapon)
			var ammo: String = tools[i]["ammo"]
			var left := _fight.game.count(ammo) if ammo else 1
			var title := "%d  %s" % [i + 1, tools[i]["name"]] + (" (%d)" % left if ammo else "")
			_weapons[i].text = "%s\n%d действ.  урон %d-%d  до %d кл." % [title, tools[i]["cost"], tools[i]["min_damage"], tools[i]["max_damage"], tools[i]["range"]]
			_weapons[i].disabled = not mine or tools[i]["cost"] > me["actions"] or left < 1
		var remedy := _fight.remedy()
		_remedy.text = "H  Лечиться\nнечем" if remedy.is_empty() else "H  %s (%d)\n%d действ.  +%d" % [remedy["name"], remedy["count"], remedy["cost"], remedy["heal"]]
		_remedy.disabled = not mine or remedy.is_empty() or remedy["cost"] > me["actions"] or me["health"] >= me["max_health"]
		_guard.disabled = not mine or me["actions"] < 2
		_end.disabled = not mine
	_overlay.queue_redraw()

func _text(at: Vector2, text: String, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var start := at - Vector2(width / 2.0, 0)
	_overlay.draw_string_outline(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
	_overlay.draw_string(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func _draw_overlay() -> void:
	if not _fight.showing:
		return
	var units := _fight.game.units()
	for i in _order:
		var unit: Dictionary = units[i]
		var health := _health[i]
		if health <= 0:
			continue
		var actor := _fight.actors[i]
		var at := _camera.unproject_position(actor.position + Vector3(0, actor.chest + 0.75, 0))
		var bar := Rect2(at - Vector2(32, 0), Vector2(64, 7))
		_overlay.draw_rect(bar.grow(2), Color(0, 0, 0, 0.7))
		_overlay.draw_rect(Rect2(bar.position, Vector2(64.0 * health / unit["max_health"], 7)), ACCENT if i == Fight.HERO else HURT)
		if unit["guarding"]:
			_text(at - Vector2(0, 6), "оборона", 13, Color("9fe0ff"))
	# Turn order along the top.
	var x := _overlay.size.x / 2.0 - _order.size() * 66.0
	for i in _order:
		var chip := Rect2(x, 16, 126, 32)
		var active := i == _fight.acting
		_overlay.draw_rect(chip, Color(ACCENT, 0.55) if active else PANEL)
		_text(chip.get_center() + Vector2(0, 5), units[i]["name"], 15, INK if _health[i] > 0 else Color(INK, 0.35))
		x += 132.0
	if _fight.players_turn():
		_draw_hint()

func _draw_hint() -> void:
	var mouse := _overlay.get_local_mouse_position()
	if _panel.get_global_rect().has_point(mouse):
		return
	var foe := _fight.foe_at(mouse)
	if foe >= 0:
		var aim := _fight.game.aim(foe, _fight.weapon)
		var text: String = aim["problem"]
		if text.is_empty():
			text = "Попадание %d%%" % aim["chance"] + (", цель в укрытии" if aim["cover"] else "")
		_text(mouse - Vector2(0, 22), text, 18, ACCENT if aim["problem"] == "" else HURT)
		return
	var cost := _fight.cost_to(_fight.hex_under(mouse))
	if cost > 0:
		_text(mouse - Vector2(0, 18), "Шаги: %d" % cost, 16, INK)
