extends Node
## One app-wide banner ad.
##
## The banner belongs to this autoload, not to a case scene.  The plugin's
## Java side creates a native Android view and places it in the activity at
## the requested AdPosition, so the banner is not a Godot control and the
## game board does not affect it.
##
## The AdView is a RefCounted that the plugin keeps alive through its signal
## connections, so it must not be freed while the banner is on screen.  This
## autoload holds the reference for the whole session; the case scenes only
## show and hide it.
##
## The script has no class_name on purpose: a script whose class_name equals
## its autoload name is a parse error ("Class 'X' hides an autoload
## singleton").

## The banner unit id of the Android app.
##
## Production unit id.  Your Samsung Galaxy A15 4G is registered as a test
## device in your AdMob console, so test ads will be served instead of live
## ads during development.  Do not change this unless you need test ads on
## an unregistered device.
const ANDROID_UNIT_ID := "ca-app-pub-3213953831362227/4065942055"

## The banner unit id of the iOS build.  It is Google's public test id.
const IOS_UNIT_ID := "ca-app-pub-3940256099942544/2934735716"

var _ad_view : AdView = null
var _ad_view_size : AdSize = null
var _initialized := false
var _requested := false


func _ready() -> void:
	# The SDK is initialised here and nowhere else: the banner is only
	# requested after the completion callback, so the request can no longer
	# race the initialisation.
	var listener := OnInitializationCompleteListener.new()
	listener.on_initialization_complete = _on_initialization_complete
	MobileAds.initialize(listener)
	get_window().size_changed.connect(_on_window_size_changed)


## Shows the banner.
##
## The view is created as soon as the SDK is ready.  Calling this again while
## the banner is already there only shows it.
func show_banner() -> void:
	_requested = true
	if _ad_view != null:
		_ad_view.show()
		return
	if _initialized:
		_ensure_banner()


## Hides the banner.
##
## The view is not destroyed: it is owned by this autoload and it survives
## every scene change, so returning to a case does not pay for a new native
## view.
func hide_banner() -> void:
	_requested = false
	if _ad_view != null:
		_ad_view.hide()


## The SDK finished initialising.  The banner is created now, if it was
## asked for.
func _on_initialization_complete(_status : InitializationStatus) -> void:
	_initialized = true
	if _requested:
		_ensure_banner()


## The anchored adaptive banner size is per-orientation, so a rotation
## leaves the view with the wrong height.  The view is destroyed and
## recreated with the new size.
func _on_window_size_changed() -> void:
	if _ad_view == null:
		return
	var size := _current_ad_size()
	if size == null or _ad_view_size == null:
		return
	if size.width == _ad_view_size.width and size.height == _ad_view_size.height:
		# The size did not change, the banner that is on screen is still
		# the right one.
		return
	_destroy_ad_view()
	if _requested:
		_ensure_banner()


## Creates the banner if it does not exist yet.
func _ensure_banner() -> void:
	if _ad_view == null:
		_create_ad_view()


## The banner unit id of the current platform.  Empty when the platform has
## no banner unit, so that no ad is requested at all.
func _banner_unit_id() -> String:
	if OS.get_name() == "Android":
		return ANDROID_UNIT_ID
	if OS.get_name() == "iOS":
		return IOS_UNIT_ID
	return ""


## The size the banner is created with.
##
## The anchored adaptive banner size is the widest banner the device can
## actually fill in the current orientation.  The old fixed size,
## AdSize.LEADERBOARD (728x90 dp), is wider than most phones and is the
## reason the banner never arrived.
##
## It is a function so that a test can replace it: the AdMob plugin only
## exists on a device.
func _current_ad_size() -> AdSize:
	return AdSize.get_current_orientation_anchored_adaptive_banner_ad_size(AdSize.FULL_WIDTH)


## Creates the native banner view and loads an ad into it.
func _create_ad_view() -> void:
	var unit_id := _banner_unit_id()
	if unit_id.is_empty():
		push_warning("banner: no unit id for this platform, banner disabled")
		return
	var size := _current_ad_size()
	if size == null or size.width <= 0 or size.height <= 0:
		# The AdMob plugin is not there, so there is no banner to create.
		push_warning("banner: no valid ad size (AdMob plugin not available?), banner disabled")
		return
	print("banner: AdMob plugin version ", MobileAds.get_version())
	print("banner: requesting unit %s at %dx%d" % [unit_id, size.width, size.height])
	_ad_view = AdView.new(unit_id, size, AdPosition.BOTTOM)
	_ad_view_size = size
	_ad_view.ad_listener.on_ad_loaded = _on_ad_loaded
	_ad_view.ad_listener.on_ad_failed_to_load = _on_ad_failed_to_load
	_ad_view.ad_listener.on_ad_impression = _on_ad_impression
	# Load the ad before showing the view. The plugin sample does the same:
	# show() before load_ad() leaves the native view in a state where the
	# callback may never arrive.
	_ad_view.load_ad(AdRequest.new())
	_ad_view.show()
	print("banner: load_ad called for %s" % unit_id)


## Destroys the native banner view.
func _destroy_ad_view() -> void:
	if _ad_view == null:
		return
	_ad_view.destroy()
	_ad_view = null
	_ad_view_size = null


func _on_ad_loaded() -> void:
	print("banner: the ad loaded")


func _on_ad_impression() -> void:
	print("banner: the ad was shown")


func _on_ad_failed_to_load(load_ad_error : LoadAdError) -> void:
	# The v5.1.0 plugin builds the error object from the native payload and
	# hands us null when that payload is empty.
	if load_ad_error == null:
		push_warning("banner: the ad failed to load (no error detail)")
		return
	push_warning("banner: the ad failed to load, code %d, %s" % [load_ad_error.code, load_ad_error.message])
