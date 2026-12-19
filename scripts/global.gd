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

## Number of seconds a backend call is allowed to take before the app gives
## up on it.  The SilentWolf plugin does not emit its completion signals when
## a request fails, so every wait on them needs a deadline.
const BACKEND_TIMEOUT :float = 10.0

var total_cases :int = 160
var unlocked_cases :int
var current_case :int
var player_data : Dictionary
var score :int
var master_bus = AudioServer.get_bus_index("Master")
var bus_mute_state : bool

## Timestamp (Unix seconds) of the last local progress change.  Used to
## decide whether the local save or the cloud copy is newer when syncing.
## 0 means unknown (for example a save written before timestamps existed).
var local_updated_at :int = 0

@warning_ignore("unused_signal")
signal answer_signal
@warning_ignore("unused_signal")
signal current_text

var ByteBrew

## Chooses how the 1080x2400 design board is mapped onto the live window.
##
## The board is always expanded.  In portrait the logical viewport is the
## design board plus whatever the device aspect adds, and in landscape the
## viewport covers the whole window with a uniform scale, so nothing is
## distorted.  The portrait layout itself is kept in a centred board
## (scripts/board_layout.gd), so the game UI keeps its proportions and only
## the background fills the window.
func _apply_content_scale_policy() -> void:
	var window := get_window()
	if window == null:
		return
	if window.content_scale_aspect != Window.CONTENT_SCALE_ASPECT_EXPAND:
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

## Reacts to a window resize: the content scale policy runs first, then the
## board is re-applied to the scene, then the slide animations follow the new
## board width.  Both calls are deferred so they run after the viewport has
## been resized.
func _on_window_size_changed() -> void:
	_apply_content_scale_policy()
	var board := get_node_or_null("/root/BoardLayout")
	if board != null:
		board.apply_now.call_deferred()
	ResponsiveSlide.update_all.call_deferred()


## Writes the local progress.  The timestamp records when the progress was
## last changed; it is what the cloud sync compares against.  Passing the
## current local_updated_at (or 0 to keep it unknown) for a non-progress
## change such as the mute state prevents that change from making the local
## progress look newer than it is.
func save_data(updated_at :int = -1) -> void:
	var file :FileAccess = FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write the save file: " + error_string(FileAccess.get_open_error()))
		return
	if updated_at < 0:
		updated_at = int(Time.get_unix_time_from_system())
	local_updated_at = updated_at
	file.store_var(total_cases)
	file.store_var(unlocked_cases)
	file.store_var(current_case)
	file.store_var(score)
	file.store_var(bus_mute_state)
	file.store_var(updated_at)
	file.close()

func load_data() -> void:

	if not FileAccess.file_exists(SAVE_FILE):

		initialize_data()

		return


	var file := FileAccess.open(
		SAVE_FILE,
		FileAccess.READ
	)

	if file == null:
		push_warning("Could not read the save file: " + error_string(FileAccess.get_open_error()))
		initialize_data()
		return

	var saved_total_cases = file.get_var()

	var saved_unlocked_cases = file.get_var()

	var saved_current_case = file.get_var()

	var saved_score = file.get_var()

	var saved_mute_state = file.get_var()

	# The sixth value (the progress timestamp) only exists in saves written
	# by the newer version.  Reading it unconditionally would print a decode
	# error on the older five-value saves, so check for trailing data first.
	var saved_updated_at :Variant = null
	if file.get_position() < file.get_length():
		saved_updated_at = file.get_var()

	file.close()

	# A truncated or damaged file used to feed nulls straight into the
	# progress values, which broke the case selection with type errors.
	if typeof(saved_total_cases) != TYPE_INT \
	or typeof(saved_unlocked_cases) != TYPE_INT \
	or typeof(saved_current_case) != TYPE_INT \
	or typeof(saved_score) != TYPE_INT \
	or typeof(saved_mute_state) != TYPE_BOOL:
		push_warning("The save file is damaged, starting from a fresh progress.")
		initialize_data()
		return

	total_cases = maxi(saved_total_cases, 1)

	unlocked_cases = clampi(saved_unlocked_cases, 1, total_cases)

	current_case = clampi(saved_current_case, 1, total_cases)

	score = saved_score

	bus_mute_state = saved_mute_state

	if typeof(saved_updated_at) == TYPE_INT:
		local_updated_at = saved_updated_at
	else:
		# Saves written before timestamps existed have no sixth value:
		# treat the progress timestamp as unknown so a newer cloud copy
		# can still win.
		local_updated_at = 0


	AudioServer.set_bus_mute(
		master_bus,
		bus_mute_state
	)
func cloud_save() -> void:
	if not SilentWolf.Auth.logged_in_player:
		return
	player_data = {
		"total_cases" = total_cases,
		"unlocked_cases" = unlocked_cases,
		"current_case" = current_case,
		"score" = score,
		"updated_at" = _progress_timestamp()
	}
	var sw_result = await SignalTimeout.wait(
		SilentWolf.Players.sw_save_player_data_complete,
		BACKEND_TIMEOUT,
		func(): SilentWolf.Players.save_player_data(SilentWolf.Auth.logged_in_player, player_data)
	)
	if sw_result == null:
		push_warning("The cloud save did not answer in time.")

