extends "res://tests/test_case.gd"
## TouchPad's fingers: synthetic touches, drags and clicks go in, and the stick, buttons, signals
## and InputMap actions are read back.

const A := Vector2(500, 300)        # where the buttons are
const B := Vector2(560, 290)
const STICK := Vector2(100, 250)    # a place in the stick's zone

var pad: TouchPad
var log: Array[String] = []


func run() -> void:
	for a in ["t_jump", "t_left", "t_right", "t_up", "t_down"]:
		InputMap.add_action(a)
	_fingers()
	_chords()
	_lost()
	await _interrupted()
	_bands()
	_mouse()
	_disable_button()
	await _actions()
	await _routing()
	await _redraw()
	await _logic()
	for a in ["t_jump", "t_left", "t_right", "t_up", "t_down"]:
		InputMap.erase_action(a)
	finished = true


## A pad 640 x 360 with the stick in the left half and buttons A and B close together on the right.
func _fresh() -> void:
	if pad != null:
		pad.free()
	pad = _make()
	tree.root.add_child(pad)
	pad.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pad.size = Vector2(640, 360)


func _make() -> TouchPad:
	var p := TouchPad.new()
	p.show_mode = TouchPad.Show.ALWAYS
	var s := p.add_stick()
	s.radius = 40
	s.zone = Rect2(0, 0, 320, 360)
	for at: Array in [["A", A], ["B", B]]:
		var b := p.add_button(at[0])
		b.center = at[1]
		b.radius = 30
	log.clear()
	p.pressed.connect(func(id: String) -> void: log.append("+" + id))
	p.released.connect(func(id: String) -> void: log.append("-" + id))
	p.tapped.connect(func(_at: Vector2) -> void: log.append("tap"))
	p.locked_push.connect(func() -> void: log.append("locked"))
	return p


func _fingers() -> void:
	section("every finger is its own")
	_fresh()
	check(pad.handle(touch(0, STICK, true)), "a touch on the stick is taken")
	pad.handle(drag(0, STICK + Vector2(60, 0)))
	check(pad.handle(touch(1, A, true)), "a second finger presses a button")
	check(pad.stick.active() and pad.button("A").pressed, "both are held at once")
	eq(pad.stick.direction8(), Vector2i(1, 0), "the stick reads right")
	eq(pad.finger_count(), 2, "two fingers")
	pad.handle(drag(0, STICK + Vector2(0, 60)))
	eq(pad.stick.direction8(), Vector2i(0, 1), "it still moves while the button is held")
	pad.handle(touch(1, A, false))
	check(not pad.button("A").pressed and pad.stick.active(), "lifting one thumb leaves the other's control alone")
	pad.handle(touch(2, STICK, true))
	eq(pad.stick.finger, 0, "a second finger in the zone does not take the stick over")
	pad.handle(touch(2, STICK, false))
	check(pad.stick.active(), "...nor let it go")
	pad.handle(touch(0, STICK, false))
	check(not pad.stick.active(), "its own finger does")
	eq(pad.finger_count(), 0, "no fingers")

	section("a finger first seen moving")
	check(pad.handle(drag(4, STICK)) and pad.stick.active(), "takes the stick")
	check(pad.handle(drag(5, A)) and pad.button("A").pressed, "presses a button")
	pad.release_all()

	section("a tap between two frames")
	pad.next_frame()
	pad.handle(touch(1, A, true))
	pad.handle(touch(1, A, false))
	check(pad.button("A").held() and pad.button("A").just_pressed, "is still there when the game looks")
	pad.next_frame()
	check(not pad.button("A").held() and not pad.button("A").just_pressed, "and only once")

	section("a locked stick")
	pad.stick.locked = true
	log.clear()
	pad.handle(touch(0, STICK, true))
	for x in [30, 60, 90]:
		pad.handle(drag(0, STICK + Vector2(x, 0)))
	eq(log, ["locked"] as Array[String], "says so once per touch")
	eq(pad.stick.vector(), Vector2.ZERO, "and reads zero")


