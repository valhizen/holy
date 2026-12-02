package hvk

import "base:runtime"
import "core:slice"
import "core:log"
import "core:strings"
import "core:dynlib"
import "core:os"
import "core:math"
import "core:math/linalg"

import vk 	"vendor:vulkan"
import stbi "vendor:stb/image"

vks : ^HVK_STATE
main :: proc(){} // This here to avoid the compile error
//------------------------------------------------------------------------------
//                                     TODO
//------------------------------------------------------------------------------
// [x] Get rid of the g.windowSize being everywhere !!!
//------------------------------------------------------------------------------
//------------------------------------------------------------------------------
//                       Vulkan related data structures
//------------------------------------------------------------------------------
BACKGROUND_COLOR : [4]f32 = {0.004, 0.004, 0.003, 1.0} 
NUM_FRAMES_IN_FLIGHT 	:: 2
NUM_SWAPCHAIN_IMAGES 	:: 2
BINDLESS_MAX :: 64
MAX_IMAGES :: 15

HVK_STATE :: struct {
	device 				: vk.Device,
	instance 			: vk.Instance,
	physDevice 		: vk.PhysicalDevice,
	memProperties : vk.PhysicalDeviceMemoryProperties,
	surface 			: vk.SurfaceKHR,
	surfaceSize		: [2]f32,
	queue 				: vk.Queue,
	queueIdx			: u32,
	frameIdx			: u32, 
	imageIdx			: u32,
	swapchain 		: HVK_SWAPCHAIN,
	frames 				: [NUM_FRAMES_IN_FLIGHT]HVK_FRAME_DATA,

	pipesComp 		: [dynamic]HVK_COMPUTE_DISPATCH,
//------------------------------------------------------------------------------
//                                   Bindless
//------------------------------------------------------------------------------
	defaultPipe 	: vk.Pipeline,
	descSetLayout	: vk.DescriptorSetLayout,
	descPool			: vk.DescriptorPool,
	descSet				: vk.DescriptorSet,
	pipeLayout		: vk.PipelineLayout,
	buffNext			: u32,
	pcSize 	: u32,
	pcBuff  : [128]u8,

	pipeBuff	 		: HVK_VERTEX_BUFFER,
	sampler 			: vk.Sampler,
	imgs 					: [dynamic; MAX_IMAGES]HVK_IMAGE_SET,
	imgsToClear 	: [dynamic; MAX_IMAGES]u32,
//------------------------------------------------------------------------------
	debugMessenger 	: vk.DebugUtilsMessengerEXT,
	lib 						: dynlib.Library,
}
//------------------------------------------------------------------------------
//	                                    Data
//------------------------------------------------------------------------------
HVK_SWAPCHAIN :: struct {
	handle 					: vk.SwapchainKHR,
	width, height		: u32,
	images 					: []vk.Image,
	imageViews 			:	[]vk.ImageView,
	presentSemaphore: []vk.Semaphore,
	format 					: vk.Format,
}
HVK_FRAME_DATA :: struct {
	acquireSemaphore 	: vk.Semaphore,
	fence 						: vk.Fence,
	cmdPool 					: vk.CommandPool,
	cmdBuff 					: vk.CommandBuffer,
}
HVK_PIPE_DESC :: struct {

}
HVK_COMPUTE_DISPATCH :: struct {
	pipe 	: vk.Pipeline,
	groupX, groupY, groupZ : u32,
}
HVK_IMAGE_SET :: struct {
	handle 		: vk.Image,
	size 			: [2]u32,
	format 		: vk.Format,
	imageView	: vk.ImageView,
	mem  			: vk.DeviceMemory, 
}
HVK_VERTEX :: struct {
	pos					: [2]f32,
	uv					: [2]f32,
	color				: [3]f32,
	alpha 			: f32,
	screenS 		: [2]f32,
	imgIdx			: u32,
	type 				: HVK_FRAG_TYPE,
}
HVK_VERTEX_BUFFER :: struct {
	vertsBuffer 		: HVK_BUFFER_SET,
	indicesBuffer 	: HVK_BUFFER_SET,		

	verts				: [dynamic]HVK_VERTEX,
	indices 		: [dynamic]u32,
}
HVK_BUFFER_SET :: struct{
	handle 	: vk.Buffer,
	mem 		: vk.DeviceMemory,
	size 		: vk.DeviceSize,
}
HVK_FRAG_TYPE :: enum u32 {
	Rect,
	Circle,
	Image,
}
//------------------------------------------------------------------------------
//                                    Quads
//------------------------------------------------------------------------------
// Conners go in order of TopLeft->TopRight->BotRight->BotLeft
PushQuad :: proc(baseVert: HVK_VERTEX, corners: [4][2]f32){
	vert := baseVert
	vert.color = linalg.pow(vert.color, 2.2)

	uvs := [4][2]f32{
		{0.0, 0.0}, 				
		{1.0, 0.0}, 				
		{1.0, 1.0}, 				
		{0.0, 1.0},			 
	}
	for c, I in corners{
		vert.pos = c
		vert.uv = uvs[I]
		append(&vks.pipeBuff.verts, vert)
	}
	base := u32(len(vks.pipeBuff.verts) - 4)
	append(&vks.pipeBuff.indices,
		base + 0, base + 1, base + 2,
		base + 0, base + 2, base + 3,
	)
}
DrawRect :: proc(pos, size: [2]f32, color: [3]f32 = {1,1,1}, alpha: f32 = 1){
	vert := HVK_VERTEX{
	 	color = color,
	 	alpha = alpha,
		screenS = size,
	 	type 	= .Rect,
	}
	corners:= [4][2]f32{
		pos,
		{pos.x + size.x,   pos.y },
		{pos.x + size.x,   pos.y + size.y},
		{pos.x,            pos.y + size.y},
	}
	PushQuad(vert, corners)
}
DrawImage :: proc(pos, size: [2]f32, imgIdx: u32, alpha : f32= 1){
	vert := HVK_VERTEX{
	 	imgIdx = imgIdx,
		screenS = size,
		color = {1,1,1},
	 	type 	= .Image,
	 	alpha = alpha,
	}
	corners:= [4][2]f32{
		pos,
		{pos.x + size.x,   pos.y },
		{pos.x + size.x,   pos.y + size.y},
		{pos.x,            pos.y + size.y},
	}
	PushQuad(vert, corners)
	//p := pos - size /2
}
DrawCircle :: proc(pos: [2]f32, d: f32, color: [3]f32 = {1,1,1}, alpha: f32 = 1){
	vert := HVK_VERTEX{
	 	color 	= color, 
	 	alpha 	= alpha,
	 	type 		= .Circle,
	  screenS = {d, d},
	}
	r := d/2
	positions := [4][2]f32{
		(pos) + {-r,  r},
		(pos) + { r,  r},
		(pos) + { r, -r},
		(pos) + {-r, -r},
	}
	PushQuad(vert, positions)

}
DrawLine :: proc(posStart, posEnd: [2]f32, width: f32, color: [3]f32 = {1,1,1}, 
	alpha: f32 = 1){
	if posStart == posEnd do return

	blurWidth : f32 = 0
	vert := HVK_VERTEX{
	 	color 	= color, 
	 	alpha 	= alpha,
	 	type 		= .Rect,
	  screenS = {linalg.length(posEnd-posStart), width},
	}
	dir := linalg.normalize(posEnd-posStart) * (width/2)
	normal := [2]f32{-dir.y, dir.x}

	corners := [4][2]f32{
		posStart + normal,
		posEnd   + normal,
		posEnd   - normal,
		posStart - normal,
	}
	PushQuad(vert, corners)
		
}
// Snake case for fast typing, this one used a lot
vkCheck :: proc(result : vk.Result, location := #caller_location){
// Generic success checker for vulkan

	if result != .SUCCESS do log.panicf("Vulkan Failure: {}", result, location 	= location)
}
// Vulkan Helper, to transalte their strings
ByteArrStr :: proc(arr: ^[$N]byte) -> string {
	return strings.truncate_to_byte(string(arr[:]), 0)
}
//------------------------------------------------------------------------------
//                                  Main Procs
//------------------------------------------------------------------------------
GetInstanceProcAddr :: proc () -> rawptr {
	vkProcAddr, ok := dynlib.symbol_address(vks.lib, "vkGetInstanceProcAddr")
    if !ok { // handle error     
    }    
    return vkProcAddr
}
InitRenderer :: proc(vulkan : ^HVK_STATE, ctx: ^runtime.Context){
	vks = vulkan
	ok : bool
    
    vks.lib, ok = dynlib.load_library("vulkan-1.dll" when ODIN_OS == .Windows else "libvulkan.so.1")
    if ok == false { log.errorf("Failed Loading vulkan library :", dynlib.last_error()) }


    vk.load_proc_addresses_global(GetInstanceProcAddr())

	vks.instance, vks.debugMessenger = CreateInstance(ctx, &ctx.logger)
	vks.physDevice = PickPhysicalDevice(0)

}
SetupRenderer :: proc(windowS: [2]f32, pcSize: u32){
	vks.surfaceSize = windowS
	vks.pcSize = pcSize
	CreateDevice()

	vks.swapchain.format = PickSwapchainFormat()

	CreateSwapchain(u32(vks.surfaceSize.x),u32(vks.surfaceSize.y),0)

	BindlessInit()
	InitPipelines()

	fenceCI := vk.FenceCreateInfo{ sType = .FENCE_CREATE_INFO,
		flags = {.SIGNALED},
	}
	for &frame in vks.frames{
		frame.cmdPool = CreateCommandPool(vks.queueIdx, {.TRANSIENT,})
		cmdBufferAI := vk.CommandBufferAllocateInfo{
			sType 		= .COMMAND_BUFFER_ALLOCATE_INFO,
			commandPool = frame.cmdPool,
			level 		= .PRIMARY,
			commandBufferCount = 1, 
		}
		vkCheck(vk.AllocateCommandBuffers(vks.device, &cmdBufferAI, &frame.cmdBuff))
		frame.acquireSemaphore = CreateSemaphore()
		vkCheck(vk.CreateFence(vks.device, &fenceCI, nil, &frame.fence))
	}

	vks.pipeBuff.vertsBuffer = BufferCreate(size_of(HVK_VERTEX)*80000, 
		{.VERTEX_BUFFER}, {.HOST_VISIBLE, .HOST_COHERENT})
	vks.pipeBuff.indicesBuffer = BufferCreate(size_of(u32)*80000, 
		{.INDEX_BUFFER}, {.HOST_VISIBLE, .HOST_COHERENT})



	/*
	vkCheck(vk.MapMemory(vks.device, buffer.mem, 0, buffer.size, nil, &data))
	pMappedMemory := cast([^]PIXEL)data

	// Get the color data from the buffer, cast float [0,1] -> byte [0,255]
	image := make([]u8, width * height * 4, context.temp_allocator)
	for i in 0..<(width*height) {
		image[i*4+0] = u8(255.0 * pMappedMemory[i].r)
		image[i*4+1] = u8(255.0 * pMappedMemory[i].g)
		image[i*4+2] = u8(255.0 * pMappedMemory[i].b)
		image[i*4+3] = u8(255.0 * pMappedMemory[i].a)
	}

	vk.UnmapMemory(vks.device, buffer.mem)

	ok := stbi.write_png("mandelbrot.png", i32(width), i32(height), 4, 
		raw_data(image), i32(width * 4))
	if ok == 0 {
		log.error("stbi_write_png failed to encode mandelbrot.png")
	}
	*/
}
BufferGetToHost :: proc(buff: HVK_BUFFER_SET) -> (data: rawptr){
	vkCheck(vk.MapMemory(vks.device, buff.mem, 0, buff.size, nil, &data))
	return data
}
BindlessInit :: proc() {
	samplerCI := vk.SamplerCreateInfo{
		sType = .SAMPLER_CREATE_INFO, 
		magFilter = .LINEAR, minFilter = .LINEAR, mipmapMode = .NEAREST,
		addressModeU = .CLAMP_TO_EDGE, 
		addressModeV = .CLAMP_TO_EDGE, 
		addressModeW = .CLAMP_TO_EDGE,
	}
	vkCheck(vk.CreateSampler(vks.device, &samplerCI, nil, &vks.sampler))
	samplers : [MAX_IMAGES]vk.Sampler
	for &s in samplers{ s = vks.sampler}

	N :: 3 // pool number
	bindings := [N]vk.DescriptorSetLayoutBinding{
		{	binding = 0,
			descriptorType = .STORAGE_BUFFER,
			descriptorCount = BINDLESS_MAX, 
			stageFlags = {.VERTEX, .FRAGMENT, .COMPUTE},
		},
		{	binding = 1,
			descriptorType = .STORAGE_IMAGE,
			descriptorCount = MAX_IMAGES, 
			stageFlags = {.FRAGMENT, .COMPUTE},
			pImmutableSamplers = &vks.sampler,
		},
		{	binding = 2,
			descriptorType = .COMBINED_IMAGE_SAMPLER,
			descriptorCount = MAX_IMAGES, 
			stageFlags = {.FRAGMENT, .COMPUTE},
			pImmutableSamplers = &samplers[0],
		},
	}
	bindingsFlags := [N]vk.DescriptorBindingFlags{
		{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND},{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND},
		{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND}}

	fci := vk.DescriptorSetLayoutBindingFlagsCreateInfo{
		sType = .DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS_CREATE_INFO, 
		bindingCount = N, 
		pBindingFlags = &bindingsFlags[0],}
	lci := vk.DescriptorSetLayoutCreateInfo{
		sType = .DESCRIPTOR_SET_LAYOUT_CREATE_INFO, 
		pNext = &fci, 
		flags = {.UPDATE_AFTER_BIND_POOL}, 
		bindingCount = 3, 
		pBindings = &bindings[0],}
	vkCheck(vk.CreateDescriptorSetLayout(vks.device, &lci, nil, &vks.descSetLayout))
	
	poolSizes := [3]vk.DescriptorPoolSize{
		{type = .STORAGE_BUFFER, descriptorCount = BINDLESS_MAX},
		{type = .STORAGE_IMAGE, descriptorCount = MAX_IMAGES},
		{type = .COMBINED_IMAGE_SAMPLER, descriptorCount = MAX_IMAGES}}
	
	poolCI := vk.DescriptorPoolCreateInfo{
		sType = .DESCRIPTOR_POOL_CREATE_INFO, 
		flags = {.UPDATE_AFTER_BIND}, 
		maxSets = 1, 
		poolSizeCount = N, 
		pPoolSizes = &poolSizes[0],}
	vkCheck(vk.CreateDescriptorPool(vks.device, &poolCI, nil, &vks.descPool))

	dai := vk.DescriptorSetAllocateInfo{
		sType = .DESCRIPTOR_SET_ALLOCATE_INFO, 
		descriptorPool = vks.descPool, 
		descriptorSetCount = 1, 
		pSetLayouts = &vks.descSetLayout,}
	vkCheck(vk.AllocateDescriptorSets(vks.device, &dai, &vks.descSet))
	// Push-constant range carries fb_size across all draws in a frame.
	// 128-byte guaranteed minimum; 
	// vkCmdPushConstants sets this before any draws bind the pipeline.
	pushConstantRange := vk.PushConstantRange{
		stageFlags 	= {.VERTEX, .FRAGMENT, .COMPUTE},
		offset 		= 0,
		size 		= vks.pcSize,
	}

	pipeLayoutCI := vk.PipelineLayoutCreateInfo{
		sType = .PIPELINE_LAYOUT_CREATE_INFO, setLayoutCount = 1,
		pSetLayouts = &vks.descSetLayout, pushConstantRangeCount = 1, 
		pPushConstantRanges = &pushConstantRange,
	}
	vkCheck(vk.CreatePipelineLayout(vks.device, &pipeLayoutCI, nil, &vks.pipeLayout))
}
GetPlatformInstanceExtensions :: proc() -> []cstring {
	extensions 	: []cstring = {vk.KHR_SURFACE_EXTENSION_NAME}
	platExt : cstring
	when ODIN_OS == .Linux {
		xdgType := os.get_env("XDG_SESSION_TYPE", context.temp_allocator)
		if xdgType == "x11" 	do platExt = vk.KHR_XLIB_SURFACE_EXTENSION_NAME
		if xdgType == "wayland" do platExt = vk.KHR_WAYLAND_SURFACE_EXTENSION_NAME
	} else when ODIN_OS == .Windows {
		platExt = vk.KHR_WIN32_SURFACE_EXTENSION_NAME
	}
	when ODIN_DEBUG{ extensions = slice.concatenate([][]cstring{ extensions,{
		vk.EXT_DEBUG_UTILS_EXTENSION_NAME},}, 
		context.temp_allocator)}

	extensions = slice.concatenate([][]cstring{ extensions, {platExt}}, 
		context.temp_allocator)
	return extensions
}
CreateInstance :: proc(pContext : ^runtime.Context, pLogger : ^log.Logger) -> 
(instance : vk.Instance, debugMsg : vk.DebugUtilsMessengerEXT){

	when ODIN_DEBUG{
		layers := []cstring {
			"VK_LAYER_KHRONOS_validation",
		}
	} else {
		layers: = []cstring{}
	}

	extensions : []cstring = GetPlatformInstanceExtensions()

	appInfo := vk.ApplicationInfo{
		sType = .APPLICATION_INFO,
		pApplicationName = "Nerva",
		apiVersion = vk.API_VERSION_1_3,		
	}

	// Load Vulkan
	// Ask SDL for platform specific instance extensions
	log.assert(vk.CreateInstance != nil, "Failed to load Vulkan API")

	instanceCI := vk.InstanceCreateInfo{
    	sType = .INSTANCE_CREATE_INFO,
    	
    	pApplicationInfo = &appInfo,
    	enabledLayerCount = u32(len(layers)),
    	ppEnabledLayerNames = raw_data(layers),
    	enabledExtensionCount = u32(len(extensions)),
    	ppEnabledExtensionNames = raw_data(extensions),
    }
    when ODIN_DEBUG{
		debugMsgerCI := vk.DebugUtilsMessengerCreateInfoEXT{
			sType = .DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
			messageSeverity = {.WARNING, .ERROR},
			messageType = {.VALIDATION, .PERFORMANCE,},
			pfnUserCallback = proc "system" (
				messageSeverity: vk.DebugUtilsMessageSeverityFlagsEXT, 
				messageTypes: vk.DebugUtilsMessageTypeFlagsEXT, 
				pCallbackData: ^vk.DebugUtilsMessengerCallbackDataEXT, 
				pUserData: rawptr) -> b32 {
					// We use the pUserData and cast it to context
					pContext := cast(^runtime.Context) pUserData
					context = pContext^
					context.logger = pContext.logger
					level: log.Level
	
					if .ERROR in messageSeverity do level = .Error 
					else if .WARNING in messageSeverity do level = .Warning
					else if .INFO in messageSeverity do level = .Info
					else do level = .Debug
					log.logf(level,"[Vulkan:%[0]v] %[1]v", level, pCallbackData.pMessage)
					return false
			},
			pUserData = pContext,
		}
		instanceCI.pNext = &debugMsgerCI
	}

    vkCheck(vk.CreateInstance(&instanceCI, nil, &instance))

    vk.load_proc_addresses_instance(instance)
	log.assert(vk.DestroyInstance != nil, "Failed to load Vulkan Instance API")

	when ODIN_DEBUG{
		vkCheck(vk.CreateDebugUtilsMessengerEXT(instance, &debugMsgerCI, nil, &debugMsg))
	}
	return instance, debugMsg
}
PickPhysicalDevice :: proc(deviceIdx : i32) -> 
(physicalDevice : vk.PhysicalDevice){

	/*
		IdeviceIdx is there to refactor for the user to be able to specify which gpu they want topick

		Get number of physical GPU, we can check through
		1. We call EnumeratePhysDev with nil, to get pure number of devices
	*/
	physDevCount : u32
	vkCheck(vk.EnumeratePhysicalDevices(vks.instance, &physDevCount, nil))
	log.assert(physDevCount > 0, " Did not find any suitable GPU.")
	physDevs := make([]vk.PhysicalDevice, physDevCount, context.temp_allocator)

	// 2. We pick the 1st one
	vkCheck(vk.EnumeratePhysicalDevices(vks.instance, &physDevCount, raw_data(physDevs)))
	physicalDevice = physDevs[1]

	deviceProperties : vk.PhysicalDeviceProperties2 ={ sType = .PHYSICAL_DEVICE_PROPERTIES_2}
	vk.GetPhysicalDeviceProperties2(physDevs[0], &deviceProperties)

	log.infof("Selected GPU: %v", ByteArrStr(&deviceProperties.properties.deviceName))

	return physicalDevice
}
CreateDevice :: proc(){

	queueFamilyCount : u32
	vk.GetPhysicalDeviceQueueFamilyProperties(vks.physDevice, &queueFamilyCount, nil)

	queueFamilies := make([]vk.QueueFamilyProperties, queueFamilyCount, context.temp_allocator)
	vk.GetPhysicalDeviceQueueFamilyProperties(vks.physDevice, &queueFamilyCount, raw_data(queueFamilies))

	vks.queueIdx = 99999
	for queue, I in queueFamilies {
		hasGraphics := .GRAPHICS in queue.queueFlags
		hasPresenting : b32
		hasCompute := .COMPUTE in queue.queueFlags
		vkCheck(vk.GetPhysicalDeviceSurfaceSupportKHR(vks.physDevice, u32(I), vks.surface, &hasPresenting))
		
		if hasGraphics && hasPresenting && hasCompute{
			vks.queueIdx = u32(I)
			break
		}
	}
	log.assert(vks.queueIdx != 99999, "No suitable GPU devices found.")

	queuePriority := f32(1) //array of priorities

	queueCI := []vk.DeviceQueueCreateInfo{
		{
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = vks.queueIdx,
			queueCount = 1,
			pQueuePriorities = &queuePriority,
		},
	}
	deviceExtensions := []cstring{
		vk.KHR_SWAPCHAIN_EXTENSION_NAME,
	}

	enabled12VkFeatures := &vk.PhysicalDeviceVulkan12Features{
		sType = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		descriptorIndexing = true,
		descriptorBindingPartiallyBound = true,
		descriptorBindingStorageBufferUpdateAfterBind = true,
		descriptorBindingSampledImageUpdateAfterBind = true,
		descriptorBindingStorageImageUpdateAfterBind = true,
		runtimeDescriptorArray 	= true,
		scalarBlockLayout = true,
		//bufferDeviceAddress 	= true,
	}
	enabled13VkFeatures := &vk.PhysicalDeviceVulkan13Features{
		sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		pNext = enabled12VkFeatures,
		dynamicRendering 	= true,
		maintenance4 		= true, // get rid of the shader warning 
		synchronization2 = true,
	}
	enabled10VkFeatures := &vk.PhysicalDeviceFeatures{
		shaderStorageImageExtendedFormats = true,
	}
	deviceCI := vk.DeviceCreateInfo {
		sType = .DEVICE_CREATE_INFO,
		pNext = enabled13VkFeatures,
		queueCreateInfoCount  	= u32(len(queueCI)),
		pQueueCreateInfos 	  	= raw_data(queueCI),
		enabledExtensionCount 	= u32(len(deviceExtensions)),
		ppEnabledExtensionNames = raw_data(deviceExtensions),
		pEnabledFeatures 		= enabled10VkFeatures,
	}
	vkCheck(vk.CreateDevice(vks.physDevice, &deviceCI, nil, &vks.device))
	vk.load_proc_addresses_device(vks.device)

	vk.GetPhysicalDeviceMemoryProperties(vks.physDevice, &vks.memProperties)

	vk.GetDeviceQueue(vks.device, vks.queueIdx, 0, &vks.queue)
}
CreateSwapchain :: proc(width, height : u32, oldSwapchain : vk.SwapchainKHR){

	surfaceCapab : vk.SurfaceCapabilitiesKHR
	vkCheck(vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(vks.physDevice, 
		vks.surface, &surfaceCapab))

	//vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(physicalDevice, suface,)
	//surfaceCapab.supportedCompositeAlpha
	
	/*							Image Count
		We want 2 images for our swapchain, for minimal input lag,
	*/
	imageCount : u32 = max(NUM_SWAPCHAIN_IMAGES, surfaceCapab.minImageCount)
	//	If maxImage not 0, get minimal from prev value and maximages, we need only 3
	if surfaceCapab.maxImageCount != 0 do imageCount = min(imageCount, surfaceCapab.maxImageCount)
	// SHORTCUT: we should check the device supported formats
	/*
		"On Wayland this has the special value 0xFFFFFFFF, 
		which indicate that the surface size will basically be determined by the size of the surface"
	*/
	swapchainExtent := surfaceCapab.currentExtent
	if surfaceCapab.currentExtent.width == 0xFFFFFFFF {
	    swapchainExtent = { width = u32(width), height = u32(height) }
	}
	/*							Present Mode
		Mailbox is best present mode but the power draw is terrible on it, 
		FIFO is good all around, low power draw but not the best swapchain exchange speed
	*/


	swapchainCI := vk.SwapchainCreateInfoKHR{
		sType 			= .SWAPCHAIN_CREATE_INFO_KHR,
		surface 		= vks.surface,
		minImageCount 	= imageCount,
		imageFormat 	= vks.swapchain.format,
		imageColorSpace = .COLORSPACE_SRGB_NONLINEAR,
		imageExtent 	= {swapchainExtent.width, swapchainExtent.height},
		imageArrayLayers= 1,
		imageUsage 		= {.COLOR_ATTACHMENT,.TRANSFER_SRC},
		preTransform 	= {.IDENTITY},
		compositeAlpha 	= {.OPAQUE},
		presentMode 	= .FIFO_RELAXED,
		clipped 		= true,
	}
	if oldSwapchain != 0{
		swapchainCI.oldSwapchain = oldSwapchain
	}

	vkCheck(vk.CreateSwapchainKHR(vks.device, &swapchainCI, nil, &vks.swapchain.handle))

	swapchainImageCount : u32 
	vkCheck(vk.GetSwapchainImagesKHR(vks.device, vks.swapchain.handle, 
		&swapchainImageCount, nil))
	
	vks.swapchain.images = make([]vk.Image, swapchainImageCount)
	vks.swapchain.imageViews = make([]vk.ImageView, swapchainImageCount)
	vkCheck(vk.GetSwapchainImagesKHR(vks.device, vks.swapchain.handle, 
		&swapchainImageCount, raw_data(vks.swapchain.images)))
	vks.swapchain.presentSemaphore = make ([]vk.Semaphore, swapchainImageCount)
	
	for &imageView,I in vks.swapchain.imageViews{
		imageView = ImageViewCreate(vks.swapchain.images[I], vks.swapchain.format)
		vks.swapchain.presentSemaphore[I] = CreateSemaphore()
	}
}
ResizeSwapchain :: proc (){
	vkCheck(vk.DeviceWaitIdle(vks.device))
	surfaceCaps : vk.SurfaceCapabilitiesKHR
	vkCheck(vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(vks.physDevice, 
		vks.surface, &surfaceCaps))
	newWidth := surfaceCaps.currentExtent.width
	newHeight := surfaceCaps.currentExtent.height


	if newWidth == 0 || newHeight == 0 do return
	vks.surfaceSize.x	= f32(newWidth)
	vks.surfaceSize.y = f32(newHeight)

	oldSwapchain := vks.swapchain	

	CreateSwapchain(newWidth, newHeight, oldSwapchain.handle)
	vkCheck(vk.DeviceWaitIdle(vks.device))

	for &frame, I in vks.frames{
		vk.DestroySemaphore(vks.device, frame.acquireSemaphore, nil)
		frame.acquireSemaphore = CreateSemaphore()
	}
	
	DestroySwapchain(&oldSwapchain)

}
DestroySwapchain :: proc(oldSwapchain : ^HVK_SWAPCHAIN){
	for imageView, I in oldSwapchain.imageViews{
		vk.DestroyImageView(vks.device, imageView, nil)
		vk.DestroySemaphore(vks.device, oldSwapchain.presentSemaphore[I], nil)
	}
	vk.DestroySwapchainKHR(vks.device, oldSwapchain.handle, nil)
}
PickSwapchainFormat :: proc() -> (format : vk.Format){
	// TODO This shit is hacky!!!
	format = .B8G8R8A8_SRGB
 	return format
}

