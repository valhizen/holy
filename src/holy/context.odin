package holy

import "core:fmt"
import "vendor:glfw"
import vk "vendor:vulkan"


GPU :: struct {
	//Window
	window:                      glfw.WindowHandle,
	instance:                    vk.Instance,
	physical_device:             vk.PhysicalDevice,
	device:                      vk.Device,
	surface:                     vk.SurfaceKHR,
	graphics_queue:              vk.Queue,
	graphics_queue_family_index: u32,


	// Swapchain
	vk_swapchain:                vk.SwapchainKHR,
	swapchain_format:            vk.Format,
	swapchain_extent:            vk.Extent2D,
	swapchain_images:            []vk.Image,
	swapchain_image_views:       []vk.ImageView,
}


gpu_initialize :: proc(ctx: ^GPU) -> (ok: bool) {
	if !create_context(ctx) {
		return false
	}
	if !create_surface(ctx) {
		return false
	}
	if !find_physical_device(ctx) {
		return false
	}
	if !find_graphics_queue(ctx) {
		return false
	}
	if !create_logical_device(ctx) {
		return false
	}

	if !create_swapchain(ctx) {
		return false
	}

	return true
}

create_context :: proc(ctx: ^GPU) -> (ok: bool) {

	app_info: vk.ApplicationInfo
	app_info.sType = vk.StructureType.APPLICATION_INFO
	app_info.pApplicationName = "holyEngine"
	app_info.apiVersion = vk.API_VERSION_1_4

	extension := glfw.GetRequiredInstanceExtensions()
	requested_layer: []cstring = {"VK_LAYER_KHRONOS_validation"}

	create_info: vk.InstanceCreateInfo
	create_info.sType = vk.StructureType.INSTANCE_CREATE_INFO
	create_info.pApplicationInfo = &app_info
	create_info.enabledLayerCount = u32(len(requested_layer))
	create_info.ppEnabledLayerNames = raw_data(requested_layer)
	create_info.enabledExtensionCount = u32(len(extension))
	create_info.ppEnabledExtensionNames = raw_data(extension)

	vk.CreateInstance(&create_info, nil, &ctx.instance)
	vk.GetInstanceProcAddr(ctx.instance, "")
	vk.load_proc_addresses_instance(ctx.instance)
	return true
}


create_surface :: proc(ctx: ^GPU) -> (ok: bool) {
	if glfw.CreateWindowSurface(ctx.instance, ctx.window, nil, &ctx.surface) != vk.Result.SUCCESS {
		return false
	}
	return true
}


// initialize_vma :: proc(ctx: ^GPU) -> (ok: bool) {
// 	vma_vulkan_function := vma.create_vulkan_functions()

// 	vma_create_info: vma.AllocatorCreateInfo = {
// 		flags            = {.BUFFER_DEVICE_ADDRESS},
// 		instance         = ctx.instance,
// 		physicalDevice   = ctx.physical_device,
// 		device           = ctx.device,
// 		pVulkanFunctions = &vma_vulkan_function,
// 		vulkanApiVersion = vk.API_VERSION_1_4,
// 	}

// 	vkCheck(vma.CreateAllocator(vma_create_info, &ctx.allocator))

// 	return true
// }
