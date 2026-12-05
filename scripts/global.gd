extends Control

## The app is designed as a portrait 1080x2400 board.
const DESIGN_SIZE :Vector2i = Vector2i(1080, 2400)

## Clear colour used for the letterbox margins that appear on landscape
## windows. It matches the average edge tone of parallax/bg.jpg so the frame
## blends with the artwork instead of flashing pure white.
const LETTERBOX_COLOR :Color = Color(0.934, 0.9375, 0.9125, 1.0)

var previous_scene : String
var current_scene :Node

const SAVE_FILE :String = "user://save_file.save"
var total_cases :int = 160
var unlocked_cases :int
var current_case :int
var player_data : Dictionary
var score :int
var master_bus = AudioServer.get_bus_index("Master")
var bus_mute_state : bool

@warning_ignore("unused_signal")
signal answer_signal
@warning_ignore("unused_signal")
signal current_text

var ByteBrew

## Chooses how the 1080x2400 design board is mapped onto the live window.
##
## Portrait window: EXPAND. The logical height stays at the design 2400 and
## the width grows with the device aspect (1080 on 20:9, 1350 on 16:9, 1500 on
## 4:3). The content column is anchored proportionally, so every element keeps
## the share of the screen the design gave it.
##
## Landscape window (desktop, or a platform that ignores the portrait lock):
## KEEP. Expanding here would squeeze the whole portrait UI into a thin
## strip in the middle of a wide screen, so the design board is kept at full
## scale and letterboxed instead.
##
## The decision is driven purely by the live window aspect, never by a device
## list, so it also reacts to a resized desktop window.
func _apply_content_scale_policy() -> void:
	var window := get_window()
	if window == null:
		return
	var window_size := window.size
	if window_size.x <= 0 or window_size.y <= 0:
		return
	var portrait := window_size.y >= window_size.x
	var aspect := Window.CONTENT_SCALE_ASPECT_EXPAND if portrait else Window.CONTENT_SCALE_ASPECT_KEEP
	if window.content_scale_aspect != aspect:
		window.content_scale_aspect = aspect

## Reacts to a window resize: the content scale policy depends on the live
## window aspect, and the slide animations are authored against the design
## width, so they have to follow the new viewport width.
func _on_window_size_changed() -> void:
	_apply_content_scale_policy()
	ResponsiveSlide.update_all.call_deferred()


func save_data() -> void:
	var file :FileAccess = FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	file.store_var(total_cases)
	file.store_var(unlocked_cases)
	file.store_var(current_case)
	file.store_var(score)
	file.store_var(bus_mute_state)
	file.close()

func load_data() -> void:

	if not FileAccess.file_exists(SAVE_FILE):

		initialize_data()

		return


	var file := FileAccess.open(
		SAVE_FILE,
		FileAccess.READ
	)

	total_cases = file.get_var()

	unlocked_cases = file.get_var()

	current_case = file.get_var()

	score = file.get_var()

	bus_mute_state = file.get_var()

	file.close()


	AudioServer.set_bus_mute(
		master_bus,
		bus_mute_state
	)
func cloud_save() -> void:
	if SilentWolf.Auth.logged_in_player:
		player_data = {
		"total_cases" = total_cases,
		"unlocked_cases" = unlocked_cases,
		"current_case" = current_case,
		"score" = score
		}
		var sw_result = await SilentWolf.Players.save_player_data(SilentWolf.Auth.logged_in_player, player_data).sw_save_player_data_complete
		print("Cloud Save success" if sw_result and sw_result.success else "Cloud Save failed")
func cloud_load() -> void:

	if not SilentWolf.Auth.logged_in_player:

		return


	var sw_result = await SilentWolf.Players.get_player_data(
		SilentWolf.Auth.logged_in_player
	).sw_get_player_data_complete


	if (
		sw_result
		and sw_result.success
		and sw_result.player_data
	):

		total_cases = sw_result.player_data.get(
			"total_cases",
			total_cases
		)

		unlocked_cases = sw_result.player_data.get(
			"unlocked_cases",
			unlocked_cases
		)

		current_case = sw_result.player_data.get(
			"current_case",
			current_case
		)

		score = sw_result.player_data.get(
			"score",
			score
		)

		save_data()

	else:

		print(
			"Cloud load unavailable"
		)
func initialize_data() -> void:
	total_cases = 160
	unlocked_cases = 1
	current_case = 1
	score = 0
	player_data = {
		"total_cases" = 160,
		"unlocked_cases" = 1,
		"current_case" = 1,
		"score" = 0
	}
	if SilentWolf.Auth.logged_in_player:
		var sw_result = await SilentWolf.Players.save_player_data(SilentWolf.Auth.logged_in_player, player_data).sw_save_player_data_complete
		print("Cloud Save success" if sw_result and sw_result.success else "Cloud Save failed")
func _ready() -> void:
	RenderingServer.set_default_clear_color(LETTERBOX_COLOR)
	load_data()
	SilentWolf.configure({
	"api_key": "kGNDcndCm8yzUmmUrSgG6wxCzhS83xi3ibIMfyw7",
	"game_id": "rxchallenger",
	"log_level": 0})
	SilentWolf.auth_config.redirect_to_scene = "res://main_menu/main_menu.tscn"
	SilentWolf.scores_config.open_scene_on_close = "res://main_menu/main_menu.tscn"
	_apply_content_scale_policy()
	var window := get_window()
	if window != null:
		window.size_changed.connect(_on_window_size_changed)
	await SilentWolf.Auth.auto_login_player()
	await cloud_load()
	MobileAds.initialize()
	if Engine.has_singleton("ByteBrew"):
		ByteBrew = Engine.get_singleton("ByteBrew")
		if OS.get_name() == "Android":
			ByteBrew.InitializeByteBrew("6KvEdEgZf", "4mVH2zNDdoWgbL+v/jmQCYbL+Jv7nQbZbW2Htmto0H1RMFfVec5VVAWgyHaTnsRX", Engine.get_version_info(), "0.0.1")
			ByteBrew.StartPushNotifications()
		elif OS.get_name() == "iOS":
			pass
