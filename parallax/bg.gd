extends ParallaxBackground
## The parallax background.
##
## BgGlobal is a ParallaxBackground, so it is a CanvasLayer outside the
## board: it covers the whole window in every orientation.
##
## In portrait the photo is stretched over the top two thirds of the screen,
## exactly as it is today.  In landscape the window is 4.9 times wider than
## the board, and stretching the photo across it would smear it sideways.
## Instead the photo is scaled to the logical height (2400, so 1350 wide)
## and mirrored across the window with a tiled texture.

## The size of parallax/bg.jpg.
const TEXTURE_SIZE := Vector2(1080, 1920)

## The scale of the Bg CanvasLayer, set in parallax/bg.tscn.
const LAYER_SCALE := 1.5

## The scale of the photo on screen in landscape: the logical height of the
## board divided by the height of the photo.
const TILE_SCALE := 1.25

## The scale of the texture rect itself, so that the tile ends up at
## TILE_SCALE on screen once the layer scale is applied as well.
const NODE_SCALE := TILE_SCALE / LAYER_SCALE


func _ready() -> void:
	get_window().size_changed.connect(_on_window_size_changed)
	apply_current_layout.call_deferred()


func _on_window_size_changed() -> void:
	apply_current_layout.call_deferred()


## Reads the window and applies the layout for the current orientation.
func apply_current_layout() -> void:
	var window := get_window()
	if window == null:
		return
	var window_size := window.size
	if window_size.x <= 0 or window_size.y <= 0:
		return
	var visible_width: float = get_viewport().get_visible_rect().size.x
	if visible_width <= 0.0:
		return
	apply_layout(window_size.x > window_size.y, visible_width)


## Lays the photo out for the current orientation.
##
## `visible_width` is the logical width of the viewport.
func apply_layout(landscape: bool, visible_width: float) -> void:
	var rect := $BgTextureRect
	if landscape:
		# One tile of the photo, scaled to the logical height, repeated and
		# mirrored across the window.
		rect.anchor_right = 0.0
		rect.anchor_bottom = 0.0
		rect.offset_left = 0.0
		rect.offset_top = 0.0
		rect.offset_right = visible_width / TILE_SCALE
		rect.offset_bottom = TEXTURE_SIZE.y
		rect.scale = Vector2(NODE_SCALE, NODE_SCALE)
		rect.stretch_mode = TextureRect.STRETCH_TILE
		rect.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR
	else:
		# The portrait layout of parallax/bg.tscn, unchanged.
		rect.anchor_right = 1.0
		rect.anchor_bottom = 0.667
		rect.offset_left = 0.0
		rect.offset_top = 0.0
		rect.offset_right = -360.0
		rect.offset_bottom = -0.640015
		rect.scale = Vector2.ONE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
