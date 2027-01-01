class_name TouchPad
extends Control
## On-screen thumb controls for a phone, a tablet or a mobile browser: a floating stick and round
## buttons. The left mouse button works as a finger, so they can be tried on a computer.
##
##   var pad := TouchPad.new()
##   add_child(pad)                      # fills its parent; put it above the game, at the origin
##   pad.layout_pad(["A", "B"])          # stick on the left, buttons on the right
##
##   # once a frame, in _process or _physics_process:
##   velocity = pad.stick.vector() * SPEED
##   if pad.button("A").just_pressed: jump()
##   pad.next_frame()                    # after the game has read it
##
## The rules it keeps:
##
## * Every finger is its own. Each touch is followed by its index. The stick belongs to one finger,
##   a button to whichever fingers press it, and only a finger's own release lets go.
## * A finger first seen already moving is a press: it landed between two frames and slid.
## * A finger that vanishes is let go. The system can take a touch away without reporting a release,
##   and a stick that keeps leaning is worse than a lost press. So everything is released when the app
##   loses focus or is paused, and when this node is paused, hidden or removed; and a new press with
##   an index that is still held ends the old touch first.
## * A quick tap is latched: see TouchPadButton.
## * One thumb between two buttons presses both (allow_chords). A thumb that rocks from one button
##   to the next lets go of the first. With chords off, the nearest button takes the touch and keeps
##   it while the thumb slides, and the slide can be read from its drag().
## * A touch in `exclude` or in the hud_top band never starts the stick, so a pause button in the
##   corner does not also grab it. Touches on no control are reported by `tapped`.
## * layout_pad() sizes the controls in centimetres, keeps them inside the safe area and off the
##   bottom edge, and shrinks them on a screen that is too short, rather than cut a button off.
## * It is transparent to the mouse, so other Controls under it keep working.

## A button went down, came up. `released` is also sent when release_all() lets go of it.
signal pressed(id: String)
signal released(id: String)
## A touch landed on no control, at a position in this control's coordinates.
signal tapped(at: Vector2)
## A locked stick was pushed. Sent once per touch: a chance to buzz, or to show why it is locked.
signal locked_push

enum Show {
	AUTO,     ## On a touch device, or from the first real touch on any other.
	ALWAYS,
	NEVER,
}

## The finger index the left mouse button is given.
const MOUSE_FINGER := 1000

## null until add_stick() or layout_pad().
var stick: TouchPadStick = null
var buttons: Array[TouchPadButton] = []

var show_mode := Show.AUTO:
	set(v):
		show_mode = v
		if not shown():
			release_all()
var allow_chords := true
## With chords on, a thumb presses every button within this many of its radii.
var chord_scale := 1.18
## Rects, in this control's coordinates, where a touch never starts the stick.
var exclude: Array[Rect2] = []
## The top fraction of this control where a touch never starts the stick.
var hud_top := 0.0
## The left mouse button is a finger.
var emulate_mouse := true
## Touch events that a control takes are marked as handled.
var consume_owned := true
## False: nothing is drawn. Read the state and draw the controls yourself.
var draw_controls := true:
	set(v):
		draw_controls = v
		_redraw_if_changed()
var opacity := 1.0
## False: no input is read. Pass each event to handle() yourself. See logic().
var read_input := true

## What layout_pad's sizes are measured in: a func(n: float) -> float that turns n units into this
## control's units. Unset, they are centimetres.
var layout_unit := Callable()
## Swap the stick and buttons in layout_pad(), reflecting them inside the safe area.
var mirrored := false:
	set(v):
		if mirrored == v:
			return
		mirrored = v
		if _laid and is_inside_tree():
			release_all()
			_place()
## The space between two buttons, in layout units. Negative: 0.35 of a button's radius.
var button_gap := -1.0
## How far the idle stick's ring sits from its side and the bottom limits, in layout units.
var stick_margin := Vector2(0.9, 0.5)
## Space layout_pad leaves free under the top of the safe area, in this control's units: a health
## bar, a pause button. It gives way before a button is made smaller than min_button.
var top_clear := 0.0
## The diameter, in layout units, below which buttons are not shrunk to preserve top_clear.
var min_button := 1.2
## How much the last layout shrank the buttons. 1: they are the size asked for.
var fit_scale := 1.0