func _chords() -> void:
	section("chords")
	_fresh()
	var between := (A + B) * 0.5
	pad.handle(touch(2, between, true))
	check(pad.button("A").pressed and pad.button("B").pressed, "one thumb between two buttons presses both")
	pad.handle(drag(2, B + Vector2(10, 0)))
	check(not pad.button("A").pressed and pad.button("B").pressed, "rocking onto one lets go of the other")
	pad.handle(touch(2, B, false))
	eq(log, ["+A", "+B", "-A", "-B"] as Array[String], "each press and release is told once")

	section("chords off")
	pad.allow_chords = false
	pad.handle(touch(3, between + Vector2(8, 0), true))
	check(pad.button("B").pressed and not pad.button("A").pressed, "the nearest takes it")
	pad.handle(drag(3, A))
	check(pad.button("B").pressed and not pad.button("A").pressed, "and keeps it while the thumb slides")
	eq(pad.button("B").drag(), A - (between + Vector2(8, 0)), "the slide is its drag()")
	pad.handle(touch(3, A, false))

	section("a listener that lets go of everything in the middle of a chord")
	_fresh()
	pad.pressed.connect(func(_id: String) -> void: pad.release_all())
	pad.handle(touch(2, between, true))
	check(not pad.button("A").pressed and not pad.button("B").pressed, "leaves no button stuck")


func _lost() -> void:
	section("a release that never came")
	_fresh()
	pad.handle(touch(0, STICK, true))
	pad.handle(drag(0, STICK + Vector2(60, 0)))
	pad.handle(touch(0, A, true))
	check(not pad.stick.active(), "the same index pressed again: the stick is let go")
	check(pad.button("A").pressed, "and the new press lands where it is")
	pad.handle(touch(0, A, true))
	eq(log, ["+A", "-A", "+A"] as Array[String], "on the same button, it is a release and a press")
	pad.handle(touch(0, A, false))
	check(not pad.button("A").pressed, "one release is then enough")
	check(not pad.handle(touch(9, A, false)), "a release nobody pressed is not taken")

	section("release_all")
	pad.handle(touch(0, STICK, true))
	pad.handle(touch(1, A, true))
	log.clear()
	pad.release_all()
	check(not pad.stick.active() and not pad.button("A").held() and pad.finger_count() == 0, "nothing is held")
	check(not pad.button("A").just_released, "with no edge to mistake for a player's release")
	eq(log, ["-A"] as Array[String], "but the signal is sent")
	check(not pad.handle(touch(1, A, false)), "the real release, coming late, does nothing")


func _interrupted() -> void:
	section("interruptions let go of everything")
	var ways := {
		"the app loses focus": func() -> void: pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT),
		"the window loses focus": func() -> void: pad.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT),
		"the app is paused": func() -> void: pad.notification(Node.NOTIFICATION_APPLICATION_PAUSED),
		"the scene tree is paused": func() -> void: tree.paused = true,
		"the pad is hidden": func() -> void: pad.hide(),
		"show_mode becomes NEVER": func() -> void: pad.show_mode = TouchPad.Show.NEVER,
		"the pad leaves the tree": func() -> void: tree.root.remove_child(pad),
	}
	for way: String in ways:
		_fresh()
		pad.bind_actions({"A": "t_jump", "stick": {"right": "t_right"}})
		pad.handle(touch(0, STICK, true))
		pad.handle(drag(0, STICK + Vector2(60, 0)))
		pad.handle(touch(1, A, true))
		await frames(1)
		check(Input.is_action_pressed("t_jump") and Input.is_action_pressed("t_right"), "before: held")
		(ways[way] as Callable).call()
		check(not pad.stick.active() and not pad.button("A").pressed, way)
		check(not Input.is_action_pressed("t_jump") and not Input.is_action_pressed("t_right"), "%s: its actions too" % way)
		tree.paused = false


func _bands() -> void:
	section("where the stick does not start")
	_fresh()
	pad.hud_top = 0.25
	pad.exclude.append(Rect2(0, 300, 60, 60))
	check(not pad.handle(touch(5, Vector2(100, 40), true)) and not pad.stick.active(), "in the hud_top band")
	check(not pad.handle(touch(6, Vector2(20, 330), true)) and not pad.stick.active(), "in an excluded rect")
	eq(log, ["tap", "tap"] as Array[String], "both are told as taps")
	pad.handle(drag(5, STICK))
	check(not pad.stick.active(), "and do not become the stick by sliding")
	eq(pad.finger_count(), 0, "they are not counted as fingers on a control")
	pad.handle(touch(7, STICK, true))
	check(pad.stick.active(), "another finger still takes it")

	section("shown or not")
	_fresh()
	pad.show_mode = TouchPad.Show.NEVER
	check(not pad.handle(touch(0, A, true)) and not pad.button("A").pressed, "never: a button takes nothing")
	for x in 5:
		pad.handle(drag(0, A + Vector2(x, 0)))
	eq(log, ["tap"] as Array[String], "one touch is one tap, however far it slides")
	eq(pad.control_rects(), {}, "and no control has a place")
	_fresh()
	pad.hide()
	check(not pad.handle(touch(0, A, true)), "a hidden pad takes nothing")
	pad.free()
	pad = TouchPad.new()
	tree.root.add_child(pad)
	check(not pad.shown() and not pad.touch_seen(), "auto: hidden on a computer")
	pad.handle(touch(0, A, true))
	check(pad.shown() and pad.touch_seen(), "...until a real touch")


