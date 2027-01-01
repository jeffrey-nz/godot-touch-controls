# Touch Controls for Godot 4

![A floating stick and two buttons over a small demo game](media/preview.png)

On-screen thumb controls for phones, tablets and mobile browsers: a floating stick and round
buttons, drawn in code, laid out in centimetres and kept inside the safe area. No textures and no
editor plugin.

## The problem

Drawing a circle and reading a touch inside it is easy. What goes wrong is everything around that:

- The stick takes the finger that meant the fire button, or both follow the same finger.
- A phone call or a system gesture takes a touch away without a release event, and the character
  keeps walking.
- A quick tap starts and ends between two frames, and the game never sees it.
- A button that is comfortable on one phone is tiny on the next, because it was sized in pixels.
- A control sits under a notch, or so low that using it triggers the system's home gesture.

## What this does instead

- Every finger is followed on its own. The stick belongs to one finger, and a button to whichever
  fingers press it.
- A finger first seen already moving counts as a press.
- A finger that vanishes is let go. Everything is released when the app loses focus or is paused,
  and when the pad is paused, hidden or removed. A new press with an index that is still held ends
  the old touch first.
- A quick tap is latched: `held()` and `just_pressed` stay true until you call `next_frame()`, and an
  action bound to the button stays pressed as long.
- The stick appears where the thumb lands, is pulled in from the screen edge so that a full lean
  fits in every direction, and follows a thumb that drifts away.
- One thumb between two buttons presses both. This can be turned off.
- `layout_pad()` sizes the controls in centimetres, keeps them in the safe area and off the bottom
  edge, and shrinks them on a short screen rather than cut one off.

## Install

Copy `addons/touch_controls/` into your project's `addons/` folder. There is no editor plugin to
enable: the scripts declare a `class_name`, so they are available everywhere once the editor has
scanned the files. Godot 4.6 is what the tests run on; other versions are not tested.

## Quick start

```gdscript
extends Node2D

var pad := TouchPad.new()

func _ready() -> void:
	var layer := CanvasLayer.new()       # above the game, not moved by its camera
	add_child(layer)
	layer.add_child(pad)
	pad.layout_pad(["A", "B"])           # stick on the left, buttons on the right

func _physics_process(delta: float) -> void:
	position += pad.stick.vector() * 200.0 * delta
	if pad.button("A").just_pressed:
		print("jump")
	pad.next_frame()                     # once a frame, after reading the controls
```

By default the pad shows itself on a touch device, or after the first real touch on any other. To
try it on a computer, set `pad.show_mode = TouchPad.Show.ALWAYS`, or run the game with
`-- --touch-controls`; the left mouse button then works as one finger.

### Through the input map

If your game already reads actions, bind the controls to them and leave the game code alone:

```gdscript
pad.bind_actions({
	"A": "jump",
	"stick": {"left": "move_left", "right": "move_right", "up": "move_up", "down": "move_down"},
})
```

The stick's actions carry its analog strength, so `Input.get_vector()` works. The stick has
already applied a dead zone; give those actions a small one, or it is applied twice. Still call
`next_frame()` once a frame.

### Left-handed layout

Set `pad.mirrored = true` to place the stick on the right and the buttons on the left.
The layout is mirrored within the safe area, including the stick's touch zone and clamp.
Changing the setting on an existing layout releases held controls and rearranges them;
manually placed buttons keep their positions. The default is `false`.

### Your own layout

Skip `layout_pad()` and place things yourself:

```gdscript
var s := pad.add_stick()
s.zone = Rect2(0, 0, 480, 540)           # a touch here takes the stick
s.home = Vector2(120, 420)               # where it is drawn while idle
var b := pad.add_button("jump", "J", Color.ORANGE)
b.center = Vector2(860, 440)
b.radius = 50.0
```

### Vibration

There is none built in. Connect the signal:
`pad.pressed.connect(func(_id: String) -> void: Input.vibrate_handheld(15))`.