var _fingers := {}              # index -> "stick", "button" or "tap" (on no control)
var _seen_touch := false
var _lock_told := false
var _stick_actions := {}
var _action_down := {}           # a button's action -> [process frame, physics frame] of its press
var _late: Array[String] = []    # actions whose button is up, kept down until the game has looked
var _action_strength := {}

var _laid := false              # layout_pad() has been called
var _ids: Array[String] = []
var _button_size := 1.15
var _stick_size := 1.8
var _laid_safe := Rect2()
var _frame := 0

# The parts have public fields, so games can change their appearance without
# sending input. Remember what we actually drew, without allocating each idle frame.
var _drawn := false
var _drawn_opacity := 0.0
var _drawn_stick := {}
var _drawn_buttons: Array[Dictionary] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_seen_touch = _seen_touch or TouchPadScreen.touch_first()
	if _laid:
		_place()


## The fingers, stick and buttons with no input reading and no drawing, for a game that does both
## in one place of its own. Pass events to handle(), read the state, call apply_actions() if you
## bound any, then next_frame(). It does not need to be in the tree.
static func logic() -> TouchPad:
	var t := TouchPad.new()
	t.read_input = false
	t.draw_controls = false
	t.emulate_mouse = false
	t.show_mode = Show.ALWAYS
	return t


## Whether this is a touch device, or a real touch has been seen, whatever show_mode says. For
## wording: "Tap to start" or "Press Enter".
func touch_seen() -> bool:
	return _seen_touch


## Whether the controls are on screen and take touches.
func shown() -> bool:
	if is_inside_tree() and not is_visible_in_tree():
		return false
	return show_mode == Show.ALWAYS or (show_mode == Show.AUTO and _seen_touch)


# Building

func add_stick() -> TouchPadStick:
	stick = TouchPadStick.new()
	return stick


func add_button(id: String, label := "", color := Color.WHITE) -> TouchPadButton:
	var b := TouchPadButton.new(id, label, color)
	b.hold_cancelled.connect(_tell_released)
	buttons.append(b)
	return b


## The button with this id, or null.
func button(id: String) -> TouchPadButton:
	for b in buttons:
		if b.id == id:
			return b
	return null


## Lets go of a button and takes it away.
func remove_button(id: String) -> void:
	var b := button(id)
	if b == null:
		return
	buttons.erase(b)
	b.hold_cancelled.disconnect(_tell_released)
	if b.pressed:
		b.reset()
		_tell_released(b)
	_redraw_if_changed()


## A stick in the left half and the buttons in the right: a diamond for four (in the order left,
## bottom, top, right), an arc for fewer, and any beyond four in a row along the bottom. Sizes are
## diameters in centimetres, or in layout_unit's units. Set mirrored to swap sides.
##
## The layout is redone by itself when this control is resized or the safe area moves. Call it again
## to change the buttons (those of the last call that are not in `ids` are removed) or the sizes.
func layout_pad(ids: Array[String], colors: Array[Color] = [], button_size := 1.15, stick_size := 1.8) -> void:
	for id in _ids:
		if not ids.has(id):
			remove_button(id)
	_laid = true
	_ids = ids.duplicate()
	_button_size = button_size
	_stick_size = stick_size
	if stick == null:
		add_stick()
	for i in ids.size():
		var b := button(ids[i])
		if b == null:
			b = add_button(ids[i], ids[i], _palette(i))
		if i < colors.size():
			b.color = colors[i]
	if is_inside_tree():
		_place()


