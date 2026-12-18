extends RefCounted
## The geometry of the portrait board.
##
## The board is the portrait-proportioned rect that holds the game UI.  In
## landscape it is centred in the visible rect, so the game keeps the layout
## it has in portrait while the background fills the whole window.
##
## Every function here is pure: it takes the window size and the visible
## width and returns a number.  Nothing in this script touches the tree, so
## it can be unit tested without a running scene.
##
## The script has no class_name on purpose.  It is reached with preload(),
## because a class_name would have to be registered in the editor's global
## script class cache before a headless --script run can resolve it.

## The logical height of the board.  It is the design height of the game and
## it never changes.
const BOARD_HEIGHT := 2400.0

## Meta key that remembers the rect a root was authored with, before the board
## overwrote it.  The portrait layout is restored from it when the device
## turns back.
const ROOT_RECT_META := &"rx_board_root_rect"

## Meta key that remembers the board offset a root was last placed at, so
## the restore can take exactly that much off the root's position again.
const ROOT_OFFSET_META := &"rx_board_root_offset_x"

## Meta key that remembers the board offset a camera was compensated for.
const OFFSET_META := &"rx_board_offset_x"

## Meta key that remembers the position a camera was authored at, so the
## compensation can be applied again without compounding.
const AUTHORED_POSITION_META := &"rx_board_camera_authored_position"

## Meta key that remembers the offset a camera was authored at, so the
## compensation can compose with it and the portrait restore can give it
## back.
const AUTHORED_OFFSET_META := &"rx_board_camera_authored_offset"


## True when the window is wider than it is high.  A square window counts as
## portrait, so the board is never applied to it.
static func is_landscape(window_size: Vector2) -> bool:
	return window_size.x > window_size.y


## The logical width the same device has in portrait.
##
## It is derived from the window's aspect ratio, so the scale cancels and the
## number is the same in window pixels and in logical units.  A 2400x1080
## phone gets 1080, a 2560x1600 tablet gets 1500.
static func board_width_for(window_size: Vector2) -> float:
	if window_size.x <= 0.0 or window_size.y <= 0.0:
		return 0.0
	var short_side: float = minf(window_size.x, window_size.y)
	var long_side: float = maxf(window_size.x, window_size.y)
	return BOARD_HEIGHT * short_side / long_side


## The distance from the left edge of the visible rect to the left edge of
## the board.  `visible_width` is the logical viewport width, not the window
## width in pixels.
static func board_offset_x(visible_width: float, board_width: float) -> float:
	return (visible_width - board_width) * 0.5


## The width of the board in the current layout.
##
## Portrait: the board is the whole visible rect, so the layout is exactly
## what it is today.  Landscape: the board keeps the portrait proportions of
## the same device.
static func board_width_for_layout(window_size: Vector2, visible_width: float) -> float:
	if not is_landscape(window_size):
		return visible_width
	return board_width_for(window_size)


## The offset of the board in the current layout.  Zero in portrait, centred
## in landscape.
static func board_offset_for_layout(window_size: Vector2, visible_width: float) -> float:
	if not is_landscape(window_size):
		return 0.0
	return board_offset_x(visible_width, board_width_for(window_size))


## Forces a control to become the board.
##
## The anchors are pinned to the top left and the offsets carry the size, so
## the control's own rect is the board.  The scene root is never reparented:
## `SceneTree::change_scene_to_node()` removes the current scene from the
## tree root, so a wrapper node would break every change_scene_to_file().
static func apply_to_scene_root(root: Control, board_width: float, board_height: float) -> void:
	if root == null:
		return
	root.anchor_left = 0.0
	root.anchor_top = 0.0
	root.anchor_right = 0.0
	root.anchor_bottom = 0.0
	root.offset_left = 0.0
	root.offset_top = 0.0
	root.offset_right = board_width
	root.offset_bottom = board_height


## Remembers the rect a root was authored with.
##
## The capture happens once, before the board overwrites the rect for the
## first time.  A later call keeps the first capture, otherwise the forced
## board rect would be remembered as the authored one and the portrait layout
## could never come back.
##
## The size is not stored: it follows from the anchors, the offsets and the
## parent, and it is worked out again when the root is restored.  Storing it
## would also be wrong, because a root that is captured on its very first
## frame may not have its size resolved yet.
static func capture_root_rect(root: Control) -> void:
	if root == null:
		return
	if root.has_meta(ROOT_RECT_META):
		return
	root.set_meta(ROOT_RECT_META, {
		"anchors": Vector4(root.anchor_left, root.anchor_top, root.anchor_right, root.anchor_bottom),
		"offsets": Vector4(root.offset_left, root.offset_top, root.offset_right, root.offset_bottom),
	})


## Forces a control to become the board and remembers what it was.
##
## The write is absolute: the anchors are pinned to the top left, the offsets
## carry the board size and the root is put at `offset_x`, so calling it
## again after a resize or a scene change lands on the same rect instead of
## moving the board further to the right.
static func apply_board_to_root(root: Control, board_width: float, board_height: float, offset_x: float) -> void:
	if root == null:
		return
	capture_root_rect(root)
	apply_to_scene_root(root, board_width, board_height)
	root.position.x = offset_x
	root.set_meta(ROOT_OFFSET_META, offset_x)


