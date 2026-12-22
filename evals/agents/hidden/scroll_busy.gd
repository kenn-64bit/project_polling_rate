extends SceneTree
## Hidden acceptance test: ScrollTransition never sticks busy.

var _ok: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var st: Node = root.get_node("ScrollTransition")
	st.call("go", "res://no/such/scene.tscn", "x")
	await create_timer(0.3).timeout
	if bool(st.get("busy")):
		push_error("FAILED: a missing scene left busy = true")
		_ok = false
	st.call("play", "A", func() -> void: pass)
	await create_timer(0.2).timeout
	st.call("cancel")
	await process_frame
	if bool(st.get("busy")) or st.visible:
		push_error("FAILED: cancel() did not release the transition")
		_ok = false
	st.call("play", "B", func() -> void: pass)
	var start: int = Time.get_ticks_msec()
	while bool(st.get("busy")) and Time.get_ticks_msec() - start < 8000:
		await process_frame
	if bool(st.get("busy")):
		push_error("FAILED: a normal transition never finished")
		_ok = false
	print("[hidden scroll_busy] %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
