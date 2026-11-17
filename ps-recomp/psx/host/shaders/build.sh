#!/bin/sh
# Compile the host compositor shader (glslc from the Vulkan SDK).
cd "$(dirname "$0")"
glslc -O --target-env=vulkan1.3 canvas.comp -o canvas.comp.spv
