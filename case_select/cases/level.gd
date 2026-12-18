extends Control

const BoardGeometry := preload("res://scripts/board_geometry.gd")

# AdMob classes (global classes, no preload needed)
# const OnUserEarnedRewardListener := preload("res://addons/admob/src/api/listeners/OnUserEarnedRewardListener.gd")
# const RewardedItem := preload("res://addons/admob/src/api/core/RewardedItem.gd")

#region Declaration
var ScenePath :String
var home_icon = preload("res://assets/icons/home.webp")

## Width of the ContentControl at the 1080x2400 design resolution. The case
## board is 1000 design pixels wide and the ContentControl starts 8 pixels
## inside it, so the drug rows are laid out over 992 pixels.
const BOARD_DESIGN_WIDTH :float = 992.0
@onready var DrugButtons_Nodes :Array[Node] = get_tree().get_nodes_in_group("DrugButtons")
@onready var DrugLetterButtons_Nodes :Array[Node] = get_tree().get_nodes_in_group("DrugLetterButtons")
@onready var AltTexture_Nodes :Array[Node] = get_tree().get_nodes_in_group("AltTextures")
@onready var HideTexture_Nodes :Array[Node] = get_tree().get_nodes_in_group("HideTextures")
@export var TipPanel :Node
@export var LineEdit_Node :LineEdit
@export var Clinical_Node : Node
var DrugButtonsTextArray : Array
var current_score :int
var target_score :int
var rewarded_ad : RewardedAd
var rewarded_ad_load_callback := RewardedAdLoadCallback.new()
var on_user_earned_reward_listener := OnUserEarnedRewardListener.new()
var rewarded_ad_loading : bool = false
var rewarded_ad_unit_id : String = ""
## True when the last load attempt failed, so the button can offer a retry.
var rewarded_ad_failed : bool = false
## The banner of this case.  The native view has to be destroyed by hand,
## otherwise every visited case leaves an ad view behind on the device.
var banner_ad_view :AdView = null
## Uppercase trade names of the drug database, built on first use.  Scanning
## the ~780 children of DrugsGlobal on every tap was the most expensive part
## of opening a drug card.
var drug_pictures :Dictionary = {}
var zoom_min :Vector2 = Vector2(1.00001,1.00001)
var zoom_max :Vector2 = Vector2(1.3000001,1.3000001)
var zoom_speed :Vector2 = Vector2(0.15,0.15)
var desired_zoom : Vector2 = Vector2(1.00001,1.00001)
var events = {}
## The attention wiggle on the navigation buttons. Only one may exist at a
## time, otherwise several of them fight over the same property.
var wiggle_tween :Tween = null
#endregion

#region Image Download
const  ImageWeb_scene = preload("res://image_web/image_web.tscn")
## Download helper of the web build, created once and reused.
var image_web_instance :ImageWeb = null
#endregion


func _enter_tree() -> void:
	# The slide of the case board is authored against the 1080 px design
	# width, so it has to be rescaled to the live viewport before it is
	# played. Otherwise the board starts the slide already partly on screen
	# and leaves a strip of itself behind when it leaves.
	ResponsiveSlide.make_responsive(%AnimationPlayer)
	%AnimationPlayer.play("Load")
	%CaseMarginContainer/%Label.text = "Case "+self.name+" - "+%CaseMarginContainer/%Speciality.text
	ScriptGlobal.answer_signal.connect(Solve)
	ScriptGlobal.current_text.connect(CheckLineEdit)

	# Setup rewarded ad reward listener
	on_user_earned_reward_listener.on_user_earned_reward = _on_user_earned_reward
func _process(_delta: float) -> void:
	# The zoom only moves while the player pinches the prescription, so the
	# camera is left alone the rest of the time instead of being rewritten
	# every frame.
	var previous_zoom :Vector2 = $Camera2D.zoom
	$Camera2D.zoom = $Camera2D.zoom.lerp(desired_zoom, _delta * 5.0)
	if not is_equal_approx(previous_zoom.x, $Camera2D.zoom.x):
		# The camera offset holds the board's left edge in place while the
		# content grows to the right and down.
		BoardGeometry.update_camera_offset($Camera2D)
	#%ToolsPanel/%CDTimer.set_wait_time(0.01)