func _mouse() -> void:
	section("the mouse as a finger")
	_fresh()
	check(pad.handle(click(A, true)) and pad.button("A").pressed, "the left button presses")
	pad.handle(click(A, false))
	check(not pad.button("A").pressed, "and lets go")
	pad.handle(click(STICK, true))
	var m := InputEventMouseMotion.new()
	m.position = STICK - Vector2(60, 0)
	pad.handle(m)
	eq(pad.stick.direction8(), Vector2i(-1, 0), "moving it leans the stick")
	pad.handle(click(STICK, false))
	var e := click(A, true)
	e.device = InputEvent.DEVICE_ID_EMULATION
	check(not pad.handle(e) and not pad.button("A").pressed, "a click Godot made from a touch is ignored")
	Input.emulate_touch_from_mouse = true
	check(not pad.handle(click(A, true)) and not pad.button("A").pressed,
			"so is the mouse while Godot makes touches from it: the touch will come")
	Input.emulate_touch_from_mouse = false
	pad.emulate_mouse = false
	check(not pad.handle(click(A, true)), "emulate_mouse off")


func _disable_button() -> void:
	section("disabling a held button")
	_fresh()
	pad.bind_actions({"A": "t_jump", "B": "t_jump"})
	var a := pad.button("A")
	pad.handle(touch(1, A, true))
	pad.handle(touch(2, A, true))
	check(a.pressed and Input.is_action_pressed("t_jump"), "both thumbs hold A")
	a.enabled = false
	check(not a.held() and a.fingers.is_empty(), "disabling A clears its hold and latch")
	check(not Input.is_action_pressed("t_jump"), "the action comes up immediately")
	eq(log, ["+A", "-A"] as Array[String], "A comes up once")
	a.enabled = false
	pad.handle(touch(1, A, false))
	pad.handle(touch(2, A, false))
	eq(log, ["+A", "-A"] as Array[String], "lifting the fingers sends nothing more")

	a.enabled = true
	pad.handle(touch(3, A, true))
	pad.handle(touch(4, B, true))
	pad.next_frame()
	a.enabled = false
	check(Input.is_action_pressed("t_jump"), "B still holds the shared action")
	pad.handle(touch(4, B, false))
	check(not Input.is_action_pressed("t_jump"), "the last enabled button lets it go")
	pad.handle(touch(3, A, false))
	eq(log, ["+A", "-A", "+A", "+B", "-A", "-B"] as Array[String], "A can be used again")
	pad.remove_button("A")
	log.clear()
	a.enabled = true
	a.down(5, A)
	a.enabled = false
	check(log.is_empty(), "a removed button no longer tells the pad")


