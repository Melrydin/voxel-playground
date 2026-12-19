#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>

class OverworldColumnsNative : public godot::RefCounted {
    GDCLASS(OverworldColumnsNative, godot::RefCounted)

  protected:
    static void _bind_methods();

  public:
    static godot::Dictionary build_overworld_columns(const godot::Rect2i &area, const godot::Dictionary &options,
                                                     const godot::Dictionary &tables, const godot::Dictionary &noises);
};