CreateSemaphore :: proc() -> (semaphore : vk.Semaphore){
	semaphoreCI := vk.SemaphoreCreateInfo{
		sType = .SEMAPHORE_CREATE_INFO,
	}
	vkCheck(vk.CreateSemaphore(vks.device, &semaphoreCI, nil, &semaphore))
	return semaphore

}
CreateCommandPool :: proc(familyIndex: u32, flags: vk.CommandPoolCreateFlags) -> 
(cmdPool: vk.CommandPool){
	cmdPoolCI := vk.CommandPoolCreateInfo{
		sType = .COMMAND_POOL_CREATE_INFO,
		flags = flags,
		queueFamilyIndex = familyIndex,
	}

	vkCheck(vk.CreateCommandPool(vks.device, &cmdPoolCI, nil, &cmdPool))
	return cmdPool
}

//------------------------------------------------------------------------------
//                                   Shaders
//------------------------------------------------------------------------------
LoadShader :: proc(path : string) -> (shaderMod :vk.ShaderModule){
	code, err := os.read_entire_file(path, context.temp_allocator)
	log.assertf(err == nil, "Failed loading a shader %[0]v, %[1]v", path, err) 
	
	shaderModuleCI := vk.ShaderModuleCreateInfo{
		sType 	= .SHADER_MODULE_CREATE_INFO,
		codeSize= len(code), 
		pCode 	= raw_data(slice.reinterpret([]u32, code)),
	}
	vkCheck(vk.CreateShaderModule(vks.device, &shaderModuleCI, nil, &shaderMod))

	return shaderMod
}
//------------------------------------------------------------------------------
//                                    Memory
//------------------------------------------------------------------------------
SelectMemoryType :: proc (memTypeBits : u32, flags : vk.MemoryPropertyFlags) -> 
(memType : u32){
	memType = ~u32(0)
	memProperties := vks.memProperties 
	for I in 0..<memProperties.memoryTypeCount{
		if (memTypeBits & (1 << I)) != 0 && (memProperties.memoryTypes[I].propertyFlags & flags ) == flags {
			memType = I
			break
		}
	}
	if memType == ~u32(0){log.error("No compatible memory type found")}
	return
}
//------------------------------------------------------------------------------
//                                    Images
//------------------------------------------------------------------------------
ImageBarrier :: proc(image : vk.Image, srcAccessMask,  dstAccessMask: vk.AccessFlags, 
oldLayout, newLayout : vk.ImageLayout)-> (barrier : vk.ImageMemoryBarrier) {
	barrier = {
		sType 			= .IMAGE_MEMORY_BARRIER,
		srcAccessMask 	= srcAccessMask,
		dstAccessMask 	= dstAccessMask,
		oldLayout 		= oldLayout,
		newLayout 		= newLayout,
		srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		image 				= image,
		subresourceRange = {
			aspectMask = {.COLOR},
			levelCount = vk.REMAINING_MIP_LEVELS,
			layerCount = vk.REMAINING_ARRAY_LAYERS,
		},
	}
	return barrier
}
ImageClear :: proc(imgIdx: u32){
	if len(vks.imgs)-1 >= int(imgIdx){
		append(&vks.imgsToClear, imgIdx)
	}
}
ImageCreate :: proc (width, height: u32, format : vk.Format) ->
(imgIdx: u32) {

	mipLevels 	: u32 = 3
	arrayLayers : u32 = 1

	imageCI := vk.ImageCreateInfo {
		sType 					= .IMAGE_CREATE_INFO,
		imageType 			= .D2,
		format 					= format,
		extent 					= {width, height, 1},
		mipLevels 			= mipLevels,
		arrayLayers 		= arrayLayers,
		samples 				= {._1},
		tiling 					= .OPTIMAL,
		usage 					= {.COLOR_ATTACHMENT, .SAMPLED, .STORAGE, .TRANSFER_DST},
		initialLayout 	= .UNDEFINED,
	}

	image : vk.Image
	result : HVK_IMAGE_SET 
	result.size = {width,height}
	vkCheck(vk.CreateImage(vks.device, &imageCI, nil, &image))

	memRequirements : vk.MemoryRequirements
	vk.GetImageMemoryRequirements(vks.device, image, &memRequirements)

	memoryTypeIndex := SelectMemoryType(memRequirements.memoryTypeBits, {.DEVICE_LOCAL})

	allocateInfo := vk.MemoryAllocateInfo{
		sType 			= .MEMORY_ALLOCATE_INFO,
		allocationSize 	= memRequirements.size,
		memoryTypeIndex = memoryTypeIndex,
	} 
	mem : vk.DeviceMemory
	vkCheck(vk.AllocateMemory(vks.device, &allocateInfo, nil, &mem))
	vkCheck(vk.BindImageMemory(vks.device, image, mem, 0))

	result.imageView = ImageViewCreate(image, format)
	result.handle = image
	descImageI := vk.DescriptorImageInfo{
		imageView 	= result.imageView,
		imageLayout = .GENERAL}

	imgIdx = u32(len(vks.imgs))
	descWriteStorage := vk.WriteDescriptorSet{
		sType 					= .WRITE_DESCRIPTOR_SET,
		dstSet 					= vks.descSet,
		dstBinding 			= 1,
		descriptorCount = 1,
		dstArrayElement = imgIdx,
		descriptorType 	= .STORAGE_IMAGE,
		pImageInfo 			= &descImageI,}
	descWriteSampler := vk.WriteDescriptorSet{
		sType 					= .WRITE_DESCRIPTOR_SET,
		dstSet 					= vks.descSet,
		dstBinding 			= 2,
		descriptorCount = 1,
		dstArrayElement = imgIdx,
		descriptorType 	= .COMBINED_IMAGE_SAMPLER,
		pImageInfo 			= &descImageI,}
	
	writeDescSets := [2]vk.WriteDescriptorSet{ descWriteStorage, descWriteSampler}
	vk.UpdateDescriptorSets(vks.device, 2, &writeDescSets[0], 0, nil)
	append(&vks.imgs, result)

	pool := vks.frames[0].cmdPool
	cmdAI := vk.CommandBufferAllocateInfo{
		sType = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool = pool, level = .PRIMARY, commandBufferCount = 1,
	}
	cmd: vk.CommandBuffer
	vkCheck(vk.AllocateCommandBuffers(vks.device, &cmdAI, &cmd))
	defer vk.FreeCommandBuffers(vks.device, pool, 1, &cmd)

	cmdBI := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	vkCheck(vk.BeginCommandBuffer(cmd, &cmdBI))

	b := ImageBarrier(image, {}, {.SHADER_READ, .SHADER_WRITE, .TRANSFER_WRITE}, .UNDEFINED, .GENERAL)
	vk.CmdPipelineBarrier(cmd, {.TOP_OF_PIPE}, {.ALL_COMMANDS}, {}, 0, nil, 0, nil, 1, &b)

	color := vk.ClearColorValue{}
	subRange := vk.ImageSubresourceRange{
		aspectMask = {.COLOR},
		baseMipLevel = 0,
		levelCount = mipLevels,
		baseArrayLayer = 0,
		layerCount = arrayLayers,
	}
	vk.CmdClearColorImage(cmd, image, .GENERAL, &color, 1, &subRange)

	vkCheck(vk.EndCommandBuffer(cmd))
	submitI := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &cmd}
	vkCheck(vk.QueueSubmit(vks.queue, 1, &submitI, 0))
	vkCheck(vk.QueueWaitIdle(vks.queue))
		
	return imgIdx 
}

