extends RefCounted
## Assertion helper for the headless test scripts.

var failures: int = 0


func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS  ", message)
	else:
		failures += 1
		push_error("FAIL  " + message)


func check_equal(actual: float, expected: float, message: String) -> void:
	check(is_equal_approx(actual, expected), "%s (expected %s, got %s)" % [message, expected, actual])


## Prints the summary and quits the tree with the exit code the runner reads.
func report(tree: SceneTree) -> void:
	if failures == 0:
		print("OK  ", tree.get_script().resource_path)
		tree.quit(0)
	else:
		print("FAILED  ", failures, " check(s)")
		tree.quit(1)
