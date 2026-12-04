package holy

import "core:log"
import vk "vendor:vulkan"

vkCheck :: proc(result: vk.Result, location := #caller_location) {
	if result != vk.Result.SUCCESS do log.errorf(" Vulkan Failure : {}", result, location = location)
}

find_graphics_queue :: proc() -> (ok: bool) {
	queue_family_count: u32 = 0

	vk.GetPhysicalDeviceQueueFamilyProperties2(holys.physical_device, &queue_family_count, nil)
	properties := make([]vk.QueueFamilyProperties2, queue_family_count, context.temp_allocator)
	defer delete(properties)

	for &p in properties {
		p.sType = vk.StructureType.QUEUE_FAMILY_PROPERTIES_2
	}

	vk.GetPhysicalDeviceQueueFamilyProperties2(
		holys.physical_device,
		&queue_family_count,
		raw_data(properties),
	)

	for queue, I in properties {
		has_present_support: b32

		vkCheck(
			vk.GetPhysicalDeviceSurfaceSupportKHR(
				holys.physical_device,
				u32(I),
				holys.surface,
				&has_present_support,
			),
		)
		property := properties[u32(I)]
		if .GRAPHICS in property.queueFamilyProperties.queueFlags && has_present_support {
			holys.graphics_queue_family_index = u32(I)
			return true
		}
	}
	return false
}
