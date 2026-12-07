extends RefCounted

# Android safe area (notch, punch-hole, rounded corners) for the full-screen UI.
# DisplayServer.get_display_safe_area() is in screen pixels; the viewport is
# stretched, so the rect is scaled back into viewport coordinates before it is
# applied as Control offsets. Desktop and web always get zero insets.
#
# Adapted from Horde_Survival_3D_Godot scripts/ui/safe_area.gd:
#   MIT License, Copyright (c) 2026 Mohsen Niksirat
#   Permission is hereby granted, free of charge, to any person obtaining a copy
#   of this software and associated documentation files (the "Software"), to deal
#   in the Software without restriction, including without limitation the rights
#   to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
#   copies of the Software, and to permit persons to whom the Software is
#   furnished to do so, subject to the following conditions:
#   The above copyright notice and this permission notice shall be included in all
#   copies or substantial portions of the Software.
#   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
#   IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
#   FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
#   AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
#   LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
#   OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
#   SOFTWARE.


# The safe rect in viewport coordinates, clamped so a platform quirk can never
# push the UI off screen.
static func viewport_safe_rect(vp_size: Vector2, screen_size: Vector2, safe_rect: Rect2) -> Rect2:
	if screen_size.x <= 0.0 or screen_size.y <= 0.0 or vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return Rect2(Vector2.ZERO, vp_size)
	if safe_rect.size.x <= 0.0 or safe_rect.size.y <= 0.0:
		return Rect2(Vector2.ZERO, vp_size)
	var scale := Vector2(vp_size.x / screen_size.x, vp_size.y / screen_size.y)
	var pos := (safe_rect.position * scale).clamp(Vector2.ZERO, vp_size)
	var size := (safe_rect.size * scale).clamp(Vector2.ZERO, vp_size - pos)
	return Rect2(pos, size)


# (left, top, right, bottom) padding for a viewport of vp_size.
static func insets_from(vp_size: Vector2, screen_size: Vector2, safe_rect: Rect2) -> Vector4:
	var rect := viewport_safe_rect(vp_size, screen_size, safe_rect)
	return Vector4(
		maxf(rect.position.x, 0.0),
		maxf(rect.position.y, 0.0),
		maxf(vp_size.x - rect.end.x, 0.0),
		maxf(vp_size.y - rect.end.y, 0.0))


static func is_mobile() -> bool:
	return OS.get_name() == "Android" or OS.get_name() == "iOS" or OS.has_feature("mobile")


# Current insets for a control's viewport; zero off mobile.
static func insets_for(control: Control) -> Vector4:
	if not is_mobile() or control == null or not control.is_inside_tree():
		return Vector4.ZERO
	var screen_size := Vector2(DisplayServer.screen_get_size())
	if screen_size.x <= 0.0 or screen_size.y <= 0.0:
		return Vector4.ZERO
	return insets_from(control.get_viewport_rect().size, screen_size, Rect2(DisplayServer.get_display_safe_area()))


# Inset a full-rect control. Idempotent, so it can run on every resize.
static func apply_to(control: Control, pads := Vector4(-1, -1, -1, -1)) -> void:
	if control == null or not control.is_inside_tree():
		return
	if pads.x < 0.0:
		pads = insets_for(control)
	control.offset_left = pads.x
	control.offset_top = pads.y
	control.offset_right = -pads.z
	control.offset_bottom = -pads.w


# Keep a full-rect control inside the safe area for its whole life.
static func follow(control: Control, fit: Callable) -> void:
	var viewport := control.get_viewport()
	if viewport and not viewport.size_changed.is_connected(fit):
		viewport.size_changed.connect(fit)
	fit.call_deferred()