func _place() -> void:
	var vp := get_viewport()
	var n := _ids.size()
	var safe := _safe_rect()
	_laid_safe = safe
	var bottom := minf(safe.end.y, TouchPadScreen.thumb_bottom(vp))
	var middle := size.x * 0.5
	var mirror_x := safe.position.x + safe.end.x
	var left := maxf(safe.position.x, middle)
	var top := minf(safe.position.y + maxf(0.0, top_clear), bottom)

	# The buttons: the size asked for, or the biggest that fits under top_clear. If that is below
	# min_button, the biggest up to min_button that fits when top_clear is given up.
	var asked := _units(_button_size) * 0.5
	var least := minf(asked, _units(min_button) * 0.5)
	var r := _fit_radius(n, asked, safe.end.x, left, bottom, top)
	if r < least:
		r = minf(_fit_radius(n, asked, safe.end.x, left, bottom, safe.position.y), least)
	fit_scale = r / asked if asked > 0.0 else 1.0
	var gap := _gap(r)
	var spots := _spots(n, safe.end.x - r - gap, bottom - r - gap, r * 2.0 + gap)
	for i in n:
		var b := button(_ids[i])
		if b != null:
			b.radius = r
			b.center = spots[i]
			if mirrored:
				b.center.x = mirror_x - b.center.x

	# The stick: its ring shrinks the same way. It floats, so the ring only shows where to start.
	var inset := Vector2(_units(stick_margin.x), _units(stick_margin.y))
	var ring := _units(_stick_size) * 0.5
	var wide := (middle - safe.position.x - inset.x) * 0.5
	var fit := minf(ring, minf(wide, (bottom - inset.y - top) * 0.5))
	if fit < ring * 0.6:
		fit = minf(ring * 0.6, minf(wide, (bottom - inset.y - safe.position.y) * 0.5))
	stick.radius = maxf(1.0, fit)
	stick.dead_zone = maxf(stick.radius * 0.27, TouchPadScreen.mm(vp, 2.0))
	var band := safe.size.y * hud_top
	stick.zone = Rect2(safe.position.x, safe.position.y + band, middle - safe.position.x, bottom - safe.position.y - band)
	stick.clamp_rect = Rect2(safe.position, Vector2(middle, bottom) - safe.position)
	stick.home = Vector2(safe.position.x + stick.radius + inset.x, bottom - stick.radius - inset.y)
	if mirrored:
		stick.zone = _mirror_rect(stick.zone, mirror_x)
		stick.clamp_rect = _mirror_rect(stick.clamp_rect, mirror_x)
		stick.home.x = mirror_x - stick.home.x
	_redraw_if_changed()


static func _mirror_rect(rect: Rect2, mirror_x: float) -> Rect2:
	return Rect2(Vector2(mirror_x - rect.end.x, rect.position.y), rect.size)


func _safe_rect() -> Rect2:
	var whole := Rect2(Vector2.ZERO, size)
	var safe := TouchPadScreen.safe_area(get_viewport()).intersection(whole)
	return safe if safe.has_area() else whole


func _units(n: float) -> float:
	if layout_unit.is_valid():
		return float(layout_unit.call(n))
	return TouchPadScreen.cm(get_viewport(), n)


func _gap(r: float) -> float:
	return _units(button_gap) if button_gap >= 0.0 else r * 0.35


## The centres of n buttons, `step` apart, the rightmost at x = right and the lowest at y = low.
static func _spots(n: int, right: float, low: float, step: float) -> Array[Vector2]:
	var at := Vector2(right, low)
	var spots: Array[Vector2] = []
	match n:
		0:
			pass
		1:
			spots = [at + Vector2(-0.5, -0.5) * step]
		2:
			spots = [at + Vector2(-1.1, 0) * step, at + Vector2(0, -0.6) * step]
		3:
			spots = [at + Vector2(-1.6, 0) * step, at + Vector2(-0.6, -0.25) * step, at + Vector2(0, -1.2) * step]
		_:
			var c := at + Vector2(-0.85, -0.85) * step
			var arm := step * 0.85
			spots = [c + Vector2(-arm, 0), c + Vector2(0, arm), c + Vector2(0, -arm), c + Vector2(arm, 0)]
			for i in range(4, n):
				spots.append(at + Vector2(-i, 0) * step)
	return spots


## The biggest radius up to `asked` at which n buttons stay right of `left` and below `top`.
func _fit_radius(n: int, asked: float, right: float, left: float, bottom: float, top: float) -> float:
	var fits := func(r: float) -> bool:
		var g := _gap(r)
		for p in _spots(n, right - r - g, bottom - r - g, r * 2.0 + g):
			if p.x - r < left - 0.01 or p.y - r < top - 0.01:
				return false
		return true
	if fits.call(asked):
		return asked
	var lo := 0.0
	var hi := asked
	for i in 24:
		var mid := (lo + hi) * 0.5
		if fits.call(mid):
			lo = mid
		else:
			hi = mid
	return lo


