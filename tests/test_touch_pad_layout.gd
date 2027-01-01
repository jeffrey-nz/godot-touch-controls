extends "res://tests/test_case.gd"
## layout_pad() and TouchPadScreen on pretend phones: sizes in centimetres, the safe area, the space
## kept at the bottom, and shrinking to fit.

const IDS: Array[String] = ["A", "B", "X", "Y"]

var pad: TouchPad


func run() -> void:
	pad = TouchPad.new()
	pad.show_mode = TouchPad.Show.ALWAYS
	pad.layout_pad(IDS)
	check(pad.stick != null and pad.button("Y") != null, "the controls exist as soon as layout_pad is called")
	tree.root.add_child(pad)
	eq(pad.size, tree.root.get_visible_rect().size, "added to the tree, it fills the screen")
	check(pad.button("A").center != Vector2.ZERO, "and lays itself out")
	pad.set_anchors_preset(Control.PRESET_TOP_LEFT)

	_sizes()
	_counts()
	_short()
	await _moved()
	await _mirrored()
	_floor()

	TouchPadScreen.emulate({})
	TouchPadScreen.override_safe_area(Rect2())
	pad.free()
	finished = true


## A phone in landscape: `px` its screen in pixels, `dpi`, and its insets left, top, right, bottom in
## pixels, for a game made at 640 x 360 with the "expand" aspect.
func _phone(px: Vector2, dpi: float, ins := Vector4.ZERO, nav := 0.0) -> void:
	var k := minf(px.x / 640.0, px.y / 360.0)
	TouchPadScreen.emulate({"px_per_cm": dpi / 2.54, "device_scale": k, "view": px / k, "nav_px": nav})
	TouchPadScreen.override_safe_area(Rect2(ins.x, ins.y, px.x - ins.x - ins.z, px.y - ins.y - ins.w))
	pad.size = px / k


func _cm(x: float) -> float:
	return TouchPadScreen.cm(pad.get_viewport(), x)


## Every button on the right half, inside the safe area, above the floor, `clear` below the top, and
## none overlapping another.
func _placed(clear := 0.0) -> bool:
	var safe := TouchPadScreen.safe_area(pad.get_viewport())
	var low := TouchPadScreen.thumb_bottom(pad.get_viewport())
	for b in pad.buttons:
		var r := b.rect()
		if r.position.x < pad.size.x * 0.5 - 0.5 or r.end.x > safe.end.x + 0.5 or r.end.y > low + 0.5 \
				or r.position.y < safe.position.y + clear - 0.5:
			return false
		for o in pad.buttons:
			if o != b and o.center.distance_to(b.center) < o.radius + b.radius:
				return false
	return true


func _sizes() -> void:
	section("sizes in centimetres")
	for spec: Array in [[Vector2(1600, 720), 270.0], [Vector2(2532, 1170), 460.0], [Vector2(2560, 1600), 280.0]]:
		_phone(spec[0], spec[1], Vector4(100, 0, 100, 40))
		pad.layout_pad(IDS, [], 1.0, 1.8)
		var px := pad.button("A").radius * 2.0 * TouchPadScreen.device_scale(pad.get_viewport())
		near(px / (float(spec[1]) / 2.54), 1.0, "%s at %d dpi: a 1 cm button" % spec, 0.01)
		check(_placed(), "...in the safe area, off the bottom edge, not overlapping")
		var safe := TouchPadScreen.safe_area(pad.get_viewport())
		check(pad.stick.zone.position.x >= safe.position.x - 0.5 and pad.stick.zone.end.x <= pad.size.x * 0.5 + 0.5,
				"...the stick in the left half")
	pad.layout_unit = func(n: float) -> float: return n * 10.0
	pad.layout_pad(IDS, [], 4.0, 7.0)
	near(pad.button("A").radius, 20.0, "in layout_unit's units: 4 of 10 px each")
	near(pad.stick.radius, 35.0, "...and the stick")
	pad.button_gap = 1.0
	pad.layout_pad(["A", "B"], [], 4.0)
	var d := pad.button("A").center.distance_to(pad.button("B").center)
	pad.button_gap = 2.0
	pad.layout_pad(["A", "B"], [], 4.0)
	check(pad.button("A").center.distance_to(pad.button("B").center) > d, "a bigger button_gap moves them apart")
	pad.layout_unit = Callable()
	pad.button_gap = -1.0