func _actions() -> void:
	section("InputMap actions")
	_fresh()
	pad.bind_actions({"A": "t_jump", "B": "t_jump", "nobody": "t_up",
			"stick": {"left": "t_left", "right": "t_right", "up": "t_up", "down": "t_down"}})
	pad.handle(touch(1, A, true))
	check(Input.is_action_pressed("t_jump"), "a button presses its action")
	pad.handle(touch(2, B + Vector2(10, 0), true))
	pad.next_frame()
	pad.handle(touch(1, A, false))
	check(Input.is_action_pressed("t_jump"), "held while another button with the same action is")
	pad.handle(touch(2, B, false))
	check(not Input.is_action_pressed("t_jump"), "then released")
	pad.handle(touch(0, STICK, true))
	pad.handle(drag(0, STICK - Vector2(26, 0)))
	await frames(1)
	near(Input.get_action_strength("t_left"), pad.stick.strength(), "the stick gives its action its strength")
	check(pad.stick.strength() > 0.3 and pad.stick.strength() < 0.7, "...a half lean here")
	eq(Input.get_action_strength("t_right"), 0.0, "and the opposite one nothing")
	pad.handle(touch(0, STICK, false))
	await frames(1)
	check(not Input.is_action_pressed("t_left"), "and lets it go")
	Input.action_press("t_left")
	await frames(1)
	check(Input.is_action_pressed("t_left"), "an idle stick leaves a key's press alone")
	Input.action_release("t_left")

	section("a tap between two frames, through an action")
	_fresh()
	pad.bind_actions({"A": "t_jump", "B": "t_jump"})
	log.clear()
	pad.handle(touch(1, A, true))
	pad.handle(touch(1, A, false))
	check(Input.is_action_pressed("t_jump"), "the action is still down when the game looks")
	eq(log, ["+A", "-A"] as Array[String], "the signals did not wait")
	pad.next_frame()
	check(not Input.is_action_pressed("t_jump"), "and up after next_frame()")
	pad.handle(touch(1, A, true))
	pad.handle(touch(1, A, false))
	pad.handle(touch(2, B, true))
	pad.next_frame()
	check(Input.is_action_pressed("t_jump"), "not let go while another button holds it")
	pad.handle(touch(2, B, false))
	check(not Input.is_action_pressed("t_jump"), "a hold the game has seen ends at once")
	pad.next_frame()
	pad.handle(touch(1, A, true))
	pad.handle(touch(1, A, false))
	pad.release_all()
	check(not Input.is_action_pressed("t_jump"), "release_all() does not wait")
	Input.action_press("t_jump")
	pad.next_frame()
	check(Input.is_action_pressed("t_jump"), "and leaves nothing behind to let go of a key's press")
	Input.action_release("t_jump")
	pad.handle(touch(1, A, true))
	pad.handle(touch(1, A, false))
	await frames(4)
	check(not Input.is_action_pressed("t_jump"), "a game that never calls next_frame() is not left with it down")
	pad.handle(touch(1, A, true))
	await frames(4)
	pad.handle(touch(1, A, false))
	check(not Input.is_action_pressed("t_jump"), "nor does its longer hold end late")
	pad.next_frame()

	section("binding an id that has no button")
	_fresh()
	pad.bind_actions({"Jmup": "t_up", "A": "t_jump"})        # warns about Jmup
	pad.handle(touch(1, A, true))
	check(Input.is_action_pressed("t_jump"), "the known id after it is still bound")
	check(not Input.is_action_pressed("t_up"), "the unknown one presses nothing")
	pad.next_frame()
	pad.handle(touch(1, A, false))
	check(not Input.is_action_pressed("t_jump"), "and the known one lets go")


func _routing() -> void:
	section("through the viewport")
	_fresh()
	pad.position = Vector2(50, 20)
	var seen: Array[InputEvent] = []
	var under := _Listener.new()
	under.seen = seen
	tree.root.add_child(under)
	tree.root.push_input(touch(0, A + pad.position, true), true)
	check(pad.button("A").pressed, "a touch reaches the pad in the pad's own coordinates")
	eq(seen.size(), 0, "and goes no further")
	tree.root.push_input(touch(1, Vector2(620, 60), true), true)
	eq(seen.size(), 1, "a touch on no control goes on to the game")
	eq(pad.control_rects().get("A"), Rect2(A + pad.position - Vector2(30, 30), Vector2(60, 60)), "control_rects: where A is")
	check(pad.control_rects().has("stick"), "...and the stick's zone")
	under.queue_free()
	await frames(1)


func _redraw() -> void:
	section("the pad redraws only when its appearance changes")
	_fresh()
	var draws := [0]
	pad.draw.connect(func() -> void: draws[0] += 1)
	await frames(2)
	check(draws[0] > 0, "the pad drew once it entered the tree")
	draws[0] = 0
	await frames(5)
	eq(draws[0], 0, "no redraws while idle")

	var b := pad.buttons[0]
	var changes := {
		"opacity": func() -> void: pad.opacity = 0.5,
		"stick lock": func() -> void: pad.stick.locked = true,
		"button label": func() -> void: b.label = "new",
		"button color": func() -> void: b.color = Color.CORAL,
		"button disabled": func() -> void: b.enabled = false,
		"hide": func() -> void: pad.show_mode = TouchPad.Show.NEVER,
		"show": func() -> void: pad.show_mode = TouchPad.Show.ALWAYS,
	}
	for change: String in changes:
		draws[0] = 0
		(changes[change] as Callable).call()
		await frames(2)
		eq(draws[0], 1, change + " redraws once")


func _logic() -> void:
	section("logic(): no input reading, no drawing")
	pad.free()
	pad = TouchPad.logic()
	var b := pad.add_button("A")
	b.center = A
	check(pad.handle(touch(0, A, true)) and b.pressed, "works outside the tree")
	pad.handle(touch(0, A, false))
	tree.root.add_child(pad)
	tree.root.push_input(touch(0, A, true), true)
	check(not b.pressed and not pad.draw_controls, "in the tree, it leaves the events and the drawing to the game")
	await frames(1)
	pad.free()
	pad = null


class _Listener extends Node:
	var seen: Array[InputEvent]
	func _unhandled_input(event: InputEvent) -> void:
		seen.append(event)
