package holy

import "core:fmt"
import vk "vendor:vulkan"


HOLY_SWAPCHAIN :: struct {
	handle:     vk.SwapchainKHR,
	image:      []vk.Image,
	image_view: []vk.ImageView,
	format:     vk.Format,
}

create_swapchain :: proc() -> (ok: bool) {
	swapchain_width: u32
	swapchain_height: u32

	surface_capabilites: vk.SurfaceCapabilitiesKHR

	result := vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(
		holys.physical_device,
		holys.surface,
		&surface_capabilites,
	)

	fmt.printfln("Result : ", result)

	fmt.println("capabilities : ", surface_capabilites)
	// swapchain_create_info: vk.SwapchainCreateInfoKHR = {
	// 	sType   = vk.StructureType.SWAPCHAIN_CREATE_INFO_KHR,
	// 	surface = ctx.surface,
	// 	// imageFormat:           Format,
	// 	// imageColorSpace:       ColorSpaceKHR,
	// 	// imageExtent:           Extent2D,
	// 	// imageArrayLayers:      u32,
	// 	// imageUsage:            ImageUsageFlags,
	// 	// imageSharingMode:      SharingMode,
	// 	// queueFamilyIndexCount: u32,
	// 	// pQueueFamilyIndices:   [^]u32,
	// 	// preTransform:          SurfaceTransformFlagsKHR,
	// 	// compositeAlpha:        CompositeAlphaFlagsKHR,
	// 	// presentMode:           PresentModeKHR,
	// 	// clipped:               b32,
	// 	// oldSwapchain:          SwapchainKHR,
	// }

	return true
}
