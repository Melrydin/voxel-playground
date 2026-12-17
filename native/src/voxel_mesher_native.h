#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>

class VoxelMesherNative : public godot::RefCounted {
    GDCLASS(VoxelMesherNative, godot::RefCounted)

  protected:
    static void _bind_methods();

  public:
    static godot::String version();
    static godot::Dictionary build_overworld_columns(const godot::Rect2i &area, const godot::Dictionary &options,
                                                     const godot::Dictionary &tables, const godot::Dictionary &noises);
    static godot::Dictionary build_arrays(const godot::PackedByteArray &padded, const godot::PackedByteArray &chunk,
                                          const godot::Dictionary &palette, const godot::Dictionary &faces,
                                          double voxel_size);
    static godot::Dictionary build_arrays_from_neighbours(const godot::Array &neighbours,
                                                          const godot::Dictionary &palette,
                                                          const godot::Dictionary &faces, double voxel_size);
    static godot::Dictionary build_packed(const godot::PackedByteArray &padded, const godot::PackedByteArray &chunk,
                                          const godot::Dictionary &palette, const godot::Dictionary &faces);
};