func _ready() -> void:

	await get_tree().process_frame
	ScriptGlobal.current_case = str_to_var(self.name)
	ScriptGlobal.current_scene = get_tree().current_scene
	_apply_responsive_drug_rows()
	Score_Logic()
	DrugButton_Nodes_Logic()
	DrugLetterButtons_Nodes_Logic()
	AltTexture_Nodes_Logic()
	HideTexture_Nodes_Logic()
	HideTexture_Nodes_Visibility("hide")
	AltTexture_Nodes_Visibility("show")
	LineEdit_Node.grab_focus()
	GoNextButton_Logic()
	#%ToolsPanel/%CDTimer.set_wait_time(0.1)
	%ToolsPanel/%CDTimer.start()
	_SignalsConnect()
	#_LoadWebImages()

	#Hiding and Disabling Solved Button
	_HelpButton(true,Color(1,1,1,0))
	#Hiding and Disabling Solved Button
	_SolvedButton(true,Color(1,1,1,0))

	_on_load_banner_pressed()
	# The callbacks have to be in place before the ad is requested, otherwise
	# a fast answer never reaches them.
	rewarded_ad_load_callback.on_ad_failed_to_load = on_rewarded_ad_failed_to_load
	rewarded_ad_load_callback.on_ad_loaded = on_rewarded_ad_loaded
	_load_rewarded_ad()



func _SignalsConnect()->void:
	%ToolsPanel/%CDTimer.timeout.connect(_on_cd_timer_timeout)
	%ToolsPanel/%CDLabelTimer.timeout.connect(_on_cd_label_timer_timeout)
	%ToolsPanel/%HistoryButton.button_down.connect(_on_clinical_button_down.bind("HistoryButton"))
	%ToolsPanel/%ComplaintButton.button_down.connect(_on_clinical_button_down.bind("ComplaintButton"))
	%ToolsPanel/%DiagnosisButton.button_down.connect(_on_clinical_button_down.bind("DiagnosisButton"))
	%ToolsPanel/%LabButton.button_down.connect(_on_clinical_button_down.bind("LabButton"))
	%ToolsPanel/%InteractionButton.button_down.connect(_on_clinical_button_down.bind("InteractionButton"))
	%ToolsPanel/%SolvedButton.button_down.connect(_on_solved_button_button_down)
	%ToolsPanel/%HelpButton.button_down.connect(_on_help_button_button_down)
	%ToolsPanel/%RewardButton.button_down.connect(_on_show_pressed)
	pass

func _SolvedButton(boolean:bool,colour:Color) ->void:
	%ToolsPanel/%SolvedButton.set_modulate(colour)
	%ToolsPanel/%SolvedButton.set_disabled(boolean)

func _HelpButton(boolean:bool,colour:Color) ->void:
	%ToolsPanel/%HelpButton.set_modulate(colour)
	%ToolsPanel/%HelpButton.set_disabled(boolean)


#region Admob
func _get_rewarded_ad_unit_id() -> String:
	if OS.get_name() == "Android":
		return "ca-app-pub-3213953831362227/8327570866"
	elif OS.get_name() == "iOS":
		return "ca-app-pub-3940256099942544/1712485313"
	return ""

func _load_rewarded_ad() -> void:
	"""Load rewarded ad with loading state"""
	if rewarded_ad_loading:
		return

	var unit_id :String = _get_rewarded_ad_unit_id()
	rewarded_ad_unit_id = unit_id
	if unit_id.is_empty():
		# There is no rewarded ad unit on this platform, so no ad can ever be
		# loaded. The button says so instead of pretending an ad is coming.
		rewarded_ad_failed = false
		_update_reward_button()
		return

	rewarded_ad_loading = true
	rewarded_ad_failed = false
	_update_reward_button()
	RewardedAdLoader.new().load(unit_id, AdRequest.new(), rewarded_ad_load_callback)