static func _palette(i: int) -> Color:
	var cols: Array[Color] = [Color("e85a3a"), Color("3a9ae8"), Color("e8b03a"), Color("9a4ae8"), Color("3ae88a"), Color("e83a9a")]
	return cols[i % cols.size()]


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			if _laid and is_inside_tree():
				_place()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, \
		NOTIFICATION_PAUSED, NOTIFICATION_EXIT_TREE:
			release_all()
		NOTIFICATION_VISIBILITY_CHANGED:
			if is_inside_tree() and not is_visible_in_tree():
				release_all()


## Press InputMap actions from the controls, so that the game reads touch, keys and pads one way:
##   {"A": "jump", "stick": {"left": "move_left", "right": "move_right", "up": "move_up", "down": "move_down"}}
## The stick's actions get its analog strength. Call it after the buttons exist; an id with no
## button gets a warning, and the others are still bound. Lets go of everything first.
func bind_actions(map: Dictionary) -> void:
	release_all()
	for k: String in map:
		if k == "stick":
			_stick_actions = map[k]
			continue
		var b := button(k)
		if b == null:
			push_warning("TouchPad.bind_actions(): no button has the id \"%s\"" % k)
			continue
		b.action = str(map[k])


# Input

func _input(event: InputEvent) -> void:
	if read_input and handle(make_input_local(event)) and consume_owned and is_inside_tree():
		get_viewport().set_input_as_handled()


