extends Node

func _ready():
	print("=== FIX EXPORT BINDINGS STARTED ===")
	fix_all_cases()
	get_tree().quit()

func fix_all_cases() -> void:
	var total_cases = 160
	var fixed = 0
	var failed = 0

	for i in range(1, total_cases + 1):
		var case_path = "res://case_select/cases/%d.tscn" % i
		if fix_case_scene(case_path, i):
			fixed += 1
			print("Case %d: FIXED" % i)
		else:
			failed += 1
			print("Case %d: FAILED" % i)

	print("\n=== SUMMARY ===")
	print("Total: %d, Fixed: %d, Failed: %d" % [total_cases, fixed, failed])
	get_tree().quit()

func fix_case_scene(case_path: String, case_num: int) -> bool:
	if not ResourceLoader.exists(case_path):
		print("Case %d: Scene file does not exist" % case_num)
		return false

	# Load the scene as text to modify the node_paths property on root node
	var file = FileAccess.open(case_path, FileAccess.READ)
	if not file:
		print("Case %d: Failed to open file for reading" % case_num)
		return false

	var content = file.get_as_text()
	file.close()

	# Find the root node line with node_paths
	# Format: [node name="N" type="Control" unique_id=... node_paths=PackedStringArray("TipPanel", "LineEdit_Node", "Clinical_Node")]
	var lines = content.split("\n")
	var modified = false

	for idx in range(lines.size()):
		var line = lines[idx]
		if line.begins_with("[node name=") and "type=\"Control\"" in line:
			# This is the root node - check if it has node_paths
			if "node_paths=" not in line:
				# Add node_paths before the closing ]
				if line.ends_with("]"):
					var new_line = line.substr(0, line.length() - 1) + ' node_paths=PackedStringArray("TipPanel", "LineEdit_Node", "Clinical_Node")]'
					lines[idx] = new_line
					modified = true
					print("Case %d: Added node_paths to root node" % case_num)
				else:
					print("Case %d: Unexpected root node format" % case_num)
					return false
			else:
				# Check if all three paths are present
				if "\"TipPanel\"" not in line or "\"LineEdit_Node\"" not in line or "\"Clinical_Node\"" not in line:
					# Replace the node_paths with correct ones using simple string replacement
					var start_pos = line.find("node_paths=")
					if start_pos != -1:
						var end_pos = line.find(")", start_pos)
						if end_pos != -1:
							var before = line.substr(0, start_pos)
							var after = line.substr(end_pos + 1)
							lines[idx] = before + 'node_paths=PackedStringArray("TipPanel", "LineEdit_Node", "Clinical_Node")' + after
							modified = true
							print("Case %d: Fixed node_paths on root node" % case_num)
			break

	if modified:
		var new_content = "\n".join(lines)
		var write_file = FileAccess.open(case_path, FileAccess.WRITE)
		if not write_file:
			print("Case %d: Failed to open file for writing" % case_num)
			return false
		write_file.store_string(new_content)
		write_file.close()
		return true
	else:
		print("Case %d: No changes needed" % case_num)
		return true