extends SceneTree

const Support := preload("res://tests/test_support.gd")
const BgScene := preload("res://parallax/bg.tscn")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bg := BgScene.instantiate()
	get_root().add_child(bg)
	await process_frame
	var rect: TextureRect = bg.get_node("BgTextureRect")

	bg.apply_layout(true, 5333.0)
	_t.check_equal(rect.offset_right, 0.0, "the landscape photo spans the window")
	_t.check_equal(rect.offset_bottom, 0.0, "the landscape photo fills the viewport")
	_t.check_equal(rect.scale.x, 1.0, "the landscape photo is not scaled")
	_t.check_equal(rect.scale.y, 1.0, "the landscape photo is not scaled")
	_t.check(rect.stretch_mode == TextureRect.STRETCH_SCALE, "the landscape photo stretches")
	_t.check(rect.texture_repeat == CanvasItem.TEXTURE_REPEAT_DISABLED, "the landscape photo does not repeat")

	bg.apply_layout(false, 1080.0)
	_t.check_equal(rect.anchor_right, 1.0, "portrait restores the anchored rect")
	_t.check_equal(rect.anchor_bottom, 0.667, "portrait restores the anchored rect")
	_t.check_equal(rect.offset_right, 0.0, "portrait restores the offsets")
	_t.check_equal(rect.offset_bottom, -0.640015, "portrait restores the offsets")
	_t.check_equal(rect.scale.x, 1.0, "portrait restores the scale")
	_t.check(rect.stretch_mode == TextureRect.STRETCH_SCALE, "portrait restores the stretch mode")
	_t.check(rect.texture_repeat == CanvasItem.TEXTURE_REPEAT_DISABLED, "portrait restores the texture repeat")
	_t.report(self)