ImageLoad :: proc(path: cstring) -> u32{
	w,h, nrChannels : i32
	data := stbi.load(path, &w, &h, &nrChannels, 4)
	if data == nil {
		log.panicf("Cant load the image %v", path)
	}
	size := int(w * h * 4)
	buffer := BufferCreate(size, {.TRANSFER_SRC}, {.HOST_VISIBLE, .HOST_COHERENT})
	BufferCopyIntoMemory(data, size, buffer.mem)
	imgIdx := ImageCreate(u32(w),u32(h), .R8G8B8A8_UNORM)
	stbi.image_free(data)

	cmd : vk.CommandBuffer
	cmdCI := vk.CommandBufferAllocateInfo{
		sType 							= .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool 				= vks.frames[0].cmdPool,
		level 							= .PRIMARY,
		commandBufferCount 	= 1,
	}
	vkCheck(vk.AllocateCommandBuffers(vks.device, &cmdCI, &cmd))
	cmdBI := vk.CommandBufferBeginInfo{
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}
	vk.BeginCommandBuffer(cmd, &cmdBI)

	fromBarrier := vk.ImageMemoryBarrier{
		sType = .IMAGE_MEMORY_BARRIER,
		image = vks.imgs[imgIdx].handle,
		subresourceRange = {
			aspectMask = {.COLOR},
			baseMipLevel = 0,
			baseArrayLayer = 0,
			layerCount = 1,
			levelCount = 1,},
		oldLayout = .UNDEFINED,
		newLayout = .TRANSFER_DST_OPTIMAL,
	}
	vk.CmdPipelineBarrier(cmd,{.TOP_OF_PIPE},{.TRANSFER},{},0,nil,0,nil, 1,&fromBarrier)

	bufferIC := vk.BufferImageCopy{
		bufferOffset = 0, bufferRowLength = 0, bufferImageHeight = 0, 
		imageSubresource = {
			aspectMask = {.COLOR},
			mipLevel = 0,
			baseArrayLayer = 0,
			layerCount = 1,
		},
		imageOffset = {0, 0, 0},
		imageExtent = {u32(w), u32(h), 1},
	}
	vk.CmdCopyBufferToImage(cmd, buffer.handle, vks.imgs[imgIdx].handle, 
		.TRANSFER_DST_OPTIMAL, 1, &bufferIC)

	toBarrier := vk.ImageMemoryBarrier{
		sType = .IMAGE_MEMORY_BARRIER,
		image = vks.imgs[imgIdx].handle,
		subresourceRange = {
			aspectMask = {.COLOR},
			baseMipLevel = 0,
			baseArrayLayer = 0,
			layerCount = 1,
			levelCount = 1,},
		oldLayout = .TRANSFER_DST_OPTIMAL,
		newLayout = .SHADER_READ_ONLY_OPTIMAL,
		srcAccessMask = {.TRANSFER_WRITE},
		dstAccessMask = {.SHADER_READ},}
	vk.CmdPipelineBarrier(cmd, {.TRANSFER},{.COMPUTE_SHADER},{},0,nil,0,nil,1,&toBarrier)

	vkCheck(vk.EndCommandBuffer(cmd))

	submitInfo := vk.SubmitInfo{
		sType 							= .SUBMIT_INFO,
		commandBufferCount 	= 1,
		pCommandBuffers 		= &cmd,
	}
	vkCheck(vk.QueueSubmit(vks.queue, 1, &submitInfo, 0))
	vkCheck(vk.QueueWaitIdle(vks.queue))

	vk.FreeCommandBuffers(vks.device, vks.frames[0].cmdPool, 1, &cmd)
	vk.DestroyBuffer(vks.device, buffer.handle, nil)
	vk.FreeMemory(vks.device, buffer.mem, nil)


	return imgIdx
}
ImageLoadFromBuffer :: proc(buff: []u8) -> u32{
	w, h, ch : i32
	l := i32(len(buff))
	imgData := stbi.load_from_memory(raw_data(buff), l, &w, &h, &ch, 4)
	size := int(w * h * 4)
	//assert(len(buff) >= size, "pixel buffer smaller than w*h*ch")

	buffer := BufferCreate(size, {.TRANSFER_SRC}, {.HOST_VISIBLE, .HOST_COHERENT})
	BufferCopyIntoMemory(imgData, size, buffer.mem)
	imgIdx := ImageCreate(u32(w),u32(h), .R8G8B8A8_UNORM)

	cmd : vk.CommandBuffer
	cmdCI := vk.CommandBufferAllocateInfo{
		sType 							= .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool 				= vks.frames[0].cmdPool,
		level 							= .PRIMARY,
		commandBufferCount 	= 1,
	}
	vkCheck(vk.AllocateCommandBuffers(vks.device, &cmdCI, &cmd))
	cmdBI := vk.CommandBufferBeginInfo{
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}
	vk.BeginCommandBuffer(cmd, &cmdBI)

	fromBarrier := vk.ImageMemoryBarrier{
		sType = .IMAGE_MEMORY_BARRIER,
		image = vks.imgs[imgIdx].handle,
		subresourceRange = {
			aspectMask = {.COLOR},
			baseMipLevel = 0,
			baseArrayLayer = 0,
			layerCount = 1,
			levelCount = 1,},
		oldLayout = .UNDEFINED,
		newLayout = .TRANSFER_DST_OPTIMAL,
	}
	vk.CmdPipelineBarrier(cmd,{.TOP_OF_PIPE},{.TRANSFER},{},0,nil,0,nil, 1,&fromBarrier)

	bufferIC := vk.BufferImageCopy{
		bufferOffset = 0, bufferRowLength = 0, bufferImageHeight = 0, 
		imageSubresource = {
			aspectMask = {.COLOR},
			mipLevel = 0,
			baseArrayLayer = 0,
			layerCount = 1,
		},
		imageOffset = {0, 0, 0},
		imageExtent = {u32(w), u32(h), 1},
	}
	vk.CmdCopyBufferToImage(cmd, buffer.handle, vks.imgs[imgIdx].handle, 
		.TRANSFER_DST_OPTIMAL, 1, &bufferIC)

	toBarrier := vk.ImageMemoryBarrier{
		sType = .IMAGE_MEMORY_BARRIER,
		image = vks.imgs[imgIdx].handle,
		subresourceRange = {
			aspectMask = {.COLOR},
			baseMipLevel = 0,
			baseArrayLayer = 0,
			layerCount = 1,
			levelCount = 1,},
		oldLayout = .TRANSFER_DST_OPTIMAL,
		newLayout = .SHADER_READ_ONLY_OPTIMAL,
		srcAccessMask = {.TRANSFER_WRITE},
		dstAccessMask = {.SHADER_READ,},}
	vk.CmdPipelineBarrier(cmd, {.TRANSFER},{.COMPUTE_SHADER},{},0,nil,0,nil,1,&toBarrier)

	vkCheck(vk.EndCommandBuffer(cmd))

	submitInfo := vk.SubmitInfo{
		sType 							= .SUBMIT_INFO,
		commandBufferCount 	= 1,
		pCommandBuffers 		= &cmd,
	}
	vkCheck(vk.QueueSubmit(vks.queue, 1, &submitInfo, 0))
	vkCheck(vk.QueueWaitIdle(vks.queue))

	vk.FreeCommandBuffers(vks.device, vks.frames[0].cmdPool, 1, &cmd)
	vk.DestroyBuffer(vks.device, buffer.handle, nil)
	vk.FreeMemory(vks.device, buffer.mem, nil)


	return imgIdx
}
ImageViewCreate :: proc(image : vk.Image, format : vk.Format) -> (imageView : vk.ImageView){
	imageViewCI := vk.ImageViewCreateInfo{
		sType 	 = .IMAGE_VIEW_CREATE_INFO,
		image 	 = image,
		format 	 = format,
		viewType = .D2,
		subresourceRange = {
			aspectMask = {.COLOR},
			levelCount = 1,
			layerCount = 1,
		},}

	vkCheck(vk.CreateImageView(vks.device, &imageViewCI, nil, &imageView))
	return imageView
}
BufferCreate :: proc(size : int, usage: vk.BufferUsageFlags, 
	memPropsFlags: vk.MemoryPropertyFlags)-> (buffer : HVK_BUFFER_SET){
	if size <= 0 { 
		log.warn("Cant create buffer of size less than 0")
		return
	}

	deviceSize := vk.DeviceSize(size)
	buffer.size = deviceSize

	bufferCI := vk.BufferCreateInfo{
		sType 			= .BUFFER_CREATE_INFO,
		size 				= deviceSize,
		usage   		= usage,
		sharingMode = .EXCLUSIVE,
	}
	vkCheck(vk.CreateBuffer(vks.device, &bufferCI, nil, &buffer.handle))

	memReq: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(vks.device, buffer.handle, &memReq)

	memTypeIndex : = SelectMemoryType(memReq.memoryTypeBits, 
		memPropsFlags)
	memAllocI := vk.MemoryAllocateInfo{
		sType = .MEMORY_ALLOCATE_INFO,
		allocationSize = memReq.size,
		memoryTypeIndex = memTypeIndex,
	}
	vkCheck(vk.AllocateMemory(vks.device, &memAllocI, nil, &buffer.mem))
	vkCheck(vk.BindBufferMemory(vks.device, buffer.handle, buffer.mem, 0))

	return buffer
}
BufferCopyIntoMemory :: proc(src: rawptr, size: int, bufferMem: vk.DeviceMemory){
	if size <= 0 { 
		log.warn("Cant copy buffer of size 0 into the GPU memory")
		return}

	bufferSize := vk.DeviceSize(size)
	pData : rawptr
	vkCheck(vk.MapMemory(vks.device, bufferMem, 0, bufferSize, {}, &pData))
	runtime.mem_copy(pData, src, int(bufferSize))
	vk.UnmapMemory(vks.device, bufferMem)
}
BindlessUploadBuff :: proc(size: int, buff: rawptr) -> HVK_BUFFER_SET{
	if buff == nil do return {}

	b := BufferCreate(size, {.STORAGE_BUFFER}, {.HOST_VISIBLE, .HOST_COHERENT})
	BufferCopyIntoMemory(buff, size, b.mem)

	descBI := vk.DescriptorBufferInfo{
		b.handle,
		0,
		b.size,
	}
	descWrite := vk.WriteDescriptorSet{
		sType 					= .WRITE_DESCRIPTOR_SET,
		dstSet 					= vks.descSet,
		dstBinding 			= 0, //Write to the frst, and only binding
		descriptorCount = 1,
		descriptorType  = .STORAGE_BUFFER,
		pBufferInfo 		= &descBI,
	}
	vk.UpdateDescriptorSets(vks.device, 1, &descWrite, 0, nil)
 
 	return b
}
//------------------------------------------------------------------------------
//                                  Pipelines
//------------------------------------------------------------------------------
InitPipelines :: proc() {
	vks.defaultPipe 		= CreateGraphicsPipeline("ui.vert.spv", "ui.frag.spv")
	//vks.pipes[.Compute] = CreateComputePipeline("brush.comp.spv")
}

