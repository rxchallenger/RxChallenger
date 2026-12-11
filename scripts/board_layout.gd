extends Node
## Applies the portrait board to the live scene.
##
## The board is the scene root's own rect, forced to the portrait width of
## the device and centred in the visible rect.  Nothing is reparented, so
## every node path, every AnimationPlayer, every $Camera2D and every
## change_scene_to_file() call keeps working.
##
## In portrait the board is the visible rect, so the roots are put back the
## way they were authored instead of staying on the forced landscape rect.
##
## The script has no class_name on purpose: a script whose class_name equals
## its autoload name is a parse error ("Class 'X' hides an autoload
## singleton"), and the script is reached with preload() everywhere else.

const Geometry := preload("res://scripts/board_geometry.gd")


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	apply_now.call_deferred()


## A new scene root was added to the tree.  It has to be laid out on its
## first frame, even if the window has not changed size since.
func _on_node_added(node: Node) -> void:
	if node is not Control:
		return
	if node.get_parent() != get_tree().root:
		return
	apply_now.call_deferred()


## Re-reads the window and re-applies the board to the live scene.
##
## Landscape: the scene root becomes the board and is centred in the visible
## rect.  Portrait: the board is the visible rect, so the roots are put back
## the way they were authored.
func apply_now() -> void:
	var window := get_window()
	if window == null:
		return
	var window_size := window.size
	if window_size.x <= 0 or window_size.y <= 0:
		return
	if not Geometry.is_landscape(window_size):
		_restore_portrait()
		return
	var visible_width: float = get_viewport().get_visible_rect().size.x
	if visible_width <= 0.0:
		return
	var board_width: float = Geometry.board_width_for(window_size)
	var offset_x: float = Geometry.board_offset_x(visible_width, board_width)

	var scene := get_tree().current_scene
	if scene is Control:
		_apply_to(scene as Control, board_width, offset_x)

	# The database is an autoload rather than a scene root, but it is a
	# full-screen panel with the same proportional layout.
	var database := get_tree().root.get_node_or_null("DatabaseGlobal")
	if database is Control:
		_apply_to(database as Control, board_width, offset_x)


## Puts the live scene back the way it was authored.
##
## A root that the board never touched is left alone, so a run that never
## went to landscape changes nothing.
func _restore_portrait() -> void:
	var scene := get_tree().current_scene
	if scene is Control:
		_restore(scene as Control)

	# The database is an autoload rather than a scene root, but it is a
	# full-screen panel with the same proportional layout.
	var database := get_tree().root.get_node_or_null("DatabaseGlobal")
	if database is Control:
		_restore(database as Control)


func _apply_to(root: Control, board_width: float, offset_x: float) -> void:
	Geometry.apply_board_to_root(root, board_width, Geometry.BOARD_HEIGHT, offset_x)


func _restore(root: Control) -> void:
	Geometry.restore_root_rect(root)