func _on_load_banner_pressed() -> void:
	var unit_id : String
	if OS.get_name() == "Android":
		unit_id = "ca-app-pub-3213953831362227/4065942055"
		#Google's = "ca-app-pub-3940256099942544/6300978111"
		#Mine = "ca-app-pub-3213953831362227/4065942055"
	elif OS.get_name() == "iOS":
		unit_id = "ca-app-pub-3940256099942544/2934735716"
		#Google's = "ca-app-pub-3940256099942544/2934735716"
	if unit_id.is_empty():
		return
	if banner_ad_view != null:
		return
	banner_ad_view = AdView.new(unit_id, AdSize.LEADERBOARD, AdPosition.Values.TOP)
	banner_ad_view.load_ad(AdRequest.new())

func _on_load_interstitial_pressed() -> void:
	var unit_id : String
	if OS.get_name() == "Android":
		unit_id = "ca-app-pub-3213953831362227/8327570866"
		#Google's = "ca-app-pub-3940256099942544/5224354917"
		#Mine = "ca-app-pub-3213953831362227/8327570866"
	elif OS.get_name() == "iOS":
		unit_id = "ca-app-pub-3940256099942544/1712485313"
		#Google's = "ca-app-pub-3940256099942544/1712485313"

	RewardedAdLoader.new().load(unit_id, AdRequest.new(), rewarded_ad_load_callback)

func on_rewarded_ad_failed_to_load(adError : LoadAdError) -> void:
	rewarded_ad_loading = false
	rewarded_ad_failed = true
	_update_reward_button()

@warning_ignore("shadowed_variable")
func on_rewarded_ad_loaded(rewarded_ad : RewardedAd) -> void:
	self.rewarded_ad = rewarded_ad
	rewarded_ad_loading = false
	rewarded_ad_failed = false
	_update_reward_button()

## Writes the state of the rewarded ad on the button.
##
## The button used to be enabled by the countdown alone, so it showed "Watch Ad
## & Reveal 1 Drug" even when no ad had ever been loaded. Tapping it then did
## nothing at all, because there was no ad to show. The label and the enabled
## state now follow the real state of the ad: the countdown still keeps the
## hint out of reach until it ends, and the reward itself is still granted
## only by the on_user_earned_reward callback.
func _update_reward_button() -> void:
	var button :Button = %ToolsPanel/%RewardButton
	if rewarded_ad_unit_id.is_empty():
		button.text = "Ad not available on this platform"
		button.disabled = true
		return
	if %ToolsPanel/%CDTimer.time_left > 0:
		# The hint is only offered once the countdown is over.
		button.text = "💊 Reveal available after countdown"
		button.disabled = true
		return
	if rewarded_ad_loading:
		button.text = "⏳ Loading ad..."
		button.disabled = true
		return
	if rewarded_ad_failed:
		button.text = "❌ Ad failed - Tap to retry"
		button.disabled = false
		return
	if rewarded_ad != null:
		button.text = "🎁 Watch Ad & Reveal 1 Drug"
		button.disabled = false
		return
	button.text = "❌ Ad failed - Tap to retry"
	button.disabled = false

func _on_show_pressed():
	if rewarded_ad != null:
		rewarded_ad.show(on_user_earned_reward_listener)
		# Pre-load next ad after showing
		_load_rewarded_ad()
		return
	# No ad is ready to be shown. A tap retries the load instead of doing
	# nothing, so the button always reacts to the player.
	if rewarded_ad_unit_id.is_empty():
		_update_reward_button()
		return
	_load_rewarded_ad()

func _on_user_earned_reward(_rewarded_item : RewardedItem) -> void:
	# Reveal one unsolved drug
	_on_help_button_button_down()
#endregion


func Time_Left() -> Array:
	var time_left = %ToolsPanel/%CDTimer.time_left
	var minute = floor(time_left / 60)
	var second = int(time_left) % 60
	return [minute, second]

func _on_cd_label_timer_timeout() -> void:
	"""Update countdown label once per second instead of every frame"""
	%ToolsPanel/%CDLabel.text = "%02d:%02d" % Time_Left()

func _on_cd_timer_timeout() -> void:
	_load_rewarded_ad()
	_HelpButton(false,Color(1,1,1,1))
	_update_reward_button()
