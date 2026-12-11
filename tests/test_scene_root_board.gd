extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var root := Control.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	var column := Control.new()
	column.anchor_left = 0.037
	column.anchor_right = 0.963
	column.anchor_bottom = 0.5
	root.add_child(column)
	get_root().add_child(root)
	await process_frame

	# The board is the scene root's own rect.
	Geometry.apply_to_scene_root(root, 1080.0, 2400.0)
	await process_frame
	await process_frame
	await process_frame

	_t.check_equal(root.size.x, 1080.0, "the board is 1080 wide")
	_t.check_equal(root.size.y, 2400.0, "the board is 2400 tall")
	_t.check_equal(column.size.x, 1000.08, "the proportional column keeps its portrait width")
	_t.report(self)
