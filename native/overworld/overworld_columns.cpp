#include "overworld_columns.h"

#include <godot_cpp/classes/fast_noise_lite.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/templates/hash_map.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

using namespace godot;

namespace {

constexpr int SIZE = 32;
constexpr int MASK = SIZE - 1;

uint32_t mix(uint32_t value) {
    value = (value ^ (value >> 16)) * 0x45D9F3Bu;
    value = (value ^ (value >> 16)) * 0x45D9F3Bu;
    return value ^ (value >> 16);
}

uint32_t column_hash(uint32_t seed, int x, int z, uint32_t salt) {
    const uint32_t salted_seed = mix(seed * 83492791u ^ salt * 2654435761u);
    const uint32_t column = mix(salted_seed ^ uint32_t(x) * 73856093u);
    return mix(column ^ uint32_t(z) * 19349663u) & 0x7fffffffu;
}

double smoothstep(double from, double to, double value) {
    const double position = std::clamp((value - from) / (to - from), 0.0, 1.0);
    return position * position * (3.0 - 2.0 * position);
}

struct Materials {
    uint8_t meadow_dark;
    uint8_t meadow_mid;
    uint8_t meadow_light;
    uint8_t undergrowth;
    uint8_t undergrowth_light;
    uint8_t grass_tuft;
    std::array<uint8_t, 4> flowers;
    uint8_t water;
    uint8_t water_deep;
    uint8_t trail_earth;
    uint8_t trail_earth_dark;
    uint8_t trail_earth_light;
    uint8_t trail_pebble;

    static uint8_t get(const Dictionary &ids, const char *name) {
        return static_cast<int64_t>(ids.get(StringName(name), 0));
    }

    explicit Materials(const Dictionary &ids)
        : meadow_dark(get(ids, "meadow_dark")), meadow_mid(get(ids, "meadow_mid")),
          meadow_light(get(ids, "meadow_light")), undergrowth(get(ids, "undergrowth")),
          undergrowth_light(get(ids, "undergrowth_light")), grass_tuft(get(ids, "grass_tuft")),
          flowers{get(ids, "flower_white"), get(ids, "flower_yellow"), get(ids, "flower_red"),
                  get(ids, "flower_purple")},
          water(get(ids, "water")), water_deep(get(ids, "water_deep")), trail_earth(get(ids, "trail_earth")),
          trail_earth_dark(get(ids, "trail_earth_dark")), trail_earth_light(get(ids, "trail_earth_light")),
          trail_pebble(get(ids, "trail_pebble")) {}
};

struct TerrainSettings {
    uint32_t seed;
    int ground_top;
    int map_size;
    int path_start;
    double river_width;
    double forest_band;
    double flower_density;
    double tuft_density;

    explicit TerrainSettings(const Dictionary &options)
        : seed(static_cast<int64_t>(options["seed"])), ground_top(static_cast<int>(options["ground_y"]) - 1),
          map_size(options["map_size"]), path_start(options["path_start"]), river_width(options["river_width"]),
          forest_band(options["forest_band"]), flower_density(options["flower_density"]),
          tuft_density(options["tuft_density"]) {}
};

struct Noises {
    // All five Godot resources belong to this region's context and are read synchronously.
    Ref<FastNoiseLite> patches;
    Ref<FastNoiseLite> speckle;
    Ref<FastNoiseLite> edge;
    Ref<FastNoiseLite> fray;
    Ref<FastNoiseLite> wobble;

    bool is_valid() const {
        return patches.is_valid() && speckle.is_valid() && edge.is_valid() && fray.is_valid() && wobble.is_valid();
    }
};

struct RowTables {
    PackedFloat32Array river_centres;
    PackedFloat32Array path_centres;
    PackedFloat32Array path_half_widths;

    bool covers(int depth) const {
        return river_centres.size() == depth && path_centres.size() == depth && path_half_widths.size() == depth;
    }
};

struct ColumnRows {
    double river_centre;
    double path_centre;
    double path_half_width;
};

// Match VoxelGrid's floor division for negative ground heights and its x-first chunk storage.
int chunk_axis(int coordinate) { return (coordinate - (coordinate & MASK)) / SIZE; }

struct ColumnGrid {
    HashMap<Vector3i, PackedByteArray> chunks;

    void set(int x, int y, int z, uint8_t material) {
        const Vector3i key(chunk_axis(x), chunk_axis(y), chunk_axis(z));
        auto chunk = chunks.find(key);
        if (!chunk) {
            if (material == 0) {
                return;
            }
            PackedByteArray data;
            data.resize(SIZE * SIZE * SIZE);
            chunk = chunks.insert(key, data);
        }
        const int index = (x & MASK) + (y & MASK) * SIZE + (z & MASK) * SIZE * SIZE;
        chunk->value.ptrw()[index] = material;
    }

    Dictionary collect_chunks() const {
        Dictionary result;
        for (const auto &chunk : chunks) {
            result[chunk.key] = chunk.value;
        }
        return result;
    }
};

class ColumnBuilder {
    const TerrainSettings settings;
    const Materials materials;
    const Noises noises;
    ColumnGrid grid;

    double roll(int x, int z, uint32_t salt) const { return column_hash(settings.seed, x, z, salt) / 2147483648.0; }

    double path_margin(int x, int z, const ColumnRows &row) const {
        double margin = row.path_half_width - std::abs(x - row.path_centre);
        if (std::abs(margin) < 3.0) {
            margin += double(noises.fray->get_noise_2d(x, z)) * 3.0;
        }
        return margin;
    }

