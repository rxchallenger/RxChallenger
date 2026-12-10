extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# The board width is the portrait width of the same device.
	_t.check_equal(Geometry.board_width_for(Vector2(2400, 1080)), 1080.0, "landscape phone board width")
	_t.check_equal(Geometry.board_width_for(Vector2(1080, 2400)), 1080.0, "portrait phone board width")
	_t.check_equal(Geometry.board_width_for(Vector2(2560, 1600)), 1500.0, "tablet board width")
	# The offset is measured against the logical viewport width.
	_t.check_equal(Geometry.board_offset_x(5333.0, 1080.0), 2126.5, "landscape phone board offset")
	_t.check_equal(Geometry.board_offset_x(1080.0, 1080.0), 0.0, "portrait board offset")
	_t.check(Geometry.is_landscape(Vector2(2400, 1080)), "2400x1080 is landscape")
	_t.check(not Geometry.is_landscape(Vector2(1080, 2400)), "1080x2400 is portrait")
	_t.check(not Geometry.is_landscape(Vector2(1080, 1080)), "a square window counts as portrait")
	# Portrait keeps the visible rect, so nothing about the layout changes.
	_t.check_equal(Geometry.board_width_for_layout(Vector2(1080, 2400), 1178.0), 1178.0, "portrait board is the visible rect")
	_t.check_equal(Geometry.board_width_for_layout(Vector2(2400, 1080), 5333.0), 1080.0, "landscape board keeps the portrait width")
	_t.check_equal(Geometry.board_offset_for_layout(Vector2(1080, 2400), 1178.0), 0.0, "portrait offset is zero")
	_t.check_equal(Geometry.board_offset_for_layout(Vector2(2400, 1080), 5333.0), 2126.5, "landscape offset centres the board")
	_t.report(self)