## Puts a root back the way it was authored.
##
## A root that the board never touched is left alone, so a portrait run
## without a landscape run in front of it changes nothing at all.
##
## The two kinds of root need different treatment:
##
## - A root whose width follows the parent (the full-rect scene roots) owns
##   its position through the scene's AnimationPlayer, so only the board's
##   share of the position is taken off and the slide value the animation
##   reached is kept.  Its size follows the parent again.
## - A root with a fixed width (the SilentWolf scenes) derives its position
##   from its offsets, so the authored offsets come back exactly.
static func restore_root_rect(root: Control) -> void:
	if root == null:
		return
	if not root.has_meta(ROOT_RECT_META):
		return
	var captured: Dictionary = root.get_meta(ROOT_RECT_META)
	var anchors: Vector4 = captured["anchors"]
	var offsets: Vector4 = captured["offsets"]
	var applied_offset: float = root.get_meta(ROOT_OFFSET_META, 0.0)
	var parent_size: Vector2 = root.get_parent_area_size()

	var span_x: float = anchors.z - anchors.x
	var span_y: float = anchors.w - anchors.y

	var offset_left: float = offsets.x
	var offset_right: float = offsets.z
	if span_x > 0.0:
		# The position belongs to the animation: only the board's share of it
		# is taken off, the slide value stays.
		var slide_x: float = root.position.x - applied_offset
		offset_left = slide_x - anchors.x * parent_size.x
		offset_right = offset_left + (offsets.z - offsets.x)

	var offset_top: float = offsets.y
	var offset_bottom: float = offsets.w
	if span_y > 0.0:
		# The board never moves the root up or down, so the current height is
		# the slide value and the shape of the authored rect is kept.
		var slide_y: float = root.position.y
		offset_top = slide_y - anchors.y * parent_size.y
		offset_bottom = offset_top + (offsets.w - offsets.y)

	root.anchor_left = anchors.x
	root.anchor_top = anchors.y
	root.anchor_right = anchors.z
	root.anchor_bottom = anchors.w
	root.offset_left = offset_left
	root.offset_top = offset_top
	root.offset_right = offset_right
	root.offset_bottom = offset_bottom

	# The root is back in its authored shape, so the capture is spent: a
	# second restore changes nothing, and the next landscape run captures the
	# portrait rect again.
	root.remove_meta(ROOT_RECT_META)
	root.remove_meta(ROOT_OFFSET_META)


## The camera offset that keeps the board's left edge in place at a given
## zoom.
##
## A Camera2D with anchor_mode = FIXED_TOP_LEFT cancels every ancestor
## offset, because its canvas transform is
## translate(-camera.global_position) * 1/zoom.  In Godot 4.7 that transform
## is screen = (content - camera_global_position - offset) * zoom, so the
## offset enters before the zoom is applied and holding the board's left edge
## at offset_x needs offset = offset_x * (1 - 1/zoom).
##
## This form is measured, not derived: offset_x * (1 - zoom) puts the edge at
## 3594 logical units at zoom 1.3 instead of 2126.5.
static func camera_offset_x(offset_x: float, zoom_x: float) -> float:
	if zoom_x == 0.0:
		return 0.0
	return offset_x * (1.0 - 1.0 / zoom_x)


## Compensates a camera for the board offset.
##
## The camera's authored position and offset are remembered on the first call,
## so the compensation can be applied again after a rotation without
## compounding.  The compensation is **composed** with the authored offset
## instead of replacing it, so an authored offset (notably offset.y) survives
## the landscape board.  reset_smoothing() snaps the camera, otherwise it
## would glide sideways for about a second after every rotation.
static func apply_camera(camera: Camera2D, offset_x: float) -> void:
	if camera == null:
		return
	var authored_position: Vector2 = camera.get_meta(AUTHORED_POSITION_META, camera.position)
	var authored_offset: Vector2 = camera.get_meta(AUTHORED_OFFSET_META, camera.offset)
	camera.set_meta(AUTHORED_POSITION_META, authored_position)
	camera.set_meta(AUTHORED_OFFSET_META, authored_offset)
	camera.set_meta(OFFSET_META, offset_x)
	camera.position = authored_position - Vector2(offset_x, 0.0)
	camera.offset = authored_offset + Vector2(camera_offset_x(offset_x, camera.zoom.x), 0.0)
	camera.reset_smoothing()


## Refreshes the camera offset after the zoom changed.  The board's left
## edge stays put while the content grows to the right and down.
##
## A camera that was never compensated is left alone: writing its offset
## would force a value the scene never asked for.
static func update_camera_offset(camera: Camera2D) -> void:
	if camera == null:
		return
	if not camera.has_meta(AUTHORED_OFFSET_META):
		return
	var offset_x: float = camera.get_meta(OFFSET_META, 0.0)
	var authored_offset: Vector2 = camera.get_meta(AUTHORED_OFFSET_META)
	camera.offset = authored_offset + Vector2(camera_offset_x(offset_x, camera.zoom.x), 0.0)


## Puts a camera back the way it was authored.
##
## The compensation is only for the landscape board: in portrait the camera
## must sit where the scene put it, with the offset it was authored with.
##
## A camera that was never compensated is left alone.  The capture is spent
## by the restore, so a repeated restore changes nothing and the next
## landscape compensation captures the authored state again.
static func restore_camera(camera: Camera2D) -> void:
	if camera == null:
		return
	if not camera.has_meta(AUTHORED_POSITION_META):
		return
	var authored_position: Vector2 = camera.get_meta(AUTHORED_POSITION_META)
	var authored_offset: Vector2 = camera.get_meta(AUTHORED_OFFSET_META, Vector2.ZERO)
	camera.position = authored_position
	camera.offset = authored_offset
	camera.remove_meta(AUTHORED_POSITION_META)
	camera.remove_meta(AUTHORED_OFFSET_META)
	camera.set_meta(OFFSET_META, 0.0)
	camera.reset_smoothing()
