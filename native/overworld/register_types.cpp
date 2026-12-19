#include "overworld_columns.h"
#include <godot_cpp/godot.hpp>
using namespace godot;
void OverworldColumnsNative::_bind_methods() {
    ClassDB::bind_static_method("OverworldColumnsNative",
                                D_METHOD("build_overworld_columns", "area", "options", "tables", "noises"),
                                &OverworldColumnsNative::build_overworld_columns);
}
static void initialize(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        GDREGISTER_CLASS(OverworldColumnsNative);
    }
}

static void terminate(ModuleInitializationLevel) {}

extern "C" GDExtensionBool GDE_EXPORT overworld_init(GDExtensionInterfaceGetProcAddress get_proc_address,
                                                     GDExtensionClassLibraryPtr library,
                                                     GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize);
    init.register_terminator(terminate);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
