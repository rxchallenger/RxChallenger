extends Control

@export var ContentVBoxContainer :VBoxContainer
@export var ContentScrollContainer :ScrollContainer
@onready var v_scrollbar :VScrollBar = ContentScrollContainer.get_v_scroll_bar()

@onready var Buttons_Count :int = ContentVBoxContainer.get_child_count()
var Database_Drug_Count :int = DrugsGlobal.get_child_count()
var x :int = 0

var DrugButtons :Button
var ScrollValueDifference :int = 0
var value_down :float = 0.0
var value_up :float = 0.0

var parent :Node
## The attention wiggle on the back button. Only one may exist at a time,
## otherwise several of them fight over the same property.
var wiggle_tween :Tween = null

#region Image Download
const  ImageWeb_scene = preload("res://image_web/image_web.tscn")
## Download helper of the web build, created once and reused.
var image_web_instance :ImageWeb = null
## Uppercase trade names of the drug database, built on first use.
var drug_pictures :Dictionary = {}
#endregion

func _enter_tree() -> void:
	ResponsiveSlide.make_responsive(%AnimationPlayer)
	hide()

func _ready() -> void:
	Loading_Drugs()
	# The database is a persistent autoload.  Reset any filter left by a
	# previous visit when it is shown again.
	visibility_changed.connect(_on_visibility_changed)

func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		var keyboard := get_node_or_null("VirtualKeyboard")
		if keyboard != null and keyboard.has_method("reset_for_open"):
			keyboard.reset_for_open()


func Loading_Drugs() -> void:
	for node in DrugsGlobal.get_children():
		if Database_Drug_Count <= Buttons_Count and x <= Database_Drug_Count:
			DrugButtons = ContentVBoxContainer.get_child(x)
			DrugButtons.text = node.name
			DrugButtons.connect('button_up', drug_button_up.bind(node.name))
			DrugButtons.connect('button_down', drug_button_down.bind(node.name))
			x += 1
	for node in ContentVBoxContainer.get_children():
		if node.text == "":
			node.hide()

func drug_button_down(_drug_pressed) -> void:
	value_down = v_scrollbar.value
func drug_button_up(drug_pressed) -> void:
	value_up = v_scrollbar.value
	ScrollValueDifference = abs(value_down - value_up)
	for node in ContentVBoxContainer.get_children() :
		if node.text == drug_pressed and ScrollValueDifference < 50:
			DrugInfo(node.text)
			%AnimationPlayer.play("OutTip")
			ScriptGlobal.get_node("ClickAudio").play()

func DrugInfo(drug_name) -> void:
	# Load drug data from JSON via DrugsGlobal (which now loads from JSON).
	# A name that is not in the database returns null from the dictionaries,
	# so every value is converted to a string before it is handed to a text
	# label.
	var trade_name :String = drug_name
	var alternatives :String = str(DrugsGlobal.alternatives_dictionary.get(drug_name, ""))
	var generic_name :String = str(DrugsGlobal.generic_dictionary.get(drug_name, ""))
	var data :String = str(DrugsGlobal.drugdata_dictionary.get(generic_name, ""))
	%TipPanel/%TradeLabel.text = trade_name
	#%TipPanel/%TradePicture.set_texture(picture)
	%TipPanel/%AlternativesText.text = alternatives
	%TipPanel/%DrugDataLabel.text = generic_name
	%TipPanel/%DrugDataText.text = data

	if OS.has_feature("web"):
		_download_web_drug_picture(trade_name)
	else:
		# Load texture from DrugsGlobal children (for images)
		var picture :Texture2D = _get_drug_picture(trade_name)
		if picture != null:
			%TipPanel/%TradePicture.set_texture(picture)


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
## kept for the whole session and reused, so browsing many drugs does not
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
	%TipPanel/%TradePicture.texture = texture

func _input(event) -> void:
	if event is InputEventKey and Input.is_action_just_pressed("ui_cancel") and not event.echo:
		_notification(self.NOTIFICATION_WM_GO_BACK_REQUEST)
func _notification(what) -> void:
	if what == self.NOTIFICATION_WM_GO_BACK_REQUEST:
		ScriptGlobal.get_node("BackAudio").play()
		%AnimationPlayer.play("Out")
func _on_back_button_button_down() -> void:
	%AnimationPlayer.play("Out")
	ScriptGlobal.get_node("BackAudio").play()
	parent = get_parent()
	parent.get_node("DatabaseGlobal/VirtualKeyboard/SolvingPanel/VBoxContainer/LineEdit").clear()

func Showing_MainMenu() -> void:
	hide()
	ContentScrollContainer.set_v_scroll(0)
	var MainMenu :Node = get_parent().get_node("/root/MainMenu")
	var MainMenu_Anim :Node = get_parent().get_node("/root/MainMenu/AnimationPlayer")
	MainMenu.show()
	MainMenu_Anim.play("Load")

## Draws attention to the back button without moving it.
##
## The wiggle used to write `position:x` on the button. The button lives in the
## header's HSplitContainer, so every write fought the container's layout, and
## because the target was an absolute value computed from the current position,
## each new open of the database added another permanent 5 px offset (the
## button drifted away from its slot on every visit). Scaling is a visual-only
## transform: the container keeps owning the position and the size, so the
## button stays exactly where it belongs and still gets the attention pulse.
func Tween_Anim() -> void:
	if wiggle_tween != null and wiggle_tween.is_valid():
		wiggle_tween.kill()
	%BackButton.pivot_offset = %BackButton.size * 0.5
	wiggle_tween = create_tween().set_loops()
	wiggle_tween.tween_property(%BackButton, "scale", Vector2(1.08, 1.08), 0.25)
	wiggle_tween.tween_property(%BackButton, "scale", Vector2.ONE, 0.25)
func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "Out" and get_parent().has_node("/root/MainMenu") and is_visible_in_tree():
		Showing_MainMenu()
		var focus_button :Node = get_parent().get_node("/root/MainMenu/MenuGridContainer/CaseSelectButton")
		focus_button.grab_focus()

	elif anim_name == "OutTip" and get_parent().has_node("/root/MainMenu") and is_visible_in_tree():
		%TipPanel/%AnimationPlayer.play("Load")

	elif anim_name == "Load":
		Tween_Anim()
