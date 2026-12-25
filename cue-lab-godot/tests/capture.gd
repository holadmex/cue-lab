extends RefCounted
## Screenshots for the visual check scenes (fix brief 24 Dec §6: they must fail clearly when no image can be taken;
## headless, hud_check waited for a drawn frame that never came and was killed at the time limit with no reason).
## Cap.shot prints "FAIL screenshot <file>: <why>" and quits with 1 when it cannot save the picture.
const NO_RENDERER := "no renderer (headless or the dummy driver): run this scene in a window to capture images"

static func can_capture() -> bool:
	return DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_driver_name() != "dummy"

## The drawn viewport, or null with the reason printed as a FAIL (and the scene quits with 1).
static func image(n: Node) -> Image:
	var why := NO_RENDERER
	if can_capture():
		await RenderingServer.frame_post_draw
		var img := n.get_viewport().get_texture().get_image()
		if img != null and not img.is_empty():
			return img
		why = "the viewport gave no image"
	print("FAIL screenshot: " + why)
	n.get_tree().quit(1)
	return null

## Saves the drawn viewport to path; false (FAIL printed, quit 1) when it cannot.
static func shot(n: Node, path: String) -> bool:
	var img: Image = await image(n)
	if img == null:
		return false
	var err := img.save_png(path)
	if err != OK:
		print("FAIL screenshot %s: save_png gave %s" % [path, error_string(err)])
		n.get_tree().quit(1)
		return false
	return true
