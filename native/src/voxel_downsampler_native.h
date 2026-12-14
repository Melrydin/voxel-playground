#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>

class VoxelDownsamplerNative : public godot::RefCounted {
    GDCLASS(VoxelDownsamplerNative, godot::RefCounted)

  protected:
    static void _bind_methods();

  public:
    static godot::Dictionary downsample_chunks(const godot::Dictionary &chunks, const godot::Vector3i &pivot,
                                               const godot::PackedByteArray &hidden_flags, int threshold);
};
