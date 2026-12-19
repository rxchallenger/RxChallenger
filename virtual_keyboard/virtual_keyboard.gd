extends Control

@onready var keyboard_buttons :Array[Node] = _collect_keyboard_buttons()

@onready var database_global_trades = DatabaseGlobal.get_node(
"DatabaseMarginContainer/Panel/ContentScrollContainer/ContentVBoxContainer"
).get_children()

@onready var line_edit = %LineEdit
@onready var del_button = %Del
@onready var enter_button = %Enter
@onready var letter_count = %LetterCount
@onready var timer = $Timer
@onready var filter_timer = $FilterTimer

var accept_input := true
var updating_text := false
var pending_filter_text := ""

## Uppercase names of the database.  They are built the first time the
## database is filtered, because the database fills its labels after this
## keyboard is ready.
var database_names :PackedStringArray = PackedStringArray()
var database_names_built := false

## Compiled once instead of on every keystroke.
var letters_only := RegEx.new()

## True when this keyboard belongs to the database screen.  The keyboard
## scene is shared with the cases; only the database keyboard filters the
## drug list, so a case keyboard must not hide the database's buttons.
func _is_database_keyboard() -> bool:
	return get_parent().name == "DatabaseGlobal"

func _ready() -> void:
	letters_only.compile("[A-Za-z]")
	connect_button_signals()
	update_buttons()
	update_letter_count()

## Collects the key buttons of this keyboard.
func _collect_keyboard_buttons() -> Array[Node]:
	var buttons :Array[Node] = []
	var panel := get_node_or_null("KeyboardPanel")
	if panel == null:
		return buttons
	for child in panel.find_children("*", "Button", true, false):
		buttons.append(child)
	return buttons

func connect_button_signals() -> void:
	for button in keyboard_buttons:
		if button is Button:
			button.pressed.connect(_on_keyboard_button_pressed.bind(button))

func _on_keyboard_button_pressed(button: Button) -> void:
	line_edit_typing(button.name)



	if button:
		tween_button(button)

func _input(event: InputEvent) -> void:
	# A keyboard that is not on screen must not swallow the keys of the one
	# that is.
	if not accept_input or not is_visible_in_tree():
		return

	if event.is_action_pressed("ui_accept"):
		accept_input = false
		line_edit_typing("Enter")
		timer.start()

func _on_timer_timeout() -> void:
	accept_input = true

func line_edit_typing(button_name: String) -> void:

	match button_name:

		"Del":
			if line_edit.text.length() > 0:
				line_edit.text = line_edit.text.substr(
					0,
					line_edit.text.length() - 1
			)

		"Enter":
			if get_parent().name == "DatabaseGlobal":
				line_edit.clear()
			else:
				var answer: String = line_edit.text.to_upper()
				ScriptGlobal.answer_signal.emit(answer)
			line_edit.clear()

		_:
			line_edit.text += button_name

	update_buttons()
	update_letter_count()

	# Only the database keyboard filters the drug list.  The case keyboard
	# shares this scene but must not touch the database's persistent list.
	if _is_database_keyboard():
		pending_filter_text = line_edit.text.to_upper()
		filter_timer.start()

	ScriptGlobal.current_text.emit(line_edit.text)

func update_buttons() -> void:
	var has_text: bool = line_edit.text.length() > 0

	del_button.disabled = not has_text
	enter_button.disabled = not has_text

func update_letter_count() -> void:
	letter_count.text = "Char: %d" % line_edit.text.length()

func _on_line_edit_text_changed(new_text: String) -> void:

	if updating_text:
		return

	updating_text = true

	var filtered_text := ""

	for result in letters_only.search_all(new_text):
		filtered_text += result.get_string().to_upper()

	if filtered_text != line_edit.text:
		line_edit.text = filtered_text
		line_edit.set_caret_column(line_edit.text.length())

	update_buttons()
	update_letter_count()

	# Debounced filtering - only the database keyboard filters the drug list
	if _is_database_keyboard():
		pending_filter_text = filtered_text
		filter_timer.start()

	ScriptGlobal.current_text.emit(line_edit.text)

	var audio_player = ScriptGlobal.get_node_or_null("KeypressAudio")
	if audio_player:
		audio_player.play()

	updating_text = false


func _on_filter_timer_timeout() -> void:
	"""Debounced database filtering - only runs after user stops typing for 150ms"""
	if not _is_database_keyboard():
		return
	filter_database(pending_filter_text)

func filter_database(search_text: String) -> void:

	if not database_names_built:
		_build_database_names()

	if search_text.is_empty():

		for item in database_global_trades:
			if item.text != "":
				item.show()

		return

	# One pass over the database: the previous version collected the matches
	# in a list and then searched that list again for every entry, which
	# turned every keystroke into a quadratic walk over ~1000 entries.
	var needle := search_text.to_upper()

	for index in database_global_trades.size():
		var item = database_global_trades[index]
		var entry_name :String = database_names[index] if index < database_names.size() else item.text.to_upper()
		if entry_name != "" and needle in entry_name:
			item.show()
		else:
			item.hide()


## Stores the uppercase name of every database entry once, so the filter does
## not have to upper case the whole database on every keystroke.
func _build_database_names() -> void:
	database_names.resize(database_global_trades.size())
	for index in database_global_trades.size():
		database_names[index] = database_global_trades[index].text.to_upper()
	database_names_built = true

## Prepares the keyboard and the drug list for a fresh visit to the
## database.
##
## The database is a persistent autoload, so a filter left by a previous
## visit (or by a case keyboard, which used to share this list) would keep
## every drug hidden when the database is shown again.
func reset_for_open() -> void:
	if not _is_database_keyboard():
		return
	line_edit.clear()
	filter_timer.stop()
	pending_filter_text = ""
	update_buttons()
	update_letter_count()
	filter_database("")

func tween_button(button: Button) -> void:

	var tween := create_tween()

	tween.tween_property(
		button,
		"scale",
		Vector2(1.1, 1.1),
		0.1
	)

	tween.tween_property(
		button,
		"modulate",
		Color("PINK"),
		0.1
	)

	tween.tween_property(
		button,
		"scale",
		Vector2.ONE,
		0.1
	)

	tween.tween_property(
		button,
		"modulate",
		Color.WHITE,
		0.1
	)
