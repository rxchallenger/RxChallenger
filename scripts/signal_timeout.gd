class_name SignalTimeout
extends RefCounted

## Waits for a signal without risking a permanent block.
##
## The SilentWolf plugin only emits its `sw_*_complete` signals when the
## backend answered with a well formed response.  A request that fails, is
## answered with an error, or never reaches the server emits nothing at all,
## so a plain `await` on those signals blocks the caller forever.  On a phone
## that means the case screen can stay stuck while the game waits for a
## leaderboard answer that is never going to arrive.
##
## `wait()` gives up after `seconds` and returns `null` in that case, so the
## caller always makes progress.

## Default number of seconds a backend call is allowed to take.
const DEFAULT_TIMEOUT := 10.0


## Waits for `signal_ref` and returns the value it was emitted with.
##
## `start` is called right after the listener is attached, so the request that
## produces the signal cannot complete before this wait is listening.
## Returns `null` when the signal does not arrive within `seconds`.
static func wait(
	signal_ref: Signal,
	seconds: float = DEFAULT_TIMEOUT,
	start: Callable = Callable()
) -> Variant:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or signal_ref.is_null():
		return null
	var state := {"done": false, "value": null}
	var listener := func(value = null) -> void:
		state["done"] = true
		state["value"] = value
	if signal_ref.connect(listener, CONNECT_ONE_SHOT) != OK:
		return null
	if start.is_valid():
		start.call()
	var timer := tree.create_timer(seconds)
	while not state["done"] and timer.time_left > 0.0:
		await tree.process_frame
	if not state["done"]:
		# The signal never arrived: detach so a late answer cannot wake this
		# wait up again later on.
		if signal_ref.is_connected(listener):
			signal_ref.disconnect(listener)
		return null
	return state["value"]