func Score_Logic() -> void:
	for DrugButtons_Node in DrugButtons_Nodes:
		target_score +=1
	%CaseMarginContainer/%Score.text = var_to_str(current_score)+"/"+var_to_str(target_score)
## Re-anchors the drug rows (letter count badge, alternative/hide icons and the
## drug button) so they keep their position relative to the case board on any
## screen width.
##
## The rows are authored with absolute offsets against a 992 pixel wide
## ContentControl, while the board itself is now proportional to the screen.
## Without this the rows would stay glued to the left edge of a wide viewport
## and the score badge would stay in the middle of the board.
##
## Each row is re-anchored as a unit: the row follows the board width, while
## the spacing and the size of the badges, icons and buttons stay exactly as
## designed (no stretched icons, no resized text).
func _apply_responsive_drug_rows() -> void:
	var content := get_node_or_null("CaseMarginContainer/Panel/ContentControl")
	if content == null:
		return
	var rows :Dictionary = {}
	for child in content.get_children():
		var control := child as Control
		if control == null:
			continue
		if control.name == "Score":
			# Pinned to the right edge of the board, keeping its designed inset.
			var gap_from_left :float = BOARD_DESIGN_WIDTH - control.offset_left
			var gap_from_right :float = BOARD_DESIGN_WIDTH - control.offset_right
			control.anchor_left = 1.0
			control.anchor_right = 1.0
			control.offset_left = -gap_from_left
			control.offset_right = -gap_from_right
			continue
		var index :int = _row_index_of(control.name)
		if index < 0:
			continue
		if not rows.has(index):
			rows[index] = []
		rows[index].append(control)
	for index in rows:
		var row :Array = rows[index]
		var row_left :float = row[0].offset_left
		for element in row:
			row_left = minf(row_left, (element as Control).offset_left)
		for element in row:
			var row_element := element as Control
			var design_left :float = row_element.offset_left
			var design_right :float = row_element.offset_right
			row_element.anchor_left = row_left / BOARD_DESIGN_WIDTH
			row_element.anchor_right = row_left / BOARD_DESIGN_WIDTH
			row_element.offset_left = design_left - row_left
			row_element.offset_right = design_right - row_left

## Returns the row number of a drug row node ("Drug3" -> 3) or -1 when the
## name does not end in a number.
func _row_index_of(node_name :String) -> int:
	var digits := ""
	for i in range(node_name.length() - 1, -1, -1):
		var character := node_name[i]
		if not character.is_valid_int():
			break
		digits = character + digits
	if digits.is_empty():
		return -1
	return digits.to_int()

func DrugButton_Nodes_Logic() -> void:

	for DrugButtons_Node in DrugButtons_Nodes:
		DrugButtons_Node.hide()
		var DrugButtons_Clicked :Array
		DrugButtons_Clicked.append(DrugButtons_Node.text)
		DrugButtons_Clicked.append(DrugButtons_Node)
		DrugButtons_Node.connect('button_down', Show_Tip_Pannel.bindv(DrugButtons_Clicked))



func DrugLetterButtons_Nodes_Logic() -> void:
	var N_Of_Drugs :int = 1
	for DrugButtons_Node in DrugButtons_Nodes:
		DrugButtonsTextArray.append(DrugButtons_Node.text)
		var DrugLetterCount = get_node_or_null("CaseMarginContainer/Panel/ContentControl/DrugLetterCount%s"%str(N_Of_Drugs))
		if DrugLetterCount != null:
			DrugLetterCount.text = str(DrugButtons_Node.text.length())
		N_Of_Drugs +=1
func AltTexture_Nodes_Logic() -> void:
	var N_Of_Drugs :int = 1
	for AltTexture_Node in AltTexture_Nodes:
		var DrugButton_Node = get_node_or_null("CaseMarginContainer/Panel/ContentControl/Drug%s"%str(N_Of_Drugs))
		if DrugButton_Node != null:
			var AltTexture_Clicked :Array
			AltTexture_Clicked.append(DrugButton_Node.text)
			AltTexture_Clicked.append(AltTexture_Node)
			AltTexture_Node.connect('button_down', Show_Tip_Pannel.bindv(AltTexture_Clicked))
		N_Of_Drugs +=1
