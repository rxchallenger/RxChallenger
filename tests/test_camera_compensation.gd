extends SceneTree
## The camera compensation for the portrait board.
##
## A Camera2D with anchor_mode = FIXED_TOP_LEFT cancels every ancestor
## offset, so the board's centring offset has to be given back to the
## camera explicitly.  The compensation is measured, not derived: the
## numbers below come from the engine, not from the formula.

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var root := Control.new()
	var column := Control.new()
	column.anchor_left = 0.037
	column.anchor_right = 0.963
	root.add_child(column)
	var camera := Camera2D.new()
	camera.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 3.0
	root.add_child(camera)
	get_root().add_child(root)
	await process_frame

	# The camera was authored at the origin of the scene root.
	var authored_position := camera.position

	Geometry.apply_to_scene_root(root, 1080.0, 2400.0)
	Geometry.apply_camera(camera, 2126.5)
	camera.make_current()
	await process_frame

	# The board's left edge stays at offset_x at every zoom and at every
	# position of the scene root.
	for zoom in [1.0, 1.00001, 1.15, 1.3]:
		for root_x in [0.0, 1080.0]:
			camera.zoom = Vector2(zoom, zoom)
			root.position = Vector2(root_x, 0.0)
			Geometry.update_camera_offset(camera)
			camera.reset_smoothing()
			await process_frame
			var board_left: float = (get_root().get_canvas_transform() * root.global_position).x
			_t.check_equal(board_left, 2126.5, "board left edge at zoom %s, root x %s" % [zoom, root_x])

	_t.check_equal(column.size.x, 1000.08, "the column keeps its portrait width")
	_t.check_equal(camera.offset.x, Geometry.camera_offset_x(2126.5, 1.3), "the camera offset follows the zoom")

	# --- The portrait round trip: the compensation comes back. -----------
	Geometry.restore_camera(camera)
	await process_frame
	_t.check_equal(camera.position.x, authored_position.x, "the camera is back at its authored position")
	_t.check_equal(camera.position.y, authored_position.y, "the camera is back at its authored position")
	_t.check_equal(camera.offset.x, 0.0, "the camera offset is given back in portrait")
	_t.check_equal(camera.offset.y, 0.0, "the camera offset is given back in portrait")

	# --- A camera that was never compensated is left alone. -------------
	var untouched := Camera2D.new()
	untouched.position = Vector2(37.0, 11.0)
	untouched.offset = Vector2(5.0, -3.0)
	root.add_child(untouched)
	await process_frame
	Geometry.update_camera_offset(untouched)
	_t.check_equal(untouched.offset.x, 5.0, "a camera that was never compensated keeps its offset through a zoom refresh")
	_t.check_equal(untouched.offset.y, -3.0, "a camera that was never compensated keeps its offset through a zoom refresh")
	Geometry.restore_camera(untouched)
	_t.check_equal(untouched.position.x, 37.0, "a camera that was never compensated keeps its position")
	_t.check_equal(untouched.position.y, 11.0, "a camera that was never compensated keeps its position")
	_t.check_equal(untouched.offset.x, 5.0, "a camera that was never compensated keeps its offset")
	_t.check_equal(untouched.offset.y, -3.0, "a camera that was never compensated keeps its offset")

	# --- The compensation is composed with the authored offset. ---------
	var authored := Camera2D.new()
	authored.position = Vector2(37.0, 11.0)
	authored.offset = Vector2(5.0, -3.0)
	authored.zoom = Vector2(1.3, 1.3)
	root.add_child(authored)
	await process_frame

	Geometry.apply_camera(authored, 2126.5)
	_t.check_equal(authored.offset.x, 5.0 + Geometry.camera_offset_x(2126.5, authored.zoom.x), "the compensation is composed with the authored offset")
	_t.check_equal(authored.offset.y, -3.0, "the authored vertical offset survives the landscape board")

	authored.zoom = Vector2(1.15, 1.15)
	Geometry.update_camera_offset(authored)
	_t.check_equal(authored.offset.x, 5.0 + Geometry.camera_offset_x(2126.5, 1.15), "the zoom refresh composes with the authored offset")
	_t.check_equal(authored.offset.y, -3.0, "the zoom refresh keeps the authored vertical offset")

	Geometry.restore_camera(authored)
	_t.check_equal(authored.offset.x, 5.0, "the authored offset comes back in portrait")
	_t.check_equal(authored.offset.y, -3.0, "the authored offset comes back in portrait")
	_t.check_equal(authored.position.x, 37.0, "the authored position comes back in portrait")
	_t.check_equal(authored.position.y, 11.0, "the authored position comes back in portrait")

	_t.report(self)