## Takes one event, in this control's coordinates. True when it belonged to a control.
func handle(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_seen_touch = true
		return _down(event.index, event.position) if event.pressed else _up(event.index)
	if event is InputEventScreenDrag:
		if not _fingers.has(event.index):
			return _down(event.index, event.position)       # first seen already moving: a press
		return _move(event.index, event.position)
	# The mouse. Not when the event was made from a touch, nor when Godot is making a touch from the
	# mouse: the same press must not arrive as two fingers.
	if not event is InputEventMouse or not emulate_mouse or event.device == InputEvent.DEVICE_ID_EMULATION \
			or Input.is_emulating_touch_from_mouse():
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			return _up(MOUSE_FINGER)
		return _down(MOUSE_FINGER, event.position) if shown() else false
	if event is InputEventMouseMotion and _fingers.has(MOUSE_FINGER):
		return _move(MOUSE_FINGER, event.position)
	return false


func _down(index: int, p: Vector2) -> bool:
	if _fingers.has(index):
		_up(index)                                          # its release was lost
	if shown():
		var hit := _buttons_at(p)
		if not hit.is_empty():
			_fingers[index] = "button"
			_set_held(index, p, hit)
			return true
		if stick != null and not stick.active() and stick.takes(p) and not _excluded(p):
			_fingers[index] = "stick"
			_lock_told = false
			stick.begin(index, p)
			_redraw_if_changed()
			return true
	_fingers[index] = "tap"
	tapped.emit(p)
	return false


func _move(index: int, p: Vector2) -> bool:
	match _fingers[index]:
		"stick":
			stick.move(p)
			if stick.locked and not _lock_told and stick.raw().length() > stick.dead_zone:
				_lock_told = true
				locked_push.emit()
		"button":
			if allow_chords:
				_set_held(index, p, _buttons_at(p))
			for b in buttons:
				b.slide(index, p)
		_:
			return false
	_redraw_if_changed()
	return true


func _up(index: int) -> bool:
	var role: String = _fingers.get(index, "")
	_fingers.erase(index)
	match role:
		"stick":
			stick.end()
		"button":
			_set_held(index, Vector2.ZERO, [])
		_:
			return false
	_redraw_if_changed()
	return true


## Finger `index`, at `p`, holds exactly these buttons. All the state changes before any signal is
## sent, because a listener may pause the game, which releases everything.
func _set_held(index: int, p: Vector2, now: Array[TouchPadButton]) -> void:
	var went_down: Array[TouchPadButton] = []
	var came_up: Array[TouchPadButton] = []
	for b in buttons:
		if now.has(b):
			if not b.fingers.has(index) and b.down(index, p):
				went_down.append(b)
		elif b.up(index):
			came_up.append(b)
	_redraw_if_changed()
	for b in came_up:
		_tell_released(b)
	for b in went_down:
		if b.pressed:
			if b.action != "" and InputMap.has_action(b.action):
				Input.action_press(b.action)
				_action_down[b.action] = [Engine.get_process_frames(), Engine.get_physics_frames()]
			pressed.emit(b.id)


## A quick tap keeps its action down until the game has had a look at it, as held() does: until
## next_frame(), or, for a game that reads only its actions and never calls that, until a process and
## a physics frame have gone by.
func _tell_released(b: TouchPadButton) -> void:
	if b.action != "":
		if b.just_pressed and not _frame_passed(b.action):
			if not _late.has(b.action):
				_late.append(b.action)
		else:
			_let_go(b.action)
	released.emit(b.id)


func _let_go(action: String) -> void:
	_late.erase(action)
	if InputMap.has_action(action) \
			and not buttons.any(func(o: TouchPadButton) -> bool: return o.pressed and o.action == action):
		Input.action_release(action)


func _frame_passed(action: String) -> bool:
	var at: Array = _action_down.get(action, [-1, -1])
	return Engine.get_process_frames() > int(at[0]) and Engine.get_physics_frames() > int(at[1])


func _buttons_at(p: Vector2) -> Array[TouchPadButton]:
	var out: Array[TouchPadButton] = []
	if allow_chords:
		for b in buttons:
			if b.reaches(p, chord_scale):
				out.append(b)
		if not out.is_empty():
			return out
	var best: TouchPadButton = null
	for b in buttons:
		if b.reaches(p) and (best == null or b.distance(p) < best.distance(p)):
			best = b
	if best != null:
		out.append(best)
	return out


func _excluded(p: Vector2) -> bool:
	return p.y < size.y * hud_top or exclude.any(func(r: Rect2) -> bool: return r.has_point(p))


## Lets go of everything. The buttons' edges are cleared too, so an interrupted hold does not read
## as just_released; the `released` signal is sent.
func release_all() -> void:
	_fingers.clear()
	if stick != null:
		stick.end()
	var held: Array[TouchPadButton] = []
	for b in buttons:
		if b.pressed:
			held.append(b)
		b.reset()
	for b in held:
		_tell_released(b)
	for action: String in _late.duplicate():
		_let_go(action)
	apply_actions()
	_redraw_if_changed()


## How many fingers are on the stick and the buttons.
func finger_count() -> int:
	return _fingers.values().filter(func(role: String) -> bool: return role != "tap").size()


## Where the controls are, in viewport coordinates: each button's id, and "stick" for the zone that
## takes the stick. Empty when they are not shown. For a test that presses controls by name.
func control_rects() -> Dictionary:
	var out := {}
	if not shown():
		return out
	var to_view := get_global_transform_with_canvas() if is_inside_tree() else Transform2D()
	for b in buttons:
		out[b.id] = to_view * b.rect()
	if stick != null and stick.zone.has_area():
		out["stick"] = to_view * stick.zone
	return out


# Once a frame

func _process(_delta: float) -> void:
	apply_actions()
	for action: String in _late.duplicate():
		if _frame_passed(action):
			_let_go(action)
	# The safe area can move without a resize: a phone turned from one landscape to the other, a web
	# page's insets settling. So look again now and then.
	_frame += 1
	if _laid and _frame % 30 == 0 and not _safe_rect().is_equal_approx(_laid_safe):
		_place()
	_redraw_if_changed()


## Call this once a frame, after the game has read the controls: it clears the buttons' edges and
## latched taps, and lets go of the actions those taps pressed. Call it from _physics_process if that
## is where you read them.
func next_frame() -> void:
	for b in buttons:
		b.next_frame()
	for action: String in _late.duplicate():
		_let_go(action)


## Sends the stick's lean to its bound actions. Done every frame while this node is in the tree.
func apply_actions() -> void:
	if _stick_actions.is_empty():
		return
	var v := stick.vector() if stick != null else Vector2.ZERO
	_lean("left", -v.x)
	_lean("right", v.x)
	_lean("up", -v.y)
	_lean("down", v.y)


func _lean(way: String, strength: float) -> void:
	var action := str(_stick_actions.get(way, ""))
	if action == "" or not InputMap.has_action(action):
		return
	if strength > 0.0:
		Input.action_press(action, strength)
	elif _action_strength.get(action, 0.0) > 0.0:
		Input.action_release(action)                        # only what the stick itself pressed
	_action_strength[action] = maxf(0.0, strength)


# Drawing

func _redraw_if_changed() -> void:
	# Hidden CanvasItems don't get _draw() until Godot shows them again.
	if not is_visible_in_tree():
		return
	var drawing := draw_controls and shown()
	if drawing != _drawn or (drawing and _appearance_changed()):
		queue_redraw()


func _appearance_changed() -> bool:
	if opacity != _drawn_opacity or buttons.size() != _drawn_buttons.size():
		return true
	if (stick == null) != _drawn_stick.is_empty():
		return true
	if stick != null:
		var active := stick.active()
		var at := stick.centre if active else stick.home
		if active != _drawn_stick.active or at != _drawn_stick.at or (active and stick.knob() != _drawn_stick.knob) \
				or stick.radius != _drawn_stick.radius or stick.locked != _drawn_stick.locked:
			return true
	for i in buttons.size():
		var b := buttons[i]
		var last := _drawn_buttons[i]
		if b.center != last.center or b.radius != last.radius or b.pressed != last.pressed \
				or b.enabled != last.enabled or (b.enabled and b.color != last.color) \
				or b.icon != last.icon or (b.icon == null and b.label != last.label):
			return true
	return false


func _draw() -> void:
	_drawn = draw_controls and shown()
	if not _drawn:
		_drawn_stick.clear()
		_drawn_buttons.clear()
		return
	_drawn_opacity = opacity
	if stick != null:
		_drawn_stick.active = stick.active()
		_drawn_stick.at = stick.centre if _drawn_stick.active else stick.home
		_drawn_stick.knob = stick.knob()
		_drawn_stick.radius = stick.radius
		_drawn_stick.locked = stick.locked
		_draw_stick()
	else:
		_drawn_stick.clear()
	# Reuse the snapshots while a finger moves.
	if _drawn_buttons.size() != buttons.size():
		_drawn_buttons.resize(buttons.size())
	for i in buttons.size():
		var b := buttons[i]
		var last := _drawn_buttons[i]
		last.center = b.center
		last.radius = b.radius
		last.pressed = b.pressed
		last.enabled = b.enabled
		last.color = b.color
		last.icon = b.icon
		last.label = b.label
		_draw_button(b)


func _draw_stick() -> void:
	var ink := Color(0.6, 0.6, 0.6) if stick.locked else Color.WHITE
	if not stick.active():
		draw_arc(stick.home, stick.radius, 0.0, TAU, 48, Color(ink, 0.3 * opacity), 2.0, true)
		draw_circle(stick.home, stick.radius * 0.32, Color(ink, 0.18 * opacity), true, -1.0, true)
		return
	draw_circle(stick.centre, stick.radius, Color(ink, 0.10 * opacity), true, -1.0, true)
	draw_arc(stick.centre, stick.radius, 0.0, TAU, 48, Color(ink, 0.45 * opacity), 2.0, true)
	draw_circle(stick.knob(), stick.radius * 0.42, Color(ink, 0.55 * opacity), true, -1.0, true)
	if stick.locked:
		var s := stick.radius * 0.2
		var c := stick.knob()
		var dark := Color(0.2, 0.2, 0.2, 0.8 * opacity)
		draw_rect(Rect2(c + Vector2(-s, -s * 0.2), Vector2(s * 2.0, s * 1.4)), dark)
		draw_arc(c + Vector2(0, -s * 0.2), s * 0.65, PI, TAU, 12, dark, maxf(1.5, s * 0.3))


func _draw_button(b: TouchPadButton) -> void:
	var col := b.color if b.enabled else Color(0.5, 0.5, 0.5)
	draw_circle(b.center, b.radius, Color(col, (0.75 if b.pressed else 0.3) * opacity), true, -1.0, true)
	draw_arc(b.center, b.radius, 0.0, TAU, 48, Color(col.lightened(0.4), (0.95 if b.pressed else 0.6) * opacity), 2.5, true)
	if b.icon != null:
		var s := Vector2.ONE * b.radius * 1.1
		draw_texture_rect(b.icon, Rect2(b.center - s * 0.5, s), false, Color(1, 1, 1, 0.95 * opacity))
	elif b.label != "":
		var font := get_theme_default_font()
		var fs := maxi(1, int(b.radius * (0.8 if b.label.length() <= 1 else 0.5)))
		var w := font.get_string_size(b.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := b.center + Vector2(-w * 0.5, (font.get_ascent(fs) - font.get_descent(fs)) * 0.5)
		draw_string_outline(font, at, b.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.6 * opacity))
		draw_string(font, at, b.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95 * opacity))