func _counts() -> void:
	section("one to six buttons")
	_phone(Vector2(2532, 1170), 460.0)
	var six: Array[String] = ["A", "B", "X", "Y", "L", "R"]
	for n in range(1, 7):
		pad.layout_pad(six.slice(0, n), [Color.RED])
		check(pad.buttons.size() == n and _placed(), "%d placed" % n)
	eq(pad.button("A").color, Color.RED, "a colour given again is applied")
	pad.add_button("mine").center = Vector2(400, 40)
	pad.handle(touch(0, pad.button("Y").center, true))
	pad.layout_pad(["A", "Z"])
	eq(pad.buttons.map(func(b: TouchPadButton) -> String: return b.id), ["A", "mine", "Z"],
			"called again: the old ones go, the game's own stays")
	pad.release_all()
	pad.remove_button("mine")


func _short() -> void:
	section("a screen that is too short")
	pad.top_clear = 74.0
	_phone(Vector2(2532, 1170), 288.0, Vector4(141, 0, 141, 63))
	pad.layout_pad(IDS, [], 2.1, 3.0)
	near(pad.fit_scale, 1.0, "with room, the size asked for")
	_phone(Vector2(2532, 840), 288.0, Vector4(141, 0, 141, 60))
	check(pad.fit_scale > 0.5 and pad.fit_scale < 0.95, "a browser's bars take some: they shrink (%.2f)" % pad.fit_scale)
	check(_placed(74.0), "...and every one fits, below top_clear")
	var ring := pad.stick.home.y - pad.stick.radius
	check(ring >= 73.5, "...the stick's ring too")
	_phone(Vector2(2400, 630), 336.0)
	check(_placed(), "far too short: still all on the screen")
	check(pad.button("A").radius * 2.0 >= _cm(pad.min_button) - 0.5, "...and top_clear gives way before min_button does")
	pad.top_clear = 0.0


func _moved() -> void:
	section("the safe area moves and the size does not")
	_phone(Vector2(2532, 1170), 460.0, Vector4(141, 0, 0, 0))
	pad.layout_pad(IDS)
	var y := pad.button("Y").center.x
	var home := pad.stick.home.x
	_phone(Vector2(2532, 1170), 460.0, Vector4(0, 0, 141, 0))
	await frames(35)
	check(pad.button("Y").center.x < y - 20.0 and pad.stick.home.x < home - 20.0,
			"the phone turned round: the layout follows the notch")