    double edge_mix(int x, int z) const {
        const int edge_distance = std::min({x, z, settings.map_size - 1 - x, settings.map_size - 1 - z});
        const double band = settings.forest_band * (1.0 + double(noises.edge->get_noise_2d(x, z)) * 0.35);
        const double strength = std::clamp(0.5 + (band - edge_distance) / (settings.forest_band * 0.25), 0.0, 1.0);
        // EDGE_BAND is a GDScript Vector2, so its endpoints have real_t precision.
        constexpr real_t low = 0.3;
        constexpr real_t high = 0.5;
        return (strength - low) / (double(high) - low);
    }

    void add_plant(int x, int z) {
        constexpr uint32_t plant_salt = 5;
        constexpr uint32_t flower_salt = 6;
        constexpr uint32_t tuft_salt = 7;
        const double chance = roll(x, z, plant_salt);
        const int base = settings.ground_top + 1;
        if (chance < settings.flower_density) {
            grid.set(x, base, z, materials.grass_tuft);
            grid.set(x, base + 1, z, materials.grass_tuft);
            const uint32_t index = column_hash(settings.seed, x, z, flower_salt) % materials.flowers.size();
            grid.set(x, base + 2, z, materials.flowers[index]);
        } else if (chance < settings.flower_density + settings.tuft_density) {
            const int height = 1 + column_hash(settings.seed, x, z, tuft_salt) % 4;
            for (int offset = 0; offset < height; ++offset) {
                grid.set(x, base + offset, z, materials.grass_tuft);
            }
        }
    }

    void build_meadow(int x, int z) {
        constexpr uint32_t edge_salt = 12;
        const double speckle = noises.speckle->get_noise_2d(x, z);
        const double shade = noises.patches->get_noise_2d(x, z) + speckle * 0.15;
        const uint8_t grass =
            shade < -0.15 ? materials.meadow_dark : (shade > 0.2 ? materials.meadow_light : materials.meadow_mid);
        grid.set(x, settings.ground_top, z, grass);
        grid.set(x, settings.ground_top - 1, z, materials.meadow_dark);
        add_plant(x, z);
        if (roll(x, z, edge_salt) < edge_mix(x, z)) {
            const double patch = noises.patches->get_noise_2d(x * 4, z * 4) + speckle * 0.3;
            const uint8_t dark_grass = patch <= 0.15
                                           ? materials.meadow_dark
                                           : (patch > 0.45 ? materials.undergrowth_light : materials.undergrowth);
            grid.set(x, settings.ground_top, z, dark_grass);
        }
    }

    void build_trail(int x, int z, double margin) {
        constexpr uint32_t pebble_salt = 13;
        const double patch = noises.speckle->get_noise_2d(x, z) + double(noises.wobble->get_noise_2d(x, z)) * 0.25;
        uint8_t surface = materials.trail_earth;
        if (roll(x, z, pebble_salt) < 0.035) {
            surface = materials.trail_pebble;
        } else if (margin < 1.4 || patch < -0.14) {
            surface = materials.trail_earth_dark;
        } else if (patch > 0.12) {
            surface = materials.trail_earth_light;
        }
        const int top = settings.ground_top - 1;
        grid.set(x, top, z, surface);
        grid.set(x, top - 1, z, materials.trail_earth_dark);
    }

    void build_column(int x, int z, const ColumnRows &row) {
        constexpr uint32_t deep_salt = 11;
        const double offset = std::abs(x - row.river_centre);
        if (offset <= settings.river_width / 2.0) {
            const double deep_share = smoothstep(settings.river_width * 0.35, settings.river_width * 0.12, offset);
            const uint8_t water = roll(x, z, deep_salt) < deep_share ? materials.water_deep : materials.water;
            grid.set(x, settings.ground_top - 1, z, water);
            return;
        }
        if (z >= settings.path_start) {
            const double margin = path_margin(x, z, row);
            if (margin >= 0.0) {
                build_trail(x, z, margin);
                return;
            }
        }
        build_meadow(x, z);
    }

  public:
    ColumnBuilder(const TerrainSettings &settings, const Materials &materials, const Noises &noises)
        : settings(settings), materials(materials), noises(noises) {}

    Dictionary build(const Rect2i &area, const RowTables &rows) {
        const Vector2i end = area.get_end();
        for (int z = area.position.y; z < end.y; ++z) {
            const int index = z - area.position.y;
            const ColumnRows row{rows.river_centres[index], rows.path_centres[index], rows.path_half_widths[index]};
            for (int x = area.position.x; x < end.x; ++x) {
                build_column(x, z, row);
            }
        }
        return grid.collect_chunks();
    }
};

} // namespace

Dictionary OverworldColumnsNative::build_overworld_columns(const Rect2i &area, const Dictionary &options,
                                                           const Dictionary &tables, const Dictionary &noises) {
    const TerrainSettings settings(options);
    const Materials materials(tables["ids"]);
    const RowTables rows{tables["river_centres"], tables["path_centres"], tables["path_half_widths"]};
    const Noises local{noises["patches"], noises["speckle"], noises["edge"], noises["fray"], noises["wobble"]};
    ERR_FAIL_COND_V(!rows.covers(area.size.y) || !local.is_valid(), Dictionary());
    return ColumnBuilder(settings, materials, local).build(area, rows);
}