CreateGraphicsPipeline :: proc(vs,fs: string) -> (pipeline : vk.Pipeline) {
	shaderVS := LoadShader(vs)
	shaderFS := LoadShader(fs)

	pipelineCI := vk.GraphicsPipelineCreateInfo{
		sType = .GRAPHICS_PIPELINE_CREATE_INFO,
		renderPass = 0,
	}

	pipelineStages := []vk.PipelineShaderStageCreateInfo{
		{	sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.VERTEX},
			module = shaderVS,
			pName = "main",
		},
		{	sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.FRAGMENT},
			module = shaderFS,
			pName = "main",
		},
	}
	pipelineCI.stageCount = u32(len(pipelineStages))
	pipelineCI.pStages = raw_data(pipelineStages[:])
	//-------------------------------------------------------------------------
	//                          INPUT ASSEMBLER
	//                 VAO, VBO and all that OpenGl Jazz
	//-------------------------------------------------------------------------
	vertBind := vk.VertexInputBindingDescription{
		binding = 0, stride = u32(size_of(HVK_VERTEX)), 
		inputRate = .VERTEX}
	vertAttrib :=  [?]vk.VertexInputAttributeDescription{
		{ location = 0, binding = 0, format =	.R32G32_SFLOAT, 			offset = u32(offset_of(HVK_VERTEX, pos))},
		{ location = 1, binding = 0, format =	.R32G32_SFLOAT, 			offset = u32(offset_of(HVK_VERTEX, uv))},
		{ location = 2, binding = 0, format =	.R32G32B32_SFLOAT,		offset = u32(offset_of(HVK_VERTEX, color))},
		{ location = 3, binding = 0, format =	.R32_SFLOAT,					offset = u32(offset_of(HVK_VERTEX, alpha))},
		{ location = 4, binding = 0, format =	.R32G32_SFLOAT, 			offset = u32(offset_of(HVK_VERTEX, screenS))},
		{ location = 5, binding = 0, format =	.R32_UINT, 						offset = u32(offset_of(HVK_VERTEX, imgIdx))},
		{ location = 6, binding = 0, format =	.R32_UINT, 						offset = u32(offset_of(HVK_VERTEX, type))},
	}
	vertexInputCI := vk.PipelineVertexInputStateCreateInfo{ 
		sType = .PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
		vertexBindingDescriptionCount 	= 1,
		pVertexBindingDescriptions 		= &vertBind,
		vertexAttributeDescriptionCount = u32(len(vertAttrib)),
		pVertexAttributeDescriptions  	= raw_data(vertAttrib[:]),
		}
	pipelineCI.pVertexInputState = &vertexInputCI

	inputAssemblyCI := vk.PipelineInputAssemblyStateCreateInfo{
		sType = .PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
		topology = .TRIANGLE_LIST,
	}
	pipelineCI.pInputAssemblyState = &inputAssemblyCI
	//-------------------------------------------------------------------------
	//                               Viewport
	//-------------------------------------------------------------------------
	viewportStateCI := vk.PipelineViewportStateCreateInfo{
		sType 			= .PIPELINE_VIEWPORT_STATE_CREATE_INFO,
		viewportCount 	= 1,
		scissorCount 	= 1,
	}
	pipelineCI.pViewportState = &viewportStateCI

	//-------------------------------------------------------------------------
	//                              DRAW MODE
	//-------------------------------------------------------------------------
	rasterizationStateCI := vk.PipelineRasterizationStateCreateInfo{
		sType 			= .PIPELINE_RASTERIZATION_STATE_CREATE_INFO, 
		polygonMode = .FILL,
		lineWidth 	= 1,
	}
	pipelineCI.pRasterizationState = &rasterizationStateCI
	//-------------------------------------------------------------------------
	//                             COLOR BLEND
	//-------------------------------------------------------------------------
	colorAttachmentState := vk.PipelineColorBlendAttachmentState{ 
		colorWriteMask 	= {.R,.G,.B,.A},
		blendEnable 	= true,

		srcColorBlendFactor = .ONE,
  	dstColorBlendFactor = .ONE_MINUS_SRC_ALPHA,
  	colorBlendOp        = .ADD,

  	srcAlphaBlendFactor = .ONE,
  	dstAlphaBlendFactor = .ONE_MINUS_SRC_ALPHA,
  	alphaBlendOp        = .ADD,
	}
	colorBlendStateCI := vk.PipelineColorBlendStateCreateInfo{ 
		sType = .PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
		attachmentCount = 1,
		pAttachments = &colorAttachmentState,
	}
	pipelineCI.pColorBlendState = &colorBlendStateCI
	//-------------------------------------------------------------------------
	//                            Dynamic State
	//-------------------------------------------------------------------------
	dynamicStates := []vk.DynamicState{.VIEWPORT, .SCISSOR}

	dynamicStateCI := vk.PipelineDynamicStateCreateInfo{
		sType 				= .PIPELINE_DYNAMIC_STATE_CREATE_INFO,
		dynamicStateCount 	= u32(len(dynamicStates)),
		pDynamicStates 		= raw_data(dynamicStates),
	}
	pipelineCI.pDynamicState 	= &dynamicStateCI
	//-------------------------------------------------------------------------
	//                          Dynamic Rendering
	//-------------------------------------------------------------------------
	dynPipelineCI := vk.PipelineRenderingCreateInfo{
		sType = .PIPELINE_RENDERING_CREATE_INFO,
		colorAttachmentCount 	= 1,
		pColorAttachmentFormats = &vks.swapchain.format,
	}
	pipelineCI.pNext = &dynPipelineCI
	//-------------------------------------------------------------------------
	//                            Multisampling
	//-------------------------------------------------------------------------
	multisampleStateCI := vk.PipelineMultisampleStateCreateInfo{
		sType                = .PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
		rasterizationSamples = {._1},
   }
   pipelineCI.pMultisampleState = &multisampleStateCI
   //-------------------------------------------------------------------------

	pipelineCI.layout = vks.pipeLayout
	vkCheck(vk.CreateGraphicsPipelines(vks.device, 0, 1, 
		&pipelineCI, nil, &pipeline ))

	return pipeline
}
CreateComputePipeline :: proc(path: string) -> 
(pipeline : vk.Pipeline){
	shaderMod := LoadShader(path)
	
	pipeCI := vk.ComputePipelineCreateInfo{
		sType = .COMPUTE_PIPELINE_CREATE_INFO,
		stage = { sType = .PIPELINE_SHADER_STAGE_CREATE_INFO, 
		stage = {.COMPUTE},
		module = shaderMod,
		pName = "main"},
		layout = vks.pipeLayout,
	}

	vkCheck(vk.CreateComputePipelines(vks.device, 0, 1, &pipeCI, nil, &pipeline))
	return pipeline

}
HotReload :: proc(inVks: ^HVK_STATE){
  vks = inVks
  vk.load_proc_addresses_global(GetInstanceProcAddr())
  vk.load_proc_addresses_instance(vks.instance)
  vk.load_proc_addresses_device(vks.device)

  vk.DeviceWaitIdle(vks.device)
	vk.DestroyPipeline(vks.device, vks.defaultPipe, nil)

	InitPipelines()
}
UpdateConstants :: proc(p: rawptr){
	runtime.mem_copy(&vks.pcBuff[0], p, int(vks.pcSize))
}

