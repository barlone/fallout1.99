class_name TalkUi
extends CanvasLayer
## Conversation panel, list of errands and short news.

signal reply_chosen(index: int)
signal announced(sound: String)

const NAME := Color("ffcf8a")

var journal := PanelContainer.new()

var _panel := PanelContainer.new()
var _name := Label.new()
var _text := Label.new()
var _replies := VBoxContainer.new()
var _entries := VBoxContainer.new()
var _news := VBoxContainer.new()

func _init() -> void:
	_panel.add_theme_stylebox_override("panel", _box(FightUi.PANEL, 20))
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -430
	_panel.offset_right = 430
	_panel.offset_bottom = -18
	_panel.offset_top = -18
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.visible = false
	add_child(_panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	_panel.add_child(rows)
	_style(_name, 20, NAME)
	_style(_text, 18, FightUi.INK)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_constant_override("line_spacing", 5)
	_text.custom_minimum_size.x = 820 # wrapped text needs a width to know its height
	_replies.add_theme_constant_override("separation", 4)
	for node: Control in [_name, _text, _replies]:
		rows.add_child(node)

	journal.add_theme_stylebox_override("panel", _box(FightUi.PANEL, 20))
	journal.anchor_left = 1.0
	journal.anchor_right = 1.0
	journal.offset_left = -438
	journal.offset_right = -18
	journal.offset_top = 18
	journal.visible = false
	add_child(journal)
	_entries.add_theme_constant_override("separation", 8)
	journal.add_child(_entries)

	_news.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 64)
	_news.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_news.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_news)

static func _box(color: Color, margin: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.set_content_margin_all(margin)
	return box

static func _style(label: Label, size: int, color: Color) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)

static func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

func open(who: String, text: String, replies: PackedStringArray) -> void:
	_name.text = who
	_text.text = text
	_clear(_replies)
	for i in replies.size():
		var button := Button.new()
		button.text = "%d.  %s" % [i + 1, replies[i]]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 17)
		button.add_theme_color_override("font_color", FightUi.ACCENT)
		button.add_theme_color_override("font_hover_color", Color.WHITE)
		button.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.04), 8))
		button.add_theme_stylebox_override("hover", _box(Color(FightUi.ACCENT, 0.25), 8))
		button.add_theme_stylebox_override("pressed", _box(Color(FightUi.ACCENT, 0.4), 8))
		button.pressed.connect(reply_chosen.emit.bind(i))
		_replies.add_child(button)
	_panel.visible = true

func close() -> void:
	_panel.visible = false

func panel_rect() -> Rect2:
	return _panel.get_global_rect()

func reply_center(index: int) -> Vector2:
	return (_replies.get_child(index) as Control).get_global_rect().get_center()

func fill_journal(entries: Array[Dictionary]) -> void:
	_clear(_entries)
	var title := Label.new()
	title.text = "Дела"
	_style(title, 22, NAME)
	_entries.add_child(title)
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "Пока ничего. Поговорите с жителями."
		_style(empty, 16, FightUi.INK)
		_entries.add_child(empty)
	for done: bool in [false, true]:
		for entry: Dictionary in entries:
			if entry["done"] != done:
				continue
			var head := Label.new()
			head.text = ("✓ " if done else "") + String(entry["title"])
			_style(head, 18, Color(FightUi.ACCENT, 0.6) if done else FightUi.ACCENT)
			var text := Label.new()
			text.text = entry["text"]
			text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text.custom_minimum_size.x = 380
			_style(text, 16, Color(FightUi.INK, 0.6) if done else FightUi.INK)
			_entries.add_child(head)
			_entries.add_child(text)

func news(text: String, sound := "news") -> void:
	announced.emit(sound)
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style(label, 20, NAME)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 7)
	_news.add_child(label)
	var tween := label.create_tween()
	tween.tween_property(label, "modulate:a", 0.0, 0.8).set_delay(3.0)
	tween.tween_callback(label.queue_free)
