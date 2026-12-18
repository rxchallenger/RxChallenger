extends SceneTree

const Support := preload("res://tests/test_support.gd")


const Base := preload("res://scripts/banner_manager.gd")

class FakeBannerManager extends Base:
	## A manager with a banner size and a unit id that do not need the AdMob
	## plugin.
	var fake_size : AdSize = AdSize.new(320, 50)
	var created_sizes : Array[Vector2i] = []
	var destroyed_count : int = 0

	func _current_ad_size() -> AdSize:
		return fake_size

	func _banner_unit_id() -> String:
		return "ca-app-pub-test/1"

	func _create_ad_view() -> void:
		created_sizes.append(Vector2i(fake_size.width, fake_size.height))
		super._create_ad_view()

	func _destroy_ad_view() -> void:
		destroyed_count += 1
		super._destroy_ad_view()


var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var manager := FakeBannerManager.new()
	get_root().add_child(manager)
	await process_frame

	# The request must not race the SDK initialisation.
	manager.show_banner()
	_t.check(manager.created_sizes.is_empty(), "no banner is created before the SDK is ready")

	# The completion callback creates it.
	manager._on_initialization_complete(null)
	_t.check_equal(manager.created_sizes.size(), 1, "the banner is created when the SDK reports completion")
	_t.check_equal(float(manager.created_sizes[0].x), 320.0, "the banner uses the adaptive width")
	_t.check_equal(float(manager.created_sizes[0].y), 50.0, "the banner uses the adaptive height")

	# Hiding keeps the view alive: the manager owns it across scene changes.
	manager.hide_banner()
	manager.show_banner()
	_t.check_equal(manager.created_sizes.size(), 1, "showing the banner again reuses the view")

	# A rotation changes the anchored adaptive size: the view is recreated.
	manager.fake_size = AdSize.new(468, 60)
	manager._on_window_size_changed()
	_t.check_equal(manager.destroyed_count, 1, "the old view is destroyed on a size change")
	_t.check_equal(manager.created_sizes.size(), 2, "a new view is created with the new size")
	_t.check_equal(float(manager.created_sizes[1].x), 468.0, "the new view has the new width")
	_t.check_equal(float(manager.created_sizes[1].y), 60.0, "the new view has the new height")

	# A size change that does not change the size keeps the view.
	manager._on_window_size_changed()
	_t.check_equal(manager.destroyed_count, 1, "an unchanged size keeps the view")

	# The unit id is resolved per platform, and there is none where the
	# platform has no banner unit.
	var plain := preload("res://scripts/banner_manager.gd").new()
	if OS.get_name() == "Android":
		_t.check(plain._banner_unit_id() == "ca-app-pub-3213953831362227/4065942055", "the Android banner unit id")
	elif OS.get_name() == "iOS":
		_t.check(plain._banner_unit_id() == "ca-app-pub-3940256099942544/2934735716", "the iOS banner unit id")
	else:
		_t.check(plain._banner_unit_id() == "", "there is no banner unit id on this platform")
	plain.free()

	manager.queue_free()
	await process_frame
	_t.report(self)