BeginRender :: proc() -> bool{
	frame := vks.frames[vks.frameIdx]
	
	vkCheck(vk.WaitForFences(vks.device, 1, &frame.fence, true, max(u64)))
	result := vk.AcquireNextImageKHR(
		vks.device,
		vks.swapchain.handle, 
		max(u64), 
		frame.acquireSemaphore, 
		0,
		&vks.imageIdx,
	)
	#partial switch result{
	case .SUBOPTIMAL_KHR:
		ResizeSwapchain()
		return false
	case .ERROR_OUT_OF_DATE_KHR:
		ResizeSwapchain()
		return false
	case .ERROR_SURFACE_LOST_KHR:
	ResizeSwapchain()
		return false
	}

	vkCheck(result)
	vkCheck(vk.ResetFences(vks.device, 1, &frame.fence))

	clear(&vks.pipeBuff.verts)
	clear(&vks.pipeBuff.indices)
	clear(&vks.pipesComp)
	clear(&vks.imgsToClear)

	return true
}
DispatchCompute :: proc(comp: vk.Pipeline, groupX, groupY, groupZ:u32){
	if comp != 0 {
		append(&vks.pipesComp, HVK_COMPUTE_DISPATCH{comp, groupX, groupY, groupZ})

	} 

}
EndRender :: proc(){

	frame := vks.frames[vks.frameIdx]

	size : int = (len(vks.pipeBuff.verts) * size_of(HVK_VERTEX))
	BufferCopyIntoMemory(raw_data(vks.pipeBuff.verts), size, vks.pipeBuff.vertsBuffer.mem)

	size = len(vks.pipeBuff.indices) * size_of(u32)
	BufferCopyIntoMemory(raw_data(vks.pipeBuff.indices), size, vks.pipeBuff.indicesBuffer.mem)

	vkCheck(vk.ResetCommandPool(vks.device, frame.cmdPool, {}))
	commandBufferBI := vk.CommandBufferBeginInfo{
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}
	cmd := frame.cmdBuff
	vkCheck(vk.BeginCommandBuffer(frame.cmdBuff, &commandBufferBI))
	vk.CmdBindDescriptorSets(cmd, .COMPUTE, vks.pipeLayout, 0, 1, &vks.descSet, 0, nil)
	vk.CmdBindDescriptorSets(cmd, .GRAPHICS, vks.pipeLayout, 0, 1, &vks.descSet, 0, nil)
	vk.CmdPushConstants(cmd, vks.pipeLayout, {.VERTEX, .FRAGMENT, .COMPUTE}, 0, 
		vks.pcSize, &vks.pcBuff[0])

	if len(vks.imgsToClear) > 0 {
		prevFrame := vk.MemoryBarrier{
			sType = .MEMORY_BARRIER,
			srcAccessMask = {.SHADER_WRITE},
			dstAccessMask = {.TRANSFER_WRITE},
		}
		vk.CmdPipelineBarrier(cmd, {.COMPUTE_SHADER, .FRAGMENT_SHADER}, {.TRANSFER},
		{}, 1, &prevFrame, 0, nil, 0, nil)
		
		col := vk.ClearColorValue{}
		range := vk.ImageSubresourceRange{aspectMask = {.COLOR}, levelCount = 1, layerCount = 1}
		for imgIdx in vks.imgsToClear{
			vk.CmdClearColorImage(cmd, vks.imgs[imgIdx].handle, .GENERAL , &col, 1, &range)

		}
		after := vk.MemoryBarrier{
			sType         = .MEMORY_BARRIER,
			srcAccessMask = {.TRANSFER_WRITE},
			dstAccessMask = {.SHADER_READ, .SHADER_WRITE},
		}
		vk.CmdPipelineBarrier(cmd, {.TRANSFER}, {.COMPUTE_SHADER},
			{}, 1, &after, 0, nil, 0, nil)
	}
	if true do SwapchainGetPixels({400,400})

	if len(vks.pipesComp) > 0 {
		computeBarrier := vk.MemoryBarrier2{
	    sType = .MEMORY_BARRIER_2,
	    srcAccessMask = {.SHADER_WRITE},
	    dstAccessMask = {.SHADER_READ},

	    srcStageMask = {.COMPUTE_SHADER},
	    dstStageMask = {.FRAGMENT_SHADER},
		}
		vk.CmdPipelineBarrier2(
	    cmd,
	    &vk.DependencyInfo{
	    	sType = .DEPENDENCY_INFO,
	    	memoryBarrierCount = 1,
	    	pMemoryBarriers = &computeBarrier,
	    },
		)
		for c in vks.pipesComp{
			vk.CmdBindPipeline(cmd, .COMPUTE, c.pipe)
			
			workGroupS : u32 = 32

			vk.CmdDispatch(cmd, c.groupX, c.groupY, c.groupZ)
		}
	}
	
	clearColor := vk.ClearValue{}
	clearColor.color.float32 = BACKGROUND_COLOR

	renderAttachmentI := vk.RenderingAttachmentInfoKHR{
		sType 		= .RENDERING_ATTACHMENT_INFO,
		imageView  	= vks.swapchain.imageViews[vks.imageIdx],
		imageLayout = .COLOR_ATTACHMENT_OPTIMAL,
		loadOp  		= .CLEAR,
		storeOp 		= .STORE,
		clearValue 	= clearColor,
	}
	renderI := vk.RenderingInfo{
		sType = .RENDERING_INFO,
		renderArea = {extent = {u32(vks.surfaceSize.x), u32(vks.surfaceSize.y)}},
		layerCount = 1, colorAttachmentCount = 1, pColorAttachments = &renderAttachmentI,
	}
	beginBarrier := ImageBarrier(
		vks.swapchain.images[vks.imageIdx],
		{},
		{.COLOR_ATTACHMENT_WRITE},
		.UNDEFINED,
		.COLOR_ATTACHMENT_OPTIMAL,
	)
	vk.CmdPipelineBarrier(
		cmd,
		{.TOP_OF_PIPE},
		{.COLOR_ATTACHMENT_OUTPUT},
		{},
		0, nil, 0, nil, 1,
		pImageMemoryBarriers = &beginBarrier,
	)
	
	vk.CmdBeginRendering(cmd, &renderI)
	/*	We flip the Y, as default vulkan top of the screen is -y, and bottom +y, we want reverse
	  	We make the bottom of the Y be at the top of the screen,
	  	and top of the screen be -Y, 
	*/
	viewport := vk.Viewport{
		x = 0, y = 0, width = vks.surfaceSize.x,
		height = vks.surfaceSize.y, maxDepth = 1.0,
	}
	scissor := vk.Rect2D{offset ={0,0}, extent = {u32(vks.surfaceSize.x), u32(vks.surfaceSize.y)}}
	vk.CmdSetViewport(cmd, 0, 1, &viewport)
	vk.CmdSetScissor( cmd, 0, 1, &scissor)

	offset: vk.DeviceSize = 0
	// Draw UI rects
	vk.CmdBindPipeline(cmd, .GRAPHICS, vks.defaultPipe)
	vk.CmdBindVertexBuffers(cmd, 0, 1, &vks.pipeBuff.vertsBuffer.handle, &offset)
	vk.CmdBindIndexBuffer(cmd, vks.pipeBuff.indicesBuffer.handle , 0, .UINT32)
	vk.CmdDrawIndexed(cmd, u32(len(vks.pipeBuff.indices)), 1, 0, 0, 0)

	vk.CmdEndRendering(cmd)
	
	renderEndBarrier := ImageBarrier(
		vks.swapchain.images[vks.imageIdx],
		{.COLOR_ATTACHMENT_WRITE},
		{},
		.COLOR_ATTACHMENT_OPTIMAL,
		.PRESENT_SRC_KHR,)
	vk.CmdPipelineBarrier(
		cmd, 
		{.COLOR_ATTACHMENT_OUTPUT},
		{.BOTTOM_OF_PIPE},
		{.BY_REGION},
		0,nil,0,nil,1,
		pImageMemoryBarriers = &renderEndBarrier,
	)
	vkCheck(vk.EndCommandBuffer(cmd))	


	submitInfo := vk.SubmitInfo {
		sType 							= .SUBMIT_INFO,
		waitSemaphoreCount 	= 1,
		pWaitSemaphores 		= &frame.acquireSemaphore,
		pWaitDstStageMask 	= &vk.PipelineStageFlags{.COLOR_ATTACHMENT_OUTPUT},
		commandBufferCount 	= 1,
		pCommandBuffers 		= &cmd,
		signalSemaphoreCount= 1,
		pSignalSemaphores 	= &vks.swapchain.presentSemaphore[vks.imageIdx],
	}
	vk.QueueSubmit(vks.queue, 1, &submitInfo, frame.fence)
	presentCI := vk.PresentInfoKHR{
		sType 				= .PRESENT_INFO_KHR,
		waitSemaphoreCount 	= 1,
		pWaitSemaphores 	= &vks.swapchain.presentSemaphore[vks.imageIdx],
		swapchainCount 		= 1,
		pSwapchains 		= &vks.swapchain.handle,
		pImageIndices 		= &vks.imageIdx,
	}
	result := vk.QueuePresentKHR(vks.queue, &presentCI) 
	if result == .SUBOPTIMAL_KHR || result == .ERROR_OUT_OF_DATE_KHR{
		ResizeSwapchain()
		return
	}
	vks.frameIdx = (vks.frameIdx+1) % NUM_FRAMES_IN_FLIGHT 
}
SwapchainGetPixels :: proc(pos: [2]f32){

		buffImgCopy := vk.BufferImageCopy{
			bufferOffset = {},
			bufferRowLength 	= 1,
			bufferImageHeight = 1,
			imageSubresource  = {	aspectMask = {.COLOR},
				layerCount = 1,
			},
			imageOffset = {i32(pos.x), i32(pos.y), 0},
		}
}