## Returns the progress timestamp to store in the cloud: the local timestamp
## when known, otherwise the current time (a local save without a timestamp
## is uploaded as if it were just written).
func _progress_timestamp() -> int:
	if local_updated_at > 0:
		return local_updated_at
	return int(Time.get_unix_time_from_system())

## Makes the local save and the cloud copy agree.  The newer side wins: the
## local is uploaded when it is newer (or timestamps are tied), so progress
## made offline is saved to the cloud when the user logs in; the cloud values
## are applied and written back to the local save with the cloud timestamp
## when the cloud is newer, so the local mirrors the cloud and the next sync
## cannot loop or roll the local back to an older value.  A cloud that cannot
## be reached leaves the local progress untouched.
func sync_progress() -> void:
	if not SilentWolf.Auth.logged_in_player:
		return

	var sw_result = await SignalTimeout.wait(
		SilentWolf.Players.sw_get_player_data_complete,
		BACKEND_TIMEOUT,
		func(): SilentWolf.Players.get_player_data(SilentWolf.Auth.logged_in_player)
	)

	if sw_result == null or not sw_result.get("success", false):
		push_warning("Cloud sync unavailable; keeping local progress.")
		return

	var cloud_data = sw_result.get("player_data", null)
	if not cloud_data is Dictionary:
		# Nothing usable for this player: the local progress is the only copy.
		await cloud_save()
		return

	var cloud_updated_at := _read_progress_value(cloud_data, "updated_at", 0)
	var action := _resolve_sync_action(local_updated_at, cloud_updated_at, _cloud_has_progress(cloud_data))

	if action == "upload":
		await cloud_save()
	else:
		_apply_cloud_progress(cloud_data, cloud_updated_at)

## Pure merge decision: "upload" when the local should be sent to the cloud,
## "apply" when the cloud should replace the local progress.  The newer side
## wins; ties and unknown timestamps favor the local, so progress made
## offline is not discarded.  A timestamped cloud still beats a legacy local
## without a timestamp, because 0 is the oldest possible value.  When the
## cloud has no usable progress the local is uploaded (it is the only copy).
func _resolve_sync_action(local_updated_at :int, cloud_updated_at :int, cloud_has_progress :bool) -> String:
	if not cloud_has_progress:
		return "upload"
	if cloud_updated_at > local_updated_at:
		return "apply"
	return "upload"

func _cloud_has_progress(cloud_data :Dictionary) -> bool:
	for key in ["total_cases", "unlocked_cases", "current_case", "score"]:
		if cloud_data.has(key):
			return true
	return false

func _apply_cloud_progress(cloud_data :Dictionary, cloud_updated_at :int) -> void:
	total_cases = _read_progress_value(cloud_data, "total_cases", total_cases)
	unlocked_cases = _read_progress_value(cloud_data, "unlocked_cases", unlocked_cases)
	current_case = _read_progress_value(cloud_data, "current_case", current_case)
	score = _read_progress_value(cloud_data, "score", score)
	# Mirror the cloud timestamp so the local save stays in sync with the
	# cloud instead of looking newer and being uploaded again.
	save_data(cloud_updated_at)

## Reads one progress value from the cloud payload.  Accepts both ints and
## floats (JSON numbers often arrive as doubles), converting to int.  Values
## that are not numbers are ignored, so a damaged backend answer cannot
## replace the progress with something that breaks the case selection.
func _read_progress_value(source :Dictionary, key :String, fallback :int) -> int:
	var value = source.get(key, fallback)
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT:
		return int(value)
	return fallback
func initialize_data() -> void:
	total_cases = 160
	unlocked_cases = 1
	current_case = 1
	score = 0
	local_updated_at = 0
	player_data = {
		"total_cases" = 160,
		"unlocked_cases" = 1,
		"current_case" = 1,
		"score" = 0
	}
	# No cloud push here: the next sync (login, app start, case select) fetches
	# the cloud and applies it when it is newer.  Pushing defaults here could
	# overwrite real cloud progress when the local save was missing or damaged.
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
	# Analytics are started before the network calls: the session check can
	# take a moment.  The ad SDK is initialised by the BannerManager, which
	# needs the completion callback before it can request a banner.
	if Engine.has_singleton("ByteBrew"):
		ByteBrew = Engine.get_singleton("ByteBrew")
		if OS.get_name() == "Android":
			ByteBrew.InitializeByteBrew("6KvEdEgZf", "4mVH2zNDdoWgbL+v/jmQCYbL+Jv7nQbZbW2Htmto0H1RMFfVec5VVAWgyHaTnsRX", Engine.get_version_info(), "0.0.1")
			ByteBrew.StartPushNotifications()
		elif OS.get_name() == "iOS":
			pass
	# The session check is awaited on its own signal: auto_login_player()
	# only starts the request, it does not wait for it.  Without this the
	# cloud progress was synced before the session existed and was therefore
	# always discarded.
	SilentWolf.Auth.auto_login_player()
	await SignalTimeout.wait(SilentWolf.Auth.sw_session_check_complete, BACKEND_TIMEOUT)
	await sync_progress()
