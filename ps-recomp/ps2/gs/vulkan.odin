// GS-only Vulkan pieces on top of core's device layer (core/vulkan.odin):
// the optional swapchain.
package ps2_gs

import vk "vendor:vulkan"
import "ps:core"

// (Re)create the swapchain at the surface's current size (core).
@(private)
swap_create :: proc() {
	core.vk_swap_create(false)
}
