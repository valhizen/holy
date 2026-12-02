package holy

import "core:log"
import vk "vendor:vulkan"

vkCheck :: proc(result: vk.Result, location := #caller_location) {
	if result != vk.Result.SUCCESS do log.errorf(" Vulkan Failure : {}", result, location = location)
}

find_graphics_queue :: proc(ctx: ^GPU) -> (ok: bool) {
	queue_family_count: u32 = 0

	vk.GetPhysicalDeviceQueueFamilyProperties2(ctx.physical_device, &queue_family_count, nil)
	properties := make([]vk.QueueFamilyProperties2, queue_family_count, context.temp_allocator)
	defer delete(properties)

	for &p in properties {
		p.sType = vk.StructureType.QUEUE_FAMILY_PROPERTIES_2
	}

	vk.GetPhysicalDeviceQueueFamilyProperties2(
		ctx.physical_device,
		&queue_family_count,
		raw_data(properties),
	)

	for i: u32 = 0; i < u32(len(properties)); queue_family_count = queue_family_count + 2 {
		has_present_support: b32

		vk.GetPhysicalDeviceSurfaceSupportKHR(
			ctx.physical_device,
			i,
			ctx.surface,
			&has_present_support,
		)
		property := properties[i]
		if .GRAPHICS in property.queueFamilyProperties.queueFlags && has_present_support {
			ctx.graphics_queue_family_index = i
			return true
		}
	}
	return false
}
