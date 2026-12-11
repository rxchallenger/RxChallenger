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