func HideTexture_Nodes_Logic() -> void:
	var N_Of_Drugs :int = 1
	for DrugButtons_Node in DrugButtons_Nodes:
		var HideDrug = get_node_or_null("CaseMarginContainer/Panel/ContentControl/HideDrug%s"%str(N_Of_Drugs))
		if HideDrug != null:
			HideDrug.connect('button_down', Drug_Visibility.bind(DrugButtons_Node))
		N_Of_Drugs +=1
func HideTexture_Nodes_Visibility(visibility :String) -> void:
	for HideTexture_Node in HideTexture_Nodes:
		if visibility == "show":
			HideTexture_Node.show()
		elif visibility == "hide":
			HideTexture_Node.hide()
func AltTexture_Nodes_Visibility(visibility :String) -> void:
	for AltTexture_Node in AltTexture_Nodes:
		if visibility == "show":
			AltTexture_Node.show()
		elif visibility == "hide":
			AltTexture_Node.hide()
func Drug_Visibility(DrugButtons_Node :Node) ->void:
	ScriptGlobal.get_node("ClickAudio").play()
	if DrugButtons_Node.is_visible_in_tree():
		DrugButtons_Node.hide()
	else:
		DrugButtons_Node.show()
func Show_Tip_Pannel(Trade :String, node :Node):
	ScriptGlobal.get_node("ClickAudio").play()
	if node is Button:
		%TipPanel/%TradeMarginContainer.show()
		%TipPanel/%AlternativesMarginContainer.show()
	elif node is TextureButton:
		%TipPanel/%TradeMarginContainer.hide()
		%TipPanel/%AlternativesMarginContainer.hide()

	# Load drug data from JSON via DrugsGlobal (which now loads from JSON).
	# A trade name that is not in the database returns null from the
	# dictionaries, so every value is converted to a string before it is
	# handed to a text label.
	var trade_name :String = Trade
	var alternatives :String = str(DrugsGlobal.alternatives_dictionary.get(Trade, ""))
	var generic_name :String = str(DrugsGlobal.generic_dictionary.get(Trade, ""))
	var data :String = str(DrugsGlobal.drugdata_dictionary.get(generic_name, ""))
	%TipPanel/%TradeLabel.text = trade_name
	%TipPanel/%AlternativesText.text = alternatives
	%TipPanel/%DrugDataLabel.text = generic_name
	%TipPanel/%DrugDataText.text = data

	if OS.has_feature("web"):
		_download_web_drug_picture(Trade)
	else:
		# Load texture from DrugsGlobal children (for images)
		var picture :Texture2D = _get_drug_picture(Trade)
		if picture != null:
			%TipPanel/%TradePicture.set_texture(picture)

	TipPanel.get_node("AnimationPlayer").play("Load")


## Returns the picture of a trade name, or null when the drug has no picture.
## The pictures of the database are collected once and then reused, instead of
## walking through the ~780 children of DrugsGlobal on every tap.
func _get_drug_picture(trade_name :String) -> Texture2D:
	if drug_pictures.is_empty():
		for drug_texture in DrugsGlobal.get_children():
			var texture_rect := drug_texture as TextureRect
			if texture_rect == null:
				continue
			drug_pictures[drug_texture.name] = texture_rect.get_texture()
	return drug_pictures.get(trade_name, null)


## Downloads the picture of a drug on the web build.  One download helper is
## kept for the whole case and reused, so opening many drug cards does not
## pile up request nodes.
func _download_web_drug_picture(trade_name :String) -> void:
	var base_url :String = "https://raw.githubusercontent.com/rxchallenger/RxChallenger/main/assets/drugs/"
	var image_url :String = base_url + trade_name.to_lower() + ".webp"
	if image_web_instance == null:
		image_web_instance = ImageWeb_scene.instantiate()
		add_child(image_web_instance)
		image_web_instance.image_loaded.connect(_on_web_drug_picture_loaded)
	image_web_instance.url = image_url
	image_web_instance.download_image()


