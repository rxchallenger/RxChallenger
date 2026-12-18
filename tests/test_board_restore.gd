extends SceneTree
## The round trip of the portrait board: landscape forces the scene root's
## own rect, portrait puts it back the way it was authored.

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var layout := get_root().get_node_or_null("BoardLayout")
	if layout == null:
		_t.check(false, "the BoardLayout autoload is registered")
		_t.report(self)
		return

	# The content scale policy in scripts/global.gd keeps the portrait aspect
	# in landscape, which would letterbox the window and leave no room for a
	# board to be centred in.  The plan makes the policy expand in both
	# orientations, so the handler is taken off for the length of this test.
	_free_content_scale_policy()

	# The scene root of a normal scene: full-rect, so its width follows the
	# parent and its position belongs to the scene's AnimationPlayer.
	var root := Control.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	get_root().add_child(root)

	# The scene root of a SilentWolf scene: anchored in the middle with fixed
	# offsets, so its position follows from its offsets.
	var anchored := Control.new()
	anchored.anchor_left = 0.5
	anchored.anchor_top = 0.5
	anchored.anchor_right = 0.5
	anchored.anchor_bottom = 0.5
	anchored.offset_left = -540.0
	anchored.offset_top = -960.0
	anchored.offset_right = -540.0
	anchored.offset_bottom = -960.0
	get_root().add_child(anchored)

	current_scene = root
	await _settle()

	# --- Portrait: a root the board never touched stays untouched. -------
	var portrait_anchors := _anchors(root)
	var portrait_offsets := _offsets(root)
	var portrait_size := root.size
	var portrait_position := root.position
	layout.apply_now()
	await _settle()
	_t.check_equal(root.anchor_left, portrait_anchors.x, "a portrait run leaves the anchor alone")
	_t.check_equal(root.anchor_right, portrait_anchors.z, "a portrait run leaves the anchor alone")
	_t.check_equal(root.offset_left, portrait_offsets.x, "a portrait run leaves the offset alone")
	_t.check_equal(root.offset_right, portrait_offsets.z, "a portrait run leaves the offset alone")
	_t.check_equal(root.size.x, portrait_size.x, "a portrait run leaves the size alone")
	_t.check_equal(root.size.y, portrait_size.y, "a portrait run leaves the size alone")
	_t.check_equal(root.position.x, portrait_position.x, "a portrait run leaves the position alone")

	# --- Landscape: the board is the scene root's own rect, centred. ------
	await _set_window_size(Vector2i(2400, 1080))
	var visible_width: float = get_root().get_visible_rect().size.x
	var visible_height: float = get_root().get_visible_rect().size.y
	var board_width: float = Geometry.board_width_for(Vector2(2400, 1080))
	var expected_offset: float = (visible_width - board_width) * 0.5
	_t.check(expected_offset > 0.0, "the landscape window leaves room for the board to be centred")

	layout.apply_now()
	await _settle()
	_t.check_equal(root.size.x, board_width, "the board is as wide as the portrait width of the device")
	_t.check_equal(root.size.y, Geometry.BOARD_HEIGHT, "the board is as tall as the design height")
	_t.check_equal(root.position.x, expected_offset, "the board is centred in the visible rect")
	_t.check_equal(root.anchor_left, 0.0, "the board pins its anchors to the top left")
	_t.check_equal(root.anchor_right, 0.0, "the board pins its anchors to the top left")

	# The write is absolute: a second call lands on the same rect.
	layout.apply_now()
	await _settle()
	_t.check_equal(root.position.x, expected_offset, "applying the board twice does not move it further")

	# --- Back to portrait: the slide value survives, the board's share does
	#     not.  The animation writes the design value plus the board offset
	#     while the device is in landscape.
	var design_slide: float = 1080.0
	root.position.x = design_slide + expected_offset
	await _settle()
	await _set_window_size(Vector2i(1080, 2400))
	layout.apply_now()
	await _settle()
	_t.check_equal(root.position.x, design_slide, "the slide value comes back without the board offset")
	_t.check_equal(root.anchor_left, portrait_anchors.x, "the root is anchored the way it was authored")
	_t.check_equal(root.anchor_top, portrait_anchors.y, "the root is anchored the way it was authored")
	_t.check_equal(root.anchor_right, portrait_anchors.z, "the root is anchored the way it was authored")
	_t.check_equal(root.anchor_bottom, portrait_anchors.w, "the root is anchored the way it was authored")
	_t.check_equal(root.size.x, get_root().get_visible_rect().size.x, "the root follows the parent again")
	_t.check_equal(root.size.y, get_root().get_visible_rect().size.y, "the root follows the parent again")

	# A portrait run after the restore changes nothing.
	var restored_offsets := _offsets(root)
	var restored_size := root.size
	var restored_position := root.position
	layout.apply_now()
	await _settle()
	_t.check_equal(root.offset_left, restored_offsets.x, "a second portrait run leaves the offset alone")
	_t.check_equal(root.size.x, restored_size.x, "a second portrait run leaves the size alone")
	_t.check_equal(root.position.x, restored_position.x, "a second portrait run leaves the position alone")

	# --- An anchored root with fixed offsets comes back exactly. ---------
	current_scene = anchored
	await _settle()
	var authored_anchors := _anchors(anchored)
	var authored_offsets := _offsets(anchored)

	await _set_window_size(Vector2i(2400, 1080))
	layout.apply_now()
	await _settle()
	_t.check_equal(anchored.size.x, board_width, "the anchored root is the board too")
	_t.check_equal(anchored.position.x, expected_offset, "the anchored root is centred too")

	await _set_window_size(Vector2i(1080, 2400))
	layout.apply_now()
	await _settle()
	_t.check_equal(anchored.anchor_left, authored_anchors.x, "the anchored root keeps its authored anchor")
	_t.check_equal(anchored.anchor_top, authored_anchors.y, "the anchored root keeps its authored anchor")
	_t.check_equal(anchored.anchor_right, authored_anchors.z, "the anchored root keeps its authored anchor")
	_t.check_equal(anchored.anchor_bottom, authored_anchors.w, "the anchored root keeps its authored anchor")
	_t.check_equal(anchored.offset_left, authored_offsets.x, "the anchored root keeps its authored offset")
	_t.check_equal(anchored.offset_top, authored_offsets.y, "the anchored root keeps its authored offset")
	_t.check_equal(anchored.offset_right, authored_offsets.z, "the anchored root keeps its authored offset")
	_t.check_equal(anchored.offset_bottom, authored_offsets.w, "the anchored root keeps its authored offset")

	_t.report(self)


## The anchors of a control, in the order the meta value uses them.
func _anchors(control: Control) -> Vector4:
	return Vector4(control.anchor_left, control.anchor_top, control.anchor_right, control.anchor_bottom)


## The offsets of a control, in the order the meta value uses them.
func _offsets(control: Control) -> Vector4:
	return Vector4(control.offset_left, control.offset_top, control.offset_right, control.offset_bottom)


## Lets the deferred calls of the autoload run and the layout settle.
func _settle() -> void:
	await process_frame
	await process_frame


## Resizes the window and waits for the content scale to follow.
func _set_window_size(size: Vector2i) -> void:
	get_root().size = size
	await _settle()


## Takes the content scale policy of scripts/global.gd off the window, so
## the window keeps the expand aspect in landscape and the viewport covers
## the whole window.
func _free_content_scale_policy() -> void:
	var global_node := get_root().get_node_or_null("ScriptGlobal")
	if global_node == null:
		return
	var callback := Callable(global_node, "_on_window_size_changed")
	if get_root().size_changed.is_connected(callback):
		get_root().size_changed.disconnect(callback)
