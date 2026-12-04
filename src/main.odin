package main

import "core:fmt"

import "core:log"
import "holy"
import "platform"
import "vendor:glfw"
import vk "vendor:vulkan"

main :: proc() {
	context.logger = log.create_console_logger()
	window := platform.create_window()
	defer (platform.shutdown_window(window))

	device: holy.GPU = {
		window = window,
	}

	get_instance_proc_address := glfw.GetInstanceProcAddress
	assert(get_instance_proc_address != nil)

	vk.load_proc_addresses_global(rawptr(get_instance_proc_address))
	assert(vk.CreateInstance != nil)

	if !holy.gpu_initialize(&device) {
		fmt.print("Failed to create GPU")
	}

	for !platform.should_window_close(window) {
		platform.poll_events()
		free_all(context.temp_allocator)
	}
}
