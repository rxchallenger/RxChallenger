extends Control

# JSON data cache
var _drug_data_cache : Dictionary = {}

func _enter_tree() -> void:
	hide()

func _load_drug_data(dict_name: String) -> Dictionary:
	"""Load drug data from JSON resource"""
	if _drug_data_cache.has(dict_name):
		return _drug_data_cache[dict_name]

	var json_path = "res://resources/drugs/%s.json" % dict_name
	if ResourceLoader.exists(json_path):
		var json_resource = ResourceLoader.load(json_path)
		if json_resource:
			# JSON resource has .data property containing parsed dictionary
			_drug_data_cache[dict_name] = json_resource.data
			return json_resource.data

	# Return empty dict if not found
	return {}

# Backward compatibility: provide dictionary-like access to drug data
func _get_generic_dictionary() -> Dictionary:
	return _load_drug_data("generic_names")

func _get_drugdata_dictionary() -> Dictionary:
	return _load_drug_data("drug_data")

func _get_alternatives_dictionary() -> Dictionary:
	return _load_drug_data("alternatives")

# Expose as properties for backward compatibility
func _get_property_list() -> Array[Dictionary]:
	var props = []
	props.append({name = "generic_dictionary", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	props.append({name = "drugdata_dictionary", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	props.append({name = "alternatives_dictionary", type = TYPE_DICTIONARY, usage = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR})
	return props

func _get(_name: StringName) -> Variant:
	match _name:
		"generic_dictionary": return _get_generic_dictionary()
		"drugdata_dictionary": return _get_drugdata_dictionary()
		"alternatives_dictionary": return _get_alternatives_dictionary()
		_: return null

func _set(_name: StringName, _value: Variant) -> bool:
	return false  # Read-only properties
