extends SceneTree

const Support := preload("res://tests/test_support.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# The autoload is read as an untyped variable: a statically typed Node
	# would make the private method a compile error.
	var global = get_root().get_node_or_null("ScriptGlobal")
	_t.check(global != null, "the ScriptGlobal autoload exists")

	# The policy is EXPAND in both orientations: in landscape the viewport has
	# to cover the whole window, otherwise the background cannot fill it.
	get_root().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	global._apply_content_scale_policy()
	_t.check(get_root().content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND, "the content scale is expanded in landscape")

	# The orientation lock is gone.
	_t.check_equal(float(ProjectSettings.get_setting("display/window/handheld/orientation")), 6.0, "the app may rotate")
	_t.report(self)
