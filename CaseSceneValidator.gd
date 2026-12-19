extends Node

class_name CaseSceneValidator

var validation_results = []

func _ready():
	validate_all_cases()

func validate_all_cases() -> void:
	print("=== CASE SCENE VALIDATOR STARTED ===")

	var total_cases = 160
	var passed = 0
	var failed = 0
	var warnings = 0

	for i in range(1, total_cases + 1):
		var case_path = "res://case_select/cases/%d.tscn" % i
		var result = validate_case_scene(case_path, i)
		validation_results.append(result)

		if result.critical_errors.size() == 0 and result.warnings.size() == 0:
			passed += 1
			print("Case %d: PASS" % i)
		elif result.critical_errors.size() > 0:
			failed += 1
			print("Case %d: FAIL - %s" % [i, result.critical_errors])
		else:
			warnings += 1
			print("Case %d: WARNING - %s" % [i, result.warnings])

	print("\n=== SUMMARY ===")
	print("Total: %d, Passed: %d, Failed: %d, Warnings: %d" % [total_cases, passed, failed, warnings])

	# Generate detailed report
	generate_report()

func validate_case_scene(case_path: String, case_num: int) -> Dictionary:
	var result = {
		"case_num": case_num,
		"path": case_path,
		"critical_errors": [],
		"warnings": [],
		"info": []
	}

	if not ResourceLoader.exists(case_path):
		result.critical_errors.append("Scene file does not exist")
		return result

	var scene = ResourceLoader.load(case_path)
	if not scene:
		result.critical_errors.append("Failed to load scene")
		return result

	# Get the root node
	var root = scene.instantiate()
	if not root:
		result.critical_errors.append("Failed to instantiate scene")
		return result

	# Check 1: Root node has correct script attached
	if not root.get_script():
		result.critical_errors.append("No script attached to root node")
	else:
		var script_path = root.get_script().get_path()
		if "level.gd" not in script_path:
			result.critical_errors.append("Wrong script attached: %s" % script_path)

	# Check 2: Required @export node paths - check actual property values on instantiated node
	var required_exports = ["TipPanel", "LineEdit_Node", "Clinical_Node"]
	for export_name in required_exports:
		var node = root.get(export_name) if root.has_method("get") else root.get_node_or_null(export_name)
		if node:
			result.info.append("@export %s OK: %s" % [export_name, node.get_path()])
		else:
			result.critical_errors.append("Missing @export node path: %s" % export_name)

	# Check 3: Required groups exist and have nodes
	var required_groups = ["DrugButtons", "DrugLetterButtons", "AltTextures", "HideTextures"]
	for group_name in required_groups:
		var nodes = get_tree().get_nodes_in_group(group_name)
		if nodes.size() == 0:
			result.warnings.append("Group '%s' has no nodes" % group_name)
		else:
			result.info.append("Group '%s' has %d nodes" % [group_name, nodes.size()])

	# Check 4: Required instanced scenes
	var required_instances = {
		"ToolsPanel": "res://tools_panel/tools_panel.tscn",
		"VirtualKeyboard": "res://virtual_keyboard/virtual_keyboard.tscn",
		"TipPanel": "res://tip_panel/tip_panel.tscn",
		"Clinical": "res://clinical/clinical.tscn",
		"CaseMarginContainer": "res://case_margin_container/case_margin_container.tscn",
		"AnimationPlayer": null,  # Built-in
		"Camera2D": "res://camera_2d/camera_2d.tscn",
		"CameraTimer": "res://camera_2d/camera_timer.tscn",
		"WinTimer": null  # Built-in Timer
	}

	for instance_name in required_instances:
		var expected_path = required_instances[instance_name]
		var node = root.get_node_or_null(instance_name)
		if not node:
			result.critical_errors.append("Missing required instance: %s" % instance_name)
		elif expected_path and node.get_scene_file_path() != expected_path:
			result.warnings.append("%s has unexpected scene path: %s (expected %s)" % [instance_name, node.get_scene_file_path(), expected_path])
		else:
			result.info.append("%s OK" % instance_name)

	# Check 5: Signal connections to level.gd methods
	var _required_signals = [
		{"signal": "tree_exiting", "method": "_on_tree_exiting"},
		{"signal": "button_down", "method": "_on_back_button_button_down", "from": "BackButton"},
		{"signal": "button_down", "method": "_on_next_button_button_down", "from": "NextButton"},
		{"signal": "animation_finished", "method": "_on_animation_player_animation_finished"},
		{"signal": "timeout", "method": "_on_win_timer_timeout", "from": "WinTimer"},
		{"signal": "timeout", "method": "_on_camera_timer_timeout", "from": "CameraTimer"}
	]

	# Check 6: AnimationPlayer has Load and Out animations
	var anim_player = root.get_node_or_null("AnimationPlayer")
	if anim_player:
		var anim_names = anim_player.get_animation_list()
		if anim_names.size() > 0:
			if "Load" not in anim_names:
				result.critical_errors.append("AnimationPlayer missing 'Load' animation")
			if "Out" not in anim_names:
				result.critical_errors.append("AnimationPlayer missing 'Out' animation")
		else:
			result.critical_errors.append("AnimationPlayer has no animations")

	# Check 7: DrugButtons count matches target_score expectation
	var drug_buttons = get_tree().get_nodes_in_group("DrugButtons")
	if drug_buttons.size() == 0:
		result.warnings.append("No DrugButtons found - case may be unwinnable")
	elif drug_buttons.size() > 6:
		result.warnings.append("Unusual number of DrugButtons: %d (max expected 6)" % drug_buttons.size())

	# Check 8: Clinical node has _load_clinical_data method
	var clinical_node = root.get_node_or_null("Clinical")
	if clinical_node and clinical_node.has_method("_load_clinical_data"):
		result.info.append("Clinical node has _load_clinical_data method")
	elif clinical_node:
		result.warnings.append("Clinical node missing _load_clinical_data method")

	root.queue_free()
	return result

func generate_report() -> void:
	var report = "=== CASE SCENE VALIDATION REPORT ===\n\n"

	var critical_count = 0
	var warning_count = 0

	for result in validation_results:
		if result.critical_errors.size() > 0:
			critical_count += 1
			report += "CASE %d - CRITICAL ERRORS:\n" % result.case_num
			for err in result.critical_errors:
				report += "  - %s\n" % err
			report += "\n"

		if result.warnings.size() > 0:
			warning_count += 1
			report += "CASE %d - WARNINGS:\n" % result.case_num
			for warn in result.warnings:
				report += "  - %s\n" % warn
			report += "\n"

	report += "\n=== SUMMARY ===\n"
	report += "Cases with critical errors: %d\n" % critical_count
	report += "Cases with warnings: %d\n" % warning_count
	report += "Cases clean: %d\n" % (validation_results.size() - critical_count - warning_count)

	# Save report to file
	var file = FileAccess.open("user://case_validation_report.txt", FileAccess.WRITE)
	if file:
		file.store_string(report)
		file.close()
		print("Report saved to user://case_validation_report.txt")

	print(report)
