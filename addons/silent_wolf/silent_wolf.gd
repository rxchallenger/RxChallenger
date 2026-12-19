@tool
extends EditorPlugin

var _added_autoload := false

func _enter_tree():
	# project.godot already defines the SilentWolf autoload. Registering a
	# second one here duplicates/overrides it in the editor; skip the
	# duplicate and let the project autoload be the one the editor sees.
	# (The @tool Leaderboard script also guards against an autoload missing
	# its Scores child; see Leaderboard.gd.)
	if not ProjectSettings.has_setting("autoload/SilentWolf"):
		add_autoload_singleton("SilentWolf", "res://addons/silent_wolf/SilentWolf.gd")
		_added_autoload = true

func _exit_tree():
	if _added_autoload:
		remove_autoload_singleton("SilentWolf")
