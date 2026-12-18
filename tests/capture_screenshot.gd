extends SceneTree
## Captures a screenshot of the running game at a given window size.
##
## Run it windowed, not --headless, a headless run has no framebuffer:
##   Godot_v4.7-rc2_win64_console.exe --path . --script res://tests/capture_screenshot.gd -- <width> <height> <png>
##
## The user arguments after "--" are read with OS.get_cmdline_user_args().

const BOARD_HEIGHT := 2400.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: capture_screenshot.gd -- <width> <height> <png>")
		quit(1)
		return
	var width := int(args[0])
	var height := int(args[1])
	var target := args[2]

	DisplayServer.window_set_mode(0)  # windowed: the console starts maximized, where window_set_size is ignored
	DisplayServer.window_set_size(Vector2i(width, height))
	# The logical board height is fixed, so the stretch scale follows from the
	# window height.
	get_root().content_scale_size = Vector2i(1080, BOARD_HEIGHT)
	await process_frame
	await process_frame
	await process_frame
	await process_frame

	var image := get_root().get_texture().get_image()
	var error := image.save_png(target)
	if error != OK:
		push_error("could not save " + target)
		quit(1)
		return
	print("saved ", target, " ", image.get_size())
	quit(0)
