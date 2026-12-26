# Keeps splitscreen SubViewports at native pixel resolution.
#
# With display/window/stretch/mode = canvas_items the UI is laid out in
# 1920x1080 logical units and scaled to the window. A stretched
# SubViewportContainer would then size its SubViewport in LOGICAL units, so a
# 4K window would render each view at 1080p and upscale it. Here the
# SubViewport gets the physical pixel size, its 2D (HUD) keeps the logical
# layout via size_2d_override, and the container is scaled back down so it
# covers exactly its logical rectangle. At a 1:1 window the original stretch
# path is used unchanged.
extends RefCounted


static func pixel_scale(vp: Viewport) -> float:
	var s: float = vp.get_final_transform().get_scale().x
	return s if s > 0.0 else 1.0


static func fit(container: SubViewportContainer, viewport: SubViewport, rect: Rect2, scale: float) -> void:
	if absf(scale - 1.0) < 0.01:
		container.scale = Vector2.ONE
		viewport.size_2d_override = Vector2i.ZERO
		viewport.size_2d_override_stretch = false
		container.stretch = true
		container.position = rect.position
		container.size = rect.size
		return
	container.stretch = false
	var physical := Vector2i(maxi(1, roundi(rect.size.x * scale)), maxi(1, roundi(rect.size.y * scale)))
	viewport.size = physical
	viewport.size_2d_override = Vector2i(maxi(1, roundi(rect.size.x)), maxi(1, roundi(rect.size.y)))
	viewport.size_2d_override_stretch = true
	container.position = rect.position
	container.scale = Vector2.ONE / scale
	container.size = Vector2(physical)
