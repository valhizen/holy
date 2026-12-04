package holy

import "vendor:glfw"
import vk "vendor:vulkan"


holys: ^GPU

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


gpu_initialize :: proc(gpu: ^GPU) -> (ok: bool) {
	holys = gpu
	if !create_context() {
		return false
	}
	if !create_surface() {
		return false
	}
	if !find_physical_device() {
		return false
	}
	if !find_graphics_queue() {
		return false
	}
	if !create_logical_device() {
		return false
	}
	if !create_swapchain() {
		return false
	}

	return true
}

create_context :: proc() -> (ok: bool) {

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

	vk.CreateInstance(&create_info, nil, &holys.instance)
	vk.GetInstanceProcAddr(holys.instance, "")
	vk.load_proc_addresses_instance(holys.instance)
	return true
}


create_surface :: proc() -> (ok: bool) {
	if glfw.CreateWindowSurface(holys.instance, holys.window, nil, &holys.surface) !=
	   vk.Result.SUCCESS {
		return false
	}
	return true
}


// initialize_vma :: proc( ) -> (ok: bool) {
// 	vma_vulkan_function := vma.create_vulkan_functions()

// 	vma_create_info: vma.AllocatorCreateInfo = {
// 		flags            = {.BUFFER_DEVICE_ADDRESS},
// 		instance         = holys.instance,
// 		physicalDevice   = holys.physical_device,
// 		device           = holys.device,
// 		pVulkanFunctions = &vma_vulkan_function,
// 		vulkanApiVersion = vk.API_VERSION_1_4,
// 	}

// 	vkCheck(vma.CreateAllocator(vma_create_info, &holys.allocator))

// 	return true
// }
