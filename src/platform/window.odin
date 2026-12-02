package platform

import "core:fmt"
import "vendor:glfw"

create_window :: proc() -> glfw.WindowHandle {
	if !glfw.Init() {
		fmt.eprintln("Failed to Initialize GLFW")
		glfw.Terminate()
	}

	glfw.WindowHint(glfw.CLIENT_API, glfw.NO_API)

	window := glfw.CreateWindow(1920, 1080, "fuckgameengines", nil, nil)

	if window == nil {
		fmt.eprintfln("Failed to create glfw window")
		return nil
	}
	return window
}

poll_events :: proc() {
	glfw.PollEvents()
}

should_window_close :: proc(window: glfw.WindowHandle) -> (ok: b32) {
	return glfw.WindowShouldClose(window)
}

shutdown_window :: proc(window: glfw.WindowHandle) {
	glfw.DestroyWindow(window)
}