func _mirrored() -> void:
	section("left-handed layout")
	check(pad.get("mirrored") == false, "mirroring is off by default")
	pad.hud_top = 0.1
	var six: Array[String] = ["A", "B", "X", "Y", "L", "R"]
	for insets: Vector4 in [Vector4(100, 25, 100, 40), Vector4(180, 25, 0, 40), Vector4(0, 25, 180, 40)]:
		var label := str(insets)
		_phone(Vector2(2532, 1170), 460.0, insets)
		var safe := TouchPadScreen.safe_area(pad.get_viewport())
		var axis := safe.position.x + safe.end.x
		for count in [1, 4, 6]:
			pad.set("mirrored", false)
			pad.layout_pad(six.slice(0, count))
			var normal := pad.control_rects()
			var normal_home := pad.stick.home
			var normal_clamp := pad.stick.clamp_rect
			var normal_fit := pad.fit_scale
			pad.set("mirrored", true)
			var mirrored := pad.control_rects()
			var geometry_ok := true
			var bounds_ok := true
			for id in normal:
				var before: Rect2 = normal[id]
				var after: Rect2 = mirrored[id]
				var reflected := Rect2(Vector2(axis - before.end.x, before.position.y), before.size)
				geometry_ok = geometry_ok and after.is_equal_approx(reflected)
				bounds_ok = bounds_ok and safe.grow(0.1).encloses(after)
			check(geometry_ok, "%s / %d: control_rects reflect inside the safe area" % [label, count])
			check(bounds_ok, "%s / %d: every control stays inside the safe area" % [label, count])
			var radius := pad.stick.radius
			var ring := Rect2(pad.stick.home - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
			check(safe.grow(0.1).encloses(ring) and ring.end.y <= TouchPadScreen.thumb_bottom(pad.get_viewport()) + 0.1,
					"idle stick ring stays in the safe area and above the thumb floor")
			check(pad.stick.home.is_equal_approx(Vector2(axis - normal_home.x, normal_home.y)), "idle stick home is reflected")
			check(pad.stick.clamp_rect.is_equal_approx(Rect2(Vector2(axis - normal_clamp.end.x, normal_clamp.position.y), normal_clamp.size)),
					"floating stick clamp is reflected")
			near(pad.fit_scale, normal_fit, "same fit scale")
			var no_overlap := true
			for b in pad.buttons:
				for o in pad.buttons:
					if b != o and b.center.distance_to(o.center) + 0.01 < b.radius + o.radius:
						no_overlap = false
			check(no_overlap, "mirrored buttons do not overlap")
			pad.set("mirrored", false)
			check(pad.control_rects() == normal, "turning off restores the original layout")

	_phone(Vector2(2532, 1170), 460.0, Vector4(180, 25, 0, 40))
	pad.set("mirrored", true)
	pad.layout_pad(IDS)
	var manual := pad.add_button("mine")
	manual.center = Vector2(30, 30)
	var a := pad.button("A").center
	var right := pad.stick.zone.get_center()
	check(a.x < right.x, "buttons on the left, stick on the right")
	check(pad.handle(touch(10, a, true)) and pad.button("A").pressed and not pad.stick.active(), "left touch takes its button")
	check(pad.handle(touch(11, right, true)) and pad.stick.active(), "right touch takes the stick")
	pad.handle(drag(11, pad.stick.centre + Vector2(pad.stick.radius, 0)))
	check(pad.stick.vector().x > 0.9, "moving right still moves right")
	pad.set("mirrored", true)
	check(pad.finger_count() == 2, "assigning the same setting does not release held controls")
	pad.set("mirrored", false)
	check(pad.finger_count() == 0 and not pad.button("A").pressed and not pad.stick.active(), "changing sides releases held controls")
	check(manual.center == Vector2(30, 30), "a manually placed button stays where the game put it")
	pad.remove_button("mine")
	pad.set("mirrored", true)
	var old_home := pad.stick.home
	_phone(Vector2(2532, 1170), 460.0, Vector4(0, 25, 180, 40))
	await frames(35)
	check(pad.stick.home.x < old_home.x - 20.0, "mirrored layout follows a notch that changes sides without a resize")
	pad.set("mirrored", false)
	pad.hud_top = 0.0
	pad.release_all()


func _floor() -> void:
	section("off the bottom edge")
	var vp := pad.get_viewport()
	_phone(Vector2(1600, 720), 270.0)
	near(360.0 - TouchPadScreen.thumb_bottom(vp), _cm(0.35), "at least 0.35 cm")
	_phone(Vector2(1600, 720), 270.0, Vector4.ZERO, 0.5 * 270.0 / 2.54)
	near(360.0 - TouchPadScreen.thumb_bottom(vp), _cm(0.5), "a navigation bar's height, when that is more")
	_phone(Vector2(1600, 720), 270.0, Vector4.ZERO, 400.0)
	near(360.0 - TouchPadScreen.thumb_bottom(vp), _cm(0.6), "...up to 0.6 cm")
	_phone(Vector2(1600, 720), 270.0, Vector4(0, 0, 0, 200))
	near(TouchPadScreen.thumb_bottom(vp), 260.0, "never below the safe area")
	check(not TouchPadScreen.touch_first(), "a computer is not a touch device")
	TouchPadScreen.force_touch = true
	check(TouchPadScreen.touch_first(), "unless told to be")
	TouchPadScreen.force_touch = false
