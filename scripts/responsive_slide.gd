class_name ResponsiveSlide
extends RefCounted

## Slide-in / slide-out transitions of the menus and panels.
##
## The transitions are authored against the 1080x2400 design board.  On a
## device whose aspect ratio is wider than 9:20 the logical viewport becomes
## wider as well (see scripts/global.gd), so a fixed 1080 px slide no longer
## carries a panel off the screen: the panel either starts the slide already
## visible or leaves a strip of itself behind.
##
## make_responsive() rescales the horizontal component of every `position`
## value track of an AnimationPlayer so a slide always covers the full width
## of the live viewport.  The vertical component is left untouched because the
## logical height of the board is constant.
##
## The applied factor is stored on the animation resource, which makes the
## call idempotent and lets it be repeated after a window resize.

## Width of the design board the animations were authored against.
const DESIGN_WIDTH := 1080.0

## Meta key used to remember which factor is currently baked into an
## animation resource.
const SCALE_META := &"rx_slide_scale"

## Animation players that take part in a slide.  Weak references are used so a
## closed scene does not stay alive through this registry.
static var _players: Array[WeakRef] = []


## Rescales the slide tracks of every animation of `player` to the width of
## the viewport the player currently lives in, and keeps the player registered
## so the slides can be re-scaled when the window is resized.
static func make_responsive(player: AnimationPlayer, design_width: float = DESIGN_WIDTH) -> void:
	if player == null:
		return
	_register(player)
	scale_player(player, design_width)


## Re-scales every registered animation player to the width of its viewport.
## Called when the window is resized, because the logical width of the board
## follows the aspect ratio of the window.
static func update_all() -> void:
	var alive: Array[WeakRef] = []
	for reference in _players:
		var player := reference.get_ref() as AnimationPlayer
		if player == null:
			continue
		alive.append(reference)
		scale_player(player)
	_players = alive


## Rescales the slide tracks of a single animation player.
static func scale_player(player: AnimationPlayer, design_width: float = DESIGN_WIDTH) -> void:
	var viewport: Viewport = player.get_viewport()
	if viewport == null:
		# The player is on its way into the tree and has no viewport yet, which
		# is the case when a scene registers its slides from _enter_tree().
		# The scene is going to live in the root window, so that is the size
		# the slide has to cover.
		var loop :MainLoop = Engine.get_main_loop()
		if loop is SceneTree:
			viewport = (loop as SceneTree).root
	if viewport == null:
		return
	var viewport_width: float = viewport.get_visible_rect().size.x
	if viewport_width <= 0.0:
		return
	var wanted_scale: float = viewport_width / design_width
	for animation_name in player.get_animation_list():
		var animation := player.get_animation(animation_name)
		if animation != null:
			scale_animation(animation, wanted_scale)


## Rescales the `position` value tracks of a single animation.  `wanted_scale`
## is the ratio between the live viewport width and the design width.
static func scale_animation(animation: Animation, wanted_scale: float) -> void:
	var applied_scale: float = animation.get_meta(SCALE_META, 1.0)
	if is_equal_approx(applied_scale, wanted_scale):
		return
	var factor: float = wanted_scale / applied_scale
	for track in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_VALUE:
			continue
		if animation.track_get_path(track).get_concatenated_subnames() != "position":
			continue
		for key in animation.track_get_key_count(track):
			var value: Variant = animation.track_get_key_value(track, key)
			if value is Vector2:
				animation.track_set_key_value(
					track, key, Vector2(value.x * factor, value.y)
				)
	animation.set_meta(SCALE_META, wanted_scale)


static func _register(player: AnimationPlayer) -> void:
	for reference in _players:
		if reference.get_ref() == player:
			return
	_players.append(weakref(player))