## Demo

Open the project and run it. The stick steers a small ship, FIRE shoots and DASH speeds it up. The
arrow keys, Space and Shift do the same through the same actions. The code is `demo/demo.gd`.

## API: TouchPad

A `Control` that fills its parent and lets the mouse through to what is under it.

| Setting | Default | What it does |
|---|---|---|
| `show_mode` | `Show.AUTO` | `AUTO`, `ALWAYS` or `NEVER`. |
| `allow_chords` | `true` | One thumb can press several buttons, and rocking from one to the next lets go of the first. Off: the nearest button takes the touch and keeps it while the thumb slides. |
| `chord_scale` | `1.18` | With chords on, a thumb presses every button within this many of its radii. |
| `exclude` | `[]` | Rects where a touch never starts the stick, such as a pause button. |
| `hud_top` | `0.0` | The top fraction of the pad where a touch never starts the stick. |
| `emulate_mouse` | `true` | The left mouse button is a finger. |
| `consume_owned` | `true` | Touch events that a control takes are marked as handled. |
| `draw_controls`, `opacity` | `true`, `1.0` | Turn the drawing off, or fade it. |
| `read_input` | `true` | Off: pass events to `handle()` yourself. |
| `layout_unit` | centimetres | A `func(n: float) -> float` that turns a layout size into the pad's units. |
| `mirrored` | `false` | Swap sides of the controls made by `layout_pad()` within the safe area. |
| `button_gap` | `-1.0` | Space between buttons, in layout units. Negative: 0.35 of a button's radius. |
| `stick_margin` | `(0.9, 0.5)` | Space on the stick's side and below the idle stick, in layout units. |
| `top_clear` | `0.0` | Space to leave free at the top of the safe area, in the pad's units. |
| `min_button` | `1.2` | Buttons are not shrunk below this diameter to preserve `top_clear`. |

| Member | What it does |
|---|---|
| `layout_pad(ids, colors = [], button_size = 1.15, stick_size = 1.8)` | A stick on the left and buttons on the right (swapped when `mirrored` is true). Sizes are diameters in centimetres. Redone when the pad is resized or the safe area moves. Call it again to change the buttons. |
| `add_stick()`, `add_button(id, label = "", color = Color.WHITE)` | Add one and return it, to place yourself. |
| `button(id)`, `remove_button(id)` | Find one (or `null`); release and remove one. |
| `stick`, `buttons` | The `TouchPadStick` (or `null`) and the `TouchPadButton`s. |
| `next_frame()` | Call once a frame after reading the controls. |
| `bind_actions(map)` | Press `InputMap` actions from the controls. |
| `release_all()` | Let go of everything, for instance when a menu opens. |
| `shown()`, `touch_seen()` | Whether the controls are on screen; whether this is a touch device or a touch has been seen. |
| `finger_count()` | How many fingers are on the controls. |
| `control_rects()` | Each control's rect in viewport coordinates, for tests that press controls by name. |
| `fit_scale` | How much the last layout shrank the buttons; 1 is the size asked for. |
| `handle(event)`, `apply_actions()`, `TouchPad.logic()` | For a game that reads input and draws in one place of its own: `logic()` makes a pad that does neither. |

Signals: `pressed(id)`, `released(id)`, `tapped(at)` for a touch on no control, and `locked_push`
when a locked stick is pushed. `"stick"` is reserved in `bind_actions()` and `control_rects()`, so
do not use it as a button id.

## API: TouchPadStick

