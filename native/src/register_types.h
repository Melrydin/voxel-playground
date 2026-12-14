#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>

class VoxelMesherNative : public godot::RefCounted {
    GDCLASS(VoxelMesherNative, godot::RefCounted)

  protected:
    static void _bind_methods();

  public:
    static godot::String version();
};