func _on_web_drug_picture_loaded(texture :Texture2D) -> void:
	if not is_instance_valid(self):
		return
	%TipPanel/%TradePicture.texture = texture


func CheckLineEdit(current_text :String) -> void:
	if current_text in DrugButtonsTextArray:
		Solve(current_text)
		%VirtualKeyboard/%LineEdit.clear()
func Solve(answer :String) -> void:
	if answer != "":
		var loop :int = 1
		for DrugButtons_Node in DrugButtons_Nodes:
			if answer == DrugButtons_Node.text:
				DrugButtons_Node.show()
				DrugButtons_Node.emit_signal("button_down")
				var AltTexture_Node = get_node_or_null("CaseMarginContainer/Panel/ContentControl/Alt%s"%str(loop))
				if AltTexture_Node != null and AltTexture_Node.is_visible_in_tree():
					ScriptGlobal.get_node("CorrectAudio").play()
					current_score += 1
					Update_Score()
					AltTexture_Node.hide()
					Win()
				var HideDrug_Node = get_node_or_null("CaseMarginContainer/Panel/ContentControl/HideDrug%s"%str(loop))
				if HideDrug_Node != null:
					HideDrug_Node.show()
			loop += 1

		if DrugButtonsTextArray.has(answer) == false:
			ScriptGlobal.get_node("WrongAudio").play()
func Update_Score() -> void:
	%CaseMarginContainer/%Score.text = var_to_str(current_score)+"/"+var_to_str(target_score)
func Win() -> void:
	if current_score == target_score:
		ScriptGlobal.get_node("SuccessAudio").play()
		for DrugButtons_Node in DrugButtons_Nodes:
			DrugButtons_Node.show()
		%CaseMarginContainer/%CPUParticles2D.set_emitting(true)
		%ToolsPanel/%CDTimer.stop()
		if ResourceLoader.exists("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn"):
			if ScriptGlobal.current_case+1 > ScriptGlobal.unlocked_cases and ScriptGlobal.total_cases>ScriptGlobal.current_case:
				ScriptGlobal.unlocked_cases = ScriptGlobal.current_case + 1
			ScriptGlobal.score = ScriptGlobal.unlocked_cases*100
			ScriptGlobal.save_data()
			# The next button is released before the backend is asked, so the
			# player is never held back by a slow or missing answer.
			GoNextButton_Logic()
			if SilentWolf.Auth.logged_in_player:
				ScriptGlobal.cloud_save()
				await _submit_leaderboard_score()
			return
	GoNextButton_Logic()


## Sends the score to the leaderboard.  The wait is bounded: the plugin does
## not emit its signal when the request fails, and an unbounded wait left the
## player stuck on the solved case.
func _submit_leaderboard_score() -> void:
	var sw_result = await SignalTimeout.wait(
		SilentWolf.Scores.sw_top_player_score_complete,
		ScriptGlobal.BACKEND_TIMEOUT,
		func(): SilentWolf.Scores.get_top_score_by_player(SilentWolf.Auth.logged_in_player)
	)
	if not is_instance_valid(self):
		return
	if sw_result == null or not sw_result is Dictionary:
		push_warning("The leaderboard did not answer in time.")
		return
	var ldboard_name = "main"
	var metadata = {"name": OS.get_name(),
	"unique_id": OS.get_unique_id(),
	"processor_count": OS.get_processor_count(),
	"model_name": OS.get_model_name()
	}
	var top_score = sw_result.get("top_score", null)
	if not top_score is Dictionary:
		SilentWolf.Scores.save_score(SilentWolf.Auth.logged_in_player, ScriptGlobal.score, ldboard_name, metadata)
		return
	var best_score = top_score.get("score", 0)
	if typeof(best_score) != TYPE_INT:
		best_score = 0
	if ScriptGlobal.score > best_score:
		SilentWolf.Scores.save_score(SilentWolf.Auth.logged_in_player, ScriptGlobal.score, ldboard_name, metadata)