| Member | What it does |
|---|---|
| `vector()`, `strength()` | The lean, no longer than 1, after the dead zone; its length. |
| `direction8()`, `direction4()` | The lean as a `Vector2i`, eight or four ways. Down is `y = 1`. |
| `beyond(k)` | The thumb is further out than `k` radii, for a sprint. Keep `k` below `follow`. |
| `active()`, `raw()`, `knob()` | Whether it is held; the unshaped offset; where the knob is drawn. |
| `radius`, `dead_zone`, `curve` | The full lean, the dead zone, and a response curve (above 1 is gentler near the centre). `layout_pad()` sets the first two. |
| `fixed`, `home` | Keep the stick at `home` instead of under the thumb. |
| `zone`, `clamp_rect`, `margin` | Where a touch takes the stick, and where its centre is kept. |
| `follow` | The centre trails a thumb further than this many radii away. 0 turns it off. |
| `locked` | It can be held but reads zero, and is drawn grey. |

## API: TouchPadButton

| Member | What it does |
|---|---|
| `held()` | Down now, or tapped since the last `next_frame()`. |
| `just_pressed`, `just_released` | Since the last `next_frame()`. After a quick tap both are true. |
| `pressed` | Down now, without the latch. |
| `drag()` | How far the finger that pressed it has slid, for aiming from a button. Use it with `allow_chords` off. |
| `label`, `icon`, `color`, `center`, `radius` | Its look and place. |
| `hit_scale` | How far out a press still counts, in radii (1.5). |
| `enabled` | Turning it off releases a held button immediately. It is drawn grey and ignores new presses. |

## API: TouchPadScreen

Static helpers, useful for the rest of a touch interface too.

| Member | What it does |
|---|---|
| `touch_first()` | A phone or tablet, in an app or a browser. |
| `cm(viewport, x)`, `mm(viewport, x)` | A physical length in the viewport's units. |
| `safe_area(viewport)` | The area clear of notches and system bars, in the viewport's units. |
| `thumb_bottom(viewport)` | The y below which no thumb control should reach. |
| `thumb_floor_cm`, `thumb_floor_max_cm` | The space kept under thumb controls, and the most an Android navigation bar can raise it to. |
| `css_cm` | Measure a native build's centimetre the way its browser would. |
| `force_touch` | Make `touch_first()` say yes. |
| `override_safe_area(rect)` | Pretend the safe area is this, in window pixels. `Rect2()` stops. |
| `emulate(spec)` | In a headless test, pretend to be a phone of a given size and density. |

## Limits

What was not tested:

- **No real device.** The tests are headless and use made-up touch events and made-up screen
  sizes. This repository has not been run on a phone, a tablet or a mobile browser. The parts that
  ask the platform (dpi, notches, the Android navigation bar, the web page's insets and pointer
  type) are therefore not covered by any test here. Try them on your own devices.
- Godot versions other than 4.6.2.

What it does not do:

- A browser does not report its dpi, so on the web a centimetre is the CSS one, which on a phone is
  roughly 0.6 of a real one. Ask for larger sizes there, or set `layout_unit`.
- Web safe areas need `viewport-fit=cover` in the page's viewport meta tag.
- `layout_pad()` assumes the pad fills the viewport from its origin, unscaled. Inside a
  `SubViewport`, place the controls yourself.
- Godot also turns a touch into a mouse click, and that click still reaches a `Control` under the
  pad. Keep interface buttons away from the pad's controls, or hide the pad while a menu is open.
- A stick flick that begins and ends within one frame is not latched. A button's tap is, and so is
  the action bound to it.
- Buttons beyond the fourth go in a row along the bottom, which shrinks them all on a small screen.
- A finger that landed on no control does not press a button by sliding onto it.

## Running the tests

The tests need only Godot; there is no test framework to install.

```
godot --headless --path . --import
godot --headless --path . --script tests/run.gd
```

The first command lets Godot register the `class_name` scripts and is needed once in a fresh
checkout. The second loads every script and scene in the repository as a compile check, then runs
the tests in `tests/`, and exits non-zero if anything failed. The same two commands run in GitHub
Actions on Godot 4.6.2 (`.github/workflows/tests.yml`).

## Licence

MIT; see `LICENSE`.
