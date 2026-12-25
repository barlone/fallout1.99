class_name BagUi
extends CanvasLayer
## Two windows: the hero's bag on the right and the contents of a searched container.

signal taken(item: String)
signal equip(item: String, slot: int)
signal use(item: String)

var bag := PanelContainer.new()

var _things := VBoxContainer.new()
var _bag_title := Label.new()
var _search := PanelContainer.new()
var _found := VBoxContainer.new()
var _search_title := Label.new()

func _init() -> void:
	_frame(bag, _bag_title, _things)
	bag.anchor_left = 1.0
	bag.anchor_right = 1.0
	bag.offset_left = -618
	bag.offset_right = -18
	bag.offset_top = 18
	bag.visible = false

	_frame(_search, _search_title, _found)
	_search.anchor_left = 0.5
	_search.anchor_right = 0.5
	_search.anchor_top = 1.0
	_search.anchor_bottom = 1.0
	_search.offset_left = -230
	_search.offset_right = 230
	_search.offset_top = -18
	_search.offset_bottom = -18
	_search.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_search.visible = false

func _frame(panel: PanelContainer, title: Label, list: VBoxContainer) -> void:
	panel.add_theme_stylebox_override("panel", TalkUi._box(FightUi.PANEL, 16))
	add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)
	TalkUi._style(title, 20, TalkUi.NAME)
	rows.add_child(title)
	list.add_theme_constant_override("separation", 6)
	rows.add_child(list)

func _button(text: String, action: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_stylebox_override("normal", TalkUi._box(Color(FightUi.ACCENT, 0.3) if primary else Color(1, 1, 1, 0.08), 7))
	button.add_theme_stylebox_override("hover", TalkUi._box(Color(FightUi.ACCENT, 0.45), 7))
	button.add_theme_stylebox_override("pressed", TalkUi._box(Color(FightUi.ACCENT, 0.6), 7))
	button.pressed.connect(action)
	return button

static func _numbers(thing: Dictionary) -> String:
	match thing["kind"]:
		"weapon": return "урон %d-%d, до %d кл., %d действ." % [thing["min_damage"], thing["max_damage"], thing["range"], thing["cost"]]
		"armor": return "броня +%d" % thing["armor"]
		"remedy": return "здоровье +%d, в бою %d действ." % [thing["heal"], thing["cost"]]
	return ""

func _row(thing: Dictionary, details: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = thing["id"]
	row.add_theme_constant_override("separation", 10)
	row.add_child(ItemIcon.new(thing["id"], thing["slot"] > 0))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	row.add_child(words)
	var title := Label.new()
	title.text = thing["name"] + (" ×%d" % thing["count"] if thing["count"] > 1 else "")
	TalkUi._style(title, 16, FightUi.INK)
	words.add_child(title)
	for text: String in [_numbers(thing), thing["about"] if details else ""]:
		if text.is_empty():
			continue
		var line := Label.new()
		line.text = text
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size.x = 220
		TalkUi._style(line, 13, Color(FightUi.INK, 0.65) if text == thing["about"] else FightUi.ACCENT)
		words.add_child(line)
	return row

func fill_bag(game: AshGame) -> void:
	TalkUi._clear(_things)
	_bag_title.text = "Сумка      соль: %d      броня: %d" % [game.story_var("salt"), game.armor()]
	for thing: Dictionary in game.bag():
		var row := _row(thing, true)
		var id: String = thing["id"]
		match thing["kind"]:
			"weapon":
				for slot: int in [1, 2]:
					var worn: bool = thing["slot"] == slot
					var button := _button("В руке %d" % slot if worn else "Рука %d" % slot, equip.emit.bind(id, 0 if worn else slot), worn)
					button.name = "slot%d" % slot
					row.add_child(button)
			"armor":
				var worn: bool = thing["slot"] > 0
				var button := _button("Снять" if worn else "Надеть", equip.emit.bind(id, 0 if worn else 3), worn)
				button.name = "slot3"
				row.add_child(button)
			"remedy":
				row.add_child(_button("Применить", use.emit.bind(id)))
		_things.add_child(row)

func open_search(box: Dictionary) -> void:
	TalkUi._clear(_found)
	_search_title.text = box["name"]
	for thing: Dictionary in box["items"]:
		var row := _row(thing, false)
		row.add_child(_button("Взять", taken.emit.bind(thing["id"])))
		_found.add_child(row)
	_found.add_child(_button("Enter  Взять всё", taken.emit.bind(""), true))
	_search.visible = true

func close_search() -> void:
	_search.visible = false

func bag_rect() -> Rect2:
	return bag.get_global_rect()

func item_center(index: int) -> Vector2:
	var row := _found.get_child(index)
	return (row.get_child(row.get_child_count() - 1) as Control).get_global_rect().get_center()

func button_center(item: String, slot: int) -> Vector2:
	return (_things.get_node("%s/slot%d" % [item, slot]) as Control).get_global_rect().get_center()
