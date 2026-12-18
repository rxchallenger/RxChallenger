extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Slide := preload("res://scripts/responsive_slide.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var animation := Animation.new()
	var root_track := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(root_track, NodePath(".:position"))
	animation.track_insert_key(root_track, 0.0, Vector2(1080, 0))
	animation.track_insert_key(root_track, 0.5, Vector2(0, 0))
	var child_track := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(child_track, NodePath("Child:position"))
	animation.track_insert_key(child_track, 0.0, Vector2(1080, 0))
	animation.track_insert_key(child_track, 0.5, Vector2(0, 0))

	# Landscape: the board offset is added to the root track only.
	Slide.scale_animation(animation, 1.0, 2126.5)
	_t.check_equal(animation.track_get_key_value(root_track, 0).x, 3206.5, "root track start carries the board offset")
	_t.check_equal(animation.track_get_key_value(root_track, 1).x, 2126.5, "root track end carries the board offset")
	_t.check_equal(animation.track_get_key_value(child_track, 0).x, 1080.0, "child track is not offset")
	_t.check_equal(animation.track_get_key_value(child_track, 1).x, 0.0, "child track is not offset")

	# Back to portrait: the offset is taken off again.
	Slide.scale_animation(animation, 1.0, 0.0)
	_t.check_equal(animation.track_get_key_value(root_track, 0).x, 1080.0, "root track start returns to the design value")
	_t.check_equal(animation.track_get_key_value(root_track, 1).x, 0.0, "root track end returns to the design value")
	_t.check_equal(animation.track_get_key_value(child_track, 0).x, 1080.0, "child track is unchanged in portrait")

	# A wider board scales the slide.
	Slide.scale_animation(animation, 1.5, 0.0)
	_t.check_equal(animation.track_get_key_value(root_track, 0).x, 1620.0, "root track start scales with the board")
	_t.check_equal(animation.track_get_key_value(child_track, 0).x, 1620.0, "child track start scales with the board")
	_t.report(self)