func _on_win_timer_timeout() -> void:
	if current_score == target_score:
		%CaseMarginContainer/%CPUParticles2D.set_emitting(true)
func GoNextButton_Logic() -> void:
	if ScriptGlobal.unlocked_cases > ScriptGlobal.current_case and \
	ResourceLoader.exists("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn"):
		%CaseMarginContainer/%NextButton.modulate.a = 1.0
		%CaseMarginContainer/%NextButton.disabled = false
	elif ResourceLoader.exists("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn"):
		%CaseMarginContainer/%NextButton.modulate.a = 0.0
		%CaseMarginContainer/%NextButton.disabled = true
	if ResourceLoader.exists("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn")\
	and ScriptGlobal.total_cases == ScriptGlobal.current_case:
		%CaseMarginContainer/%NextButton.modulate.a = 1.0
		%CaseMarginContainer/%NextButton.disabled = false
		%CaseMarginContainer/%NextButton.set_texture_normal(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_disabled(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_hover(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_focused(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_pressed(home_icon)
	if ResourceLoader.exists("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn") == false:
		%CaseMarginContainer/%NextButton.modulate.a = 1.0
		%CaseMarginContainer/%NextButton.disabled = false
		%CaseMarginContainer/%NextButton.set_texture_normal(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_disabled(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_hover(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_focused(home_icon)
		%CaseMarginContainer/%NextButton.set_texture_pressed(home_icon)
func navigate_to_scene(target_path: String, anim_name: String = "Out", audio_name: String = "LoadingInAudio") -> void:
	"""Unified scene navigation with consistent animation and audio"""
	ScenePath = target_path
	%AnimationPlayer.play(anim_name)
	ScriptGlobal.get_node(audio_name).play()


func _on_next_button_button_down() -> void:
	if ResourceLoader.exists("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn")\
	and ScriptGlobal.total_cases > ScriptGlobal.current_case:
		navigate_to_scene("res://case_select/cases/" + var_to_str(ScriptGlobal.current_case+1)+".tscn", "Out", "LoadingInAudio")
	else:
		navigate_to_scene("res://case_select/case_select.tscn", "Out", "LoadingInAudio")
func AutoLoadNextLevel() -> void:
	await get_tree().create_timer(3.0).timeout
	_on_next_button_button_down()

func _input(event) -> void:
	if event is InputEventKey and Input.is_action_just_pressed("ui_cancel") and not event.echo:
		_notification(self.NOTIFICATION_WM_GO_BACK_REQUEST)
	if event is InputEventMouseButton:
		if event.is_pressed():
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				if desired_zoom > zoom_min:
					desired_zoom -= zoom_speed
			if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if  desired_zoom < zoom_max:
					desired_zoom += zoom_speed
					$CameraTimer.start()
	if event is InputEventScreenTouch:
		if event.pressed:
			events[event.index] = event.position
		else:
			events.erase(event.index)
		# A single finger (or none) is not a pinch, so the zoom goes back to
		# the normal level.
		if events.size() <= 1:
			desired_zoom = Vector2(1.00001,1.00001)
	if event is InputEventScreenDrag:
		if events.size() == 2:
			if  desired_zoom < zoom_max:
				desired_zoom += zoom_speed
		if events.size() <= 1:
			$CameraTimer.start()
func _on_camera_timer_timeout() -> void:
	if desired_zoom > zoom_min:
		desired_zoom = Vector2(1.00001,1.00001)

func _notification(what) -> void:
	if what == self.NOTIFICATION_WM_GO_BACK_REQUEST:
		navigate_to_scene("res://case_select/case_select.tscn", "Out", "LoadingOutAudio")
func _on_back_button_button_down() -> void:
	navigate_to_scene("res://case_select/case_select.tscn", "Out", "LoadingOutAudio")

## Draws attention to the navigation buttons without moving them.
##
## The wiggle used to write `position:x` on the buttons. The arrow buttons live
## in the header's HBoxContainer and the tools buttons in their own container,
## so every write fought the container's layout and pulled the buttons out of
## their slots while the player was trying to tap them. Scaling is a
## visual-only transform: the container keeps owning position and size, so the
## buttons stay exactly where they belong and still get the attention pulse.
##
## The old tween also ran its steps one after another, so the arrows only
## pulsed during the first second of a cycle that lasted several seconds. The
## steps now run in parallel, which keeps every button pulsing together.
func Tween_Anim() -> void:
	if wiggle_tween != null and wiggle_tween.is_valid():
		wiggle_tween.kill()
	var pulsing :Array[Control] = []
	pulsing.append(%CaseMarginContainer/%BackButton)
	pulsing.append(%CaseMarginContainer/%NextButton)
	for button_node in $ToolsPanel/Panel/VBoxContainer/HBoxContainer.get_children():
		if button_node is Control:
			pulsing.append(button_node)
	wiggle_tween = create_tween().set_loops()
	wiggle_tween.set_parallel(true)
	for control in pulsing:
		control.pivot_offset = control.size * 0.5
		wiggle_tween.tween_property(control, "scale", Vector2(1.08, 1.08), 0.25)
	for control in pulsing:
		wiggle_tween.chain().tween_property(control, "scale", Vector2.ONE, 0.25)
func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	match anim_name:
		"Out": get_tree().change_scene_to_file(ScenePath)
		"Load": Tween_Anim()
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


func _exit_tree() -> void:
	# The native banner has to be destroyed by hand, otherwise every visited
	# case leaves an ad view behind on the device.
	if banner_ad_view != null:
		banner_ad_view.destroy()
		banner_ad_view = null

# Clinical data mapping for unified button handler
var clinical_data_map : Dictionary = {
	"HistoryButton": {"title": "Patient History", "dict_key": "history_dic", "button_path": "%ToolsPanel/%HistoryButton"},
	"ComplaintButton": {"title": "Chief Complaint", "dict_key": "complaint_dic", "button_path": "%ToolsPanel/%ComplaintButton"},
	"DiagnosisButton": {"title": "Diagnosis", "dict_key": "diagnosis_dic", "button_path": "%ToolsPanel/%DiagnosisButton"},
	"LabButton": {"title": "Laboratory Values", "dict_key": "lab_dic", "button_path": "%ToolsPanel/%LabButton"},
	"InteractionButton": {"title": "Drug Interactions", "dict_key": "interaction_dic", "button_path": "%ToolsPanel/%InteractionButton"},
}

func _on_clinical_button_down(button_name: String) -> void:
	"""Unified handler for all clinical panel buttons"""
	var data = clinical_data_map.get(button_name)
	if not data:
		return

	%Clinical.show()
	$Clinical/%Button.grab_focus()
	ScriptGlobal.get_node("ClickAudio").play()
	%Clinical/%Label.text = data.title

	# Load clinical data from JSON resource
	var clinical_node = %Clinical
	var clinical_data = clinical_node._load_clinical_data(str(ScriptGlobal.current_case))
	var clinical_text = clinical_data.get(data.dict_key, "")
	%Clinical/%RichTextLabel.text = clinical_text

	%Clinical/%TextureRect.texture = get_node(data.button_path).texture_normal


#region Help
func _on_help_button_button_down() -> void:
	var loop :int = 1
	for x in range(DrugButtons_Nodes.size()):
		var HideDrug_Node = get_node_or_null("CaseMarginContainer/Panel/ContentControl/HideDrug%s"%str(loop))
		if HideDrug_Node == null:
			loop += 1
			continue
		if x<DrugButtons_Nodes.size() && DrugButtons_Nodes[x].is_visible() == false && HideDrug_Node.is_visible() == false:
			Solve(DrugButtons_Nodes[x].text)
			%ToolsPanel/%CDTimer.start()
			_HelpButton(true,Color(1,1,1,0))
			# Load ad on demand when user taps help
			_load_rewarded_ad()
			if OS.get_name() == "Android" or OS.get_name() == "iOS":
				DisplayServer.virtual_keyboard_hide()
			break
		else:
			x += 1
			loop +=1
func _on_solved_button_button_down() -> void:
	for DrugButtons_Node in DrugButtons_Nodes:
		Solve(DrugButtons_Node.text)
		TipPanel.hide()
#endregion
