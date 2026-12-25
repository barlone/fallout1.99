class_name ItemIcon
extends Control
## A small drawn picture of a thing; coordinates are in a 40 by 40 square.

const COPPER := Color("9cc4ba")
const WOOD := Color("a98a6a")
const BONE := Color("efe6d6")
const PLUM := Color("9a7184")
const RED := Color("cf7a5b")

var _id: String
var _worn: bool

func _init(id: String, worn: bool) -> void:
	_id = id
	_worn = worn
	custom_minimum_size = Vector2(44, 44)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _shape(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)

func _draw() -> void:
	draw_rect(Rect2(0, 0, 44, 44), Color(1, 1, 1, 0.07))
	if _worn:
		draw_rect(Rect2(1, 1, 42, 42), FightUi.ACCENT, false, 2.0)
	draw_set_transform(Vector2(2, 2))
	match _id:
		"gun":
			draw_line(Vector2(6, 30), Vector2(16, 24), WOOD, 7.0)
			draw_line(Vector2(14, 25), Vector2(33, 13), COPPER, 4.0)
			draw_line(Vector2(33, 13), Vector2(38, 10), BONE, 2.0)
			draw_circle(Vector2(18, 28), 4.0, RED)
		"scraper":
			draw_line(Vector2(8, 33), Vector2(24, 17), WOOD, 4.0)
			_shape([Vector2(20, 13), Vector2(28, 21), Vector2(36, 12), Vector2(29, 5)], COPPER)
		"hook":
			draw_line(Vector2(6, 35), Vector2(27, 14), WOOD, 3.0)
			draw_arc(Vector2(26, 10), 7.0, -2.4, 1.9, 14, COPPER, 3.5)
			draw_line(Vector2(27, 14), Vector2(35, 5), COPPER, 3.0)
		"vest":
			for i in 3:
				_shape([Vector2(6 + i * 10, 11), Vector2(15 + i * 10, 11), Vector2(14 + i * 10, 32), Vector2(7 + i * 10, 32)], PLUM.lightened(0.12 * (i % 2)))
			draw_line(Vector2(6, 9), Vector2(35, 9), WOOD, 3.0)
		"flask":
			draw_circle(Vector2(20, 24), 11.0, COPPER)
			draw_rect(Rect2(16, 6, 8, 9), WOOD)
			draw_arc(Vector2(20, 24), 7.0, 2.6, 4.2, 8, Color.WHITE, 2.0)
		"bandage":
			draw_circle(Vector2(18, 21), 11.0, BONE)
			draw_arc(Vector2(18, 21), 6.0, 0, TAU, 18, Color("b9ab98"), 1.5)
			_shape([Vector2(20, 27), Vector2(36, 27), Vector2(36, 33), Vector2(18, 32)], BONE)
		"darts":
			for i in 3:
				var from := Vector2(6 + i * 6, 34)
				draw_line(from, from + Vector2(14, -24), BONE, 2.0)
				draw_circle(from + Vector2(14, -24), 2.6, COPPER)
		"plate":
			_shape([Vector2(8, 14), Vector2(20, 6), Vector2(33, 13), Vector2(30, 31), Vector2(12, 33)], PLUM)
			draw_line(Vector2(14, 15), Vector2(27, 28), PLUM.lightened(0.3), 2.0)
		"crystal":
			_shape([Vector2(9, 33), Vector2(12, 14), Vector2(17, 8), Vector2(20, 33)], Color("f3e3da"))
			_shape([Vector2(20, 33), Vector2(24, 19), Vector2(29, 15), Vector2(32, 33)], Color("e7b6a4"))
		"valve":
			draw_arc(Vector2(20, 15), 9.0, 0, TAU, 20, Color("d9b25f"), 3.5)
			for i in 3:
				draw_line(Vector2(20, 15), Vector2(20, 15) + Vector2.from_angle(i * TAU / 3.0) * 9.0, Color("d9b25f"), 2.5)
			draw_rect(Rect2(17, 24, 6, 11), Color("b08d45"))
		"letter":
			_shape([Vector2(7, 9), Vector2(33, 7), Vector2(34, 31), Vector2(8, 33)], BONE)
			for i in 4:
				draw_line(Vector2(12, 15 + i * 4), Vector2(28 - (i % 2) * 6, 14 + i * 4), Color("8b7d6c"), 1.5)
		_:
			draw_circle(Vector2(20, 20), 9.0, RED)
	draw_set_transform(Vector2.ZERO)
