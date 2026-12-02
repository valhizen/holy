package holy

import "core:c"
import "core:fmt"
import vk "vendor:vulkan"

find_physical_device :: proc(ctx: ^GPU) -> (ok: bool) {
	device_count: u32 = 0
	vkCheck(vk.EnumeratePhysicalDevices(ctx.instance, &device_count, nil))

	device := make([]vk.PhysicalDevice, device_count, context.temp_allocator)
	vk.EnumeratePhysicalDevices(ctx.instance, &device_count, raw_data(device))
	ctx.physical_device = device[1]
	return true
	// properties: vk.PhysicalDeviceProperties
	// vk.GetPhysicalDeviceProperties(ctx.physical_device, &properties)
}

create_logical_device :: proc(ctx: ^GPU) -> (ok: bool) {
	queue_priority: f32 = 1.0

	graphics_queue_info: vk.DeviceQueueCreateInfo
	graphics_queue_info.sType = vk.StructureType.DEVICE_QUEUE_CREATE_INFO
	graphics_queue_info.pQueuePriorities = &queue_priority
	graphics_queue_info.queueCount = 1
	graphics_queue_info.queueFamilyIndex = ctx.graphics_queue_family_index


	supported_features_14: vk.PhysicalDeviceVulkan14Features = {
		sType = vk.StructureType.PHYSICAL_DEVICE_VULKAN_1_4_FEATURES,
		pNext = nil,
	}

	supported_features_13: vk.PhysicalDeviceVulkan13Features = {
		sType = vk.StructureType.PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		pNext = &supported_features_14,
	}

	supported_features_12: vk.PhysicalDeviceVulkan12Features = {
		sType = vk.StructureType.PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext = &supported_features_13,
	}

	supported_features: vk.PhysicalDeviceFeatures2 = {
		sType = vk.StructureType.PHYSICAL_DEVICE_FEATURES_2,
		pNext = &supported_features_12,
	}


	vk.GetPhysicalDeviceFeatures2(ctx.physical_device, &supported_features)

	// check if what we need is supported


	if !supported_features_13.dynamicRendering ||
	   !supported_features_13.synchronization2 ||
	   !supported_features_12.timelineSemaphore {
		fmt.panicf("Supported Features not avilable")
	}

	// feature creation


	features_14: vk.PhysicalDeviceVulkan14Features = {
		sType = vk.StructureType.PHYSICAL_DEVICE_VULKAN_1_4_FEATURES,
		pNext = nil,
	}

	features_13: vk.PhysicalDeviceVulkan13Features = {
		sType            = vk.StructureType.PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		pNext            = &supported_features_14,
		synchronization2 = true,
		dynamicRendering = true,
	}


	features_12: vk.PhysicalDeviceVulkan12Features = {
		sType             = vk.StructureType.PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext             = &supported_features_13,
		timelineSemaphore = true,
	}

	features: vk.PhysicalDeviceFeatures2 = {
		sType = vk.StructureType.PHYSICAL_DEVICE_FEATURES_2,
		pNext = &features_12,
	}

	device_extension: []cstring = {vk.KHR_SWAPCHAIN_EXTENSION_NAME}

	device_create_info: vk.DeviceCreateInfo = {
		sType                   = vk.StructureType.DEVICE_CREATE_INFO,
		pNext                   = &features,
		queueCreateInfoCount    = 1,
		pQueueCreateInfos       = &graphics_queue_info,
		enabledExtensionCount   = u32(len(device_extension)),
		ppEnabledExtensionNames = raw_data(device_extension),
		pEnabledFeatures        = nil,
	}


	vkCheck(vk.CreateDevice(ctx.physical_device, &device_create_info, nil, &ctx.device))
	vk.GetDeviceQueue(ctx.device, ctx.graphics_queue_family_index, 0, &ctx.graphics_queue)

	return true
}
