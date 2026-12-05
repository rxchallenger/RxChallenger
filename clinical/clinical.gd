extends Control

var current_case :int = ScriptGlobal.current_case

# JSON data cache
var _clinical_data_cache : Dictionary = {}

func _enter_tree() -> void:
	hide()

func _load_clinical_data(case_num: String) -> Dictionary:
	"""Load clinical data from JSON resource for a specific case"""
	if _clinical_data_cache.has(case_num):
		return _clinical_data_cache[case_num]

	# Pad case number with zeros (e.g., "1" -> "001")
	var padded_case = case_num.pad_zeros(3)
	var json_path = "res://resources/clinical/case_%s.json" % padded_case
	if ResourceLoader.exists(json_path):
		var json_resource = ResourceLoader.load(json_path)
		if json_resource:
			# JSON resource has .data property containing parsed dictionary
			_clinical_data_cache[case_num] = json_resource.data
			return json_resource.data

	# Return empty dict if not found
	return {
		"history_dic": "",
		"complaint_dic": "",
		"diagnosis_dic": "",
		"lab_dic": "",
		"interaction_dic": ""
	}

# Backward compatibility: provide dictionary-like access to clinical data
# These are now computed properties that load from JSON
func _get_history_dic() -> Dictionary:
	var result = {}
	for i in range(1, 161):
		var data = _load_clinical_data(str(i))
		result[str(i)] = data.get("history_dic", "")
	return result

func _get_complaint_dic() -> Dictionary:
	var result = {}
	for i in range(1, 161):
		var data = _load_clinical_data(str(i))
		result[str(i)] = data.get("complaint_dic", "")
	return result

func _get_diagnosis_dic() -> Dictionary:
	var result = {}
	for i in range(1, 161):
		var data = _load_clinical_data(str(i))
		result[str(i)] = data.get("diagnosis_dic", "")
	return result

func _get_lab_dic() -> Dictionary:
	var result = {}
	for i in range(1, 161):
		var data = _load_clinical_data(str(i))
		result[str(i)] = data.get("lab_dic", "")
	return result

func _get_interaction_dic() -> Dictionary:
	var result = {}
	for i in range(1, 161):
		var data = _load_clinical_data(str(i))
		result[str(i)] = data.get("interaction_dic", "")
	return result

# Expose as properties for backward compatibility
func _get_property_list() -> Array[Dictionary]:
	var props = []
	props.append({name = "history_dic", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	props.append({name = "complaint_dic", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	props.append({name = "diagnosis_dic", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	props.append({name = "lab_dic", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	props.append({name = "interaction_dic", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	return props

func _get(_name: StringName) -> Variant:
	match _name:
		"history_dic": return _get_history_dic()
		"complaint_dic": return _get_complaint_dic()
		"diagnosis_dic": return _get_diagnosis_dic()
		"lab_dic": return _get_lab_dic()
		"interaction_dic": return _get_interaction_dic()
		_: return null

func _set(_name: StringName, _value: Variant) -> bool:
	return false  # Read-only properties

func _on_button_button_down() -> void:
	"""Handler for Done button in clinical panel"""
	hide()
