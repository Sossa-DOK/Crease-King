extends CanvasLayer
## Phone and tablet housekeeping that isn't a button: the "turn your phone sideways" screen and, in the
## browser, fullscreen on the first tap, locking to landscape, and pausing when the player switches app or
## presses Back. The on-screen match controls are in scripts/match/touch_pad.gd.

signal interrupted      # the player left the page (another app, screen off, Back): match.gd pauses

var _turn: Control
var _paused_by_turn := false
var _js_cb: JavaScriptObject     # kept here so the browser callback stays alive

# Browsers only allow fullscreen from a tap, and only let a fullscreen page lock the orientation (iPhones
# allow neither, so there the rotate screen does the job). If the player leaves fullscreen it isn't forced
# again. Back: one press pauses, a second one really leaves the page.
const WEB_SETUP := """
(function (onInterrupt) {
	const canvas = document.getElementById('canvas');
	const standalone = matchMedia('(display-mode: fullscreen), (display-mode: standalone)').matches;
	let asked = standalone || !canvas.requestFullscreen;
	let guarded = false;
	addEventListener('touchend', () => {
		if (!asked && !document.fullscreenElement) {
			asked = true;
			canvas.requestFullscreen({ navigationUI: 'hide' }).catch(() => { asked = false; });
		}
		if (!guarded) {
			guarded = true;
			history.pushState({ creaseKings: true }, '');
		}
	}, { capture: true, passive: true });
	document.addEventListener('fullscreenchange', () => {
		if (document.fullscreenElement && screen.orientation && screen.orientation.lock) {
			screen.orientation.lock('landscape').catch(() => {});
		}
	});
	addEventListener('popstate', () => { guarded = false; onInterrupt(); });
	document.addEventListener('visibilitychange', () => { if (document.hidden) onInterrupt(); });
})
"""


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_turn = Control.new()
	_turn.set_anchors_preset(Control.PRESET_FULL_RECT)
	_turn.mouse_filter = Control.MOUSE_FILTER_STOP
	_turn.draw.connect(_draw_turn)
	_turn.visible = false
	add_child(_turn)
	if OS.has_feature("web") and Controls.touch_device:
		_js_cb = JavaScriptBridge.create_callback(func(_args: Array) -> void: interrupted.emit())
		var window := JavaScriptBridge.get_interface("window")
		window.creaseKingsInterrupted = _js_cb
		JavaScriptBridge.eval(WEB_SETUP.strip_edges() + "(() => window.creaseKingsInterrupted());", true)


## True when the browser can't go fullscreen (iPhones), so the setting would do nothing.
func fullscreen_blocked() -> bool:
	return OS.has_feature("web") and not bool(JavaScriptBridge.eval("!!document.getElementById('canvas').requestFullscreen", true))


## On an iPhone, playing from a Home Screen icon is the only way to lose the browser's bars.
func suggest_home_screen() -> bool:
	return Controls.using_touch and fullscreen_blocked() \
		and not bool(JavaScriptBridge.eval("matchMedia('(display-mode: fullscreen), (display-mode: standalone)').matches || !!navigator.standalone", true))


func _process(_delta: float) -> void:
	var s := get_viewport().get_visible_rect().size
	var upright := Controls.using_touch and s.y > s.x
	if upright == _turn.visible:
		return
	_turn.visible = upright
	_turn.queue_redraw()
	if upright and not get_tree().paused:
		get_tree().paused = true
		_paused_by_turn = true
	elif not upright and _paused_by_turn:
		_paused_by_turn = false
		get_tree().paused = false


func _draw_turn() -> void:
	var s := _turn.size
	_turn.draw_rect(Rect2(Vector2.ZERO, s), Color(0.04, 0.10, 0.07))
	var c := s * 0.5 - Vector2(0, 60)
	var gold := Color(1.0, 0.84, 0.28)
	_turn.draw_rect(Rect2(c - Vector2(50, 95), Vector2(100, 190)), Color(1, 1, 1, 0.35), false, 5.0)
	_turn.draw_rect(Rect2(c - Vector2(95, 50), Vector2(190, 100)), gold, false, 7.0)
	var f := ThemeDB.fallback_font
	_turn.draw_string(f, Vector2(0, c.y + 165), "Turn your phone sideways", HORIZONTAL_ALIGNMENT_CENTER, s.x, 40, gold)
	_turn.draw_string(f, Vector2(0, c.y + 210), "Crease Kings plays in landscape", HORIZONTAL_ALIGNMENT_CENTER, s.x, 26, Color(1, 1, 1, 0.8))
