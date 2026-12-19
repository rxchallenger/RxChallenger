extends Control

var ScenePath :String
@export var locked_icon :Resource
@export var unlocked_icon :Resource

@onready var v_scrollbar :VScrollBar = %ContentScrollContainer.get_v_scroll_bar()
@onready var ContentScrollContainer :ScrollContainer = %ContentScrollContainer
@onready var ContentVBoxContainer :VBoxContainer = %ContentVBoxContainer
var ScrollValueDifference :int = 0
var value_down :float = 0.0
var value_up :float = 0.0
@export var Case_1_Button :Button

func _enter_tree() -> void:
	ResponsiveSlide.make_responsive(%AnimationPlayer)
	%AnimationPlayer.play("Load")
	# Pin the authored slide base.  Godot's editor re-saves offset_left/offset_right
	# on launch (parking the panel off-screen on a stretched window), and
	# BoardLayout captures the root rect on its first deferred pass, so the
	# authored values must be set here - before that capture runs.
	# offset_right must stay 0.0 so the root width equals the viewport width
	# (parent_w + offset_right - offset_left).  Any non-zero offset_right makes
	# the case select menu wider than the window - it "suddenly becomes too wide"
	# when the window is narrowed.  The slide entrance itself is driven by the
	# AnimationPlayer position track (1080 -> 0), scaled by ResponsiveSlide.
	offset_left = 0.0
	offset_right = 0.0

func _ready() -> void:
	ScriptGlobal.current_scene = get_tree().current_scene
	# Make the local and cloud progress agree before drawing cases so
	# unlocked_cases reflects the latest server state on every entry to case
	# select, not only at app startup (global.gd _ready may run before login,
	# and Login.gd does not await a sync before changing scene).
	# sync_progress() uploads the local save when it is newer and otherwise
	# applies the cloud copy, so a failed cloud save after a win cannot roll
	# the local progress back.  It is awaited so Loading_Cases() runs only
	# after progress is resolved.
	if SilentWolf.Auth.logged_in_player:
		await ScriptGlobal.sync_progress()
	Loading_Cases()
	Case_1_Button.grab_focus()

#func SaveLoad() -> void:
##region New Code Region TESTING
	##ScriptGlobal.total_cases = 100
	##ScriptGlobal.unlocked_cases = 100
	##ScriptGlobal.cloud_save()
##endregion TESTING
	#ScriptGlobal.total_cases = 160
	#ScriptGlobal.save_data()
	#if SilentWolf.Auth.logged_in_player:
		#ScriptGlobal.cloud_save()
		#ScriptGlobal.total_cases = 160
		#ScriptGlobal.cloud_load()

func Loading_Cases() -> void:
	for case in ContentVBoxContainer.get_children():
		if case.name.to_int() <= ScriptGlobal.total_cases and case.name != "StayTuned":
			case.text = "Case " + case.get_name()
			case.connect('button_up', case_button_up.bind(case.name))
			case.connect('button_down', case_button_down.bind(case.name))
		elif case.name == "StayTuned":
			case.text = "Stay Tuned For Updates!"
		else:
			case.queue_free()
		if case.name.is_valid_int():

			if case.name.to_int() <= ScriptGlobal.unlocked_cases:

				case.disabled = false

				case.set_button_icon(
					unlocked_icon
				)

			else:

				case.disabled = true

				case.set_button_icon(
					locked_icon
				)

			case.set_expand_icon(true)

		elif case.name == "StayTuned":

			case.disabled = false
		elif case.name == "StayTuned":
			case.disabled = false
		else:
			case.disabled = true
			case.set_button_icon(locked_icon)
			case.set_expand_icon(true)
func case_button_down(_case_pressed) -> void:
	value_down = v_scrollbar.value
func case_button_up(case_pressed) -> void:
	value_up = v_scrollbar.value
	ScrollValueDifference = abs(value_down - value_up)
	for case in ContentVBoxContainer.get_children():
		if case.name == case_pressed and ScrollValueDifference < 50:
			ScenePath = "res://case_select/cases/"+case_pressed+".tscn"
			%AnimationPlayer.play("Out")
			ScriptGlobal.get_node("LoadingInAudio").play()

func _input(event) -> void:
	if event is InputEventKey and Input.is_action_just_pressed("ui_cancel") and not event.echo:
		_notification(self.NOTIFICATION_WM_GO_BACK_REQUEST)
func _notification(what) -> void:
	if what == self.NOTIFICATION_WM_GO_BACK_REQUEST:
		ScenePath = "res://main_menu/main_menu.tscn"
		ScriptGlobal.get_node("BackAudio").play()
		%AnimationPlayer.play("Out")
func _on_back_button_button_down() -> void:
	ScenePath = "res://main_menu/main_menu.tscn"
	%AnimationPlayer.play("Out")
	ScriptGlobal.get_node("BackAudio").play()
func _on_stay_tuned_button_down() -> void:
	ScriptGlobal.get_node("ClickAudio").play()
	OS.shell_open("https://play.google.com/store/apps/details?id=com.pharmacycafe.goodrx&pcampaignid=web_share")
func Tween_Anim() -> void:
	var tween :Tween = create_tween().set_loops()
	tween.tween_property(%BackButton, "position:x", position.x+10, 0.5 ).as_relative()
	tween.tween_property(%BackButton, "position:x", position.x-10, 0.5 ).as_relative()
func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	match anim_name:
		"Out": get_tree().change_scene_to_file(ScenePath)
		#"Load": Tween_Anim()
func _on_tree_exiting() -> void:
	# The current scene is already gone when the tree is torn down, so it is
	# checked before it is read.
	var tree := get_tree()
	if tree == null:
		return
	var scene := tree.current_scene
	if scene == null:
		return
	ScriptGlobal.previous_scene = scene.name
