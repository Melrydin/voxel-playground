#pragma once

#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

extern "C" GDExtensionBool GDE_EXPORT voxel_native_init(GDExtensionInterfaceGetProcAddress get_proc_address,
                                                        GDExtensionClassLibraryPtr library,
                                                        GDExtensionInitialization *initialization);
