#include "voxel_mesher_native.h"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <memory>
#include <optional>
#include <type_traits>
#include <vector>

using namespace godot;

namespace {

constexpr int SIZE = 32;
constexpr int PADDED = SIZE + 2;
constexpr int STRIDE_Z = PADDED * PADDED;
constexpr int CHUNK_VOLUME = SIZE * SIZE * SIZE;
constexpr int NEIGHBOUR_COUNT = 27;
constexpr int CENTER_CHUNK = 13;
constexpr int FACE_COUNT = 6;
constexpr int CORNER_COUNT = 4;
constexpr int MAX_COLUMN = 255;
constexpr int MAX_NEIGHBOUR_OFFSET = 1 + PADDED + STRIDE_Z;
constexpr std::array<int, FACE_COUNT> U_AXIS = {2, 1, 0, 2, 1, 0};
constexpr std::array<int, FACE_COUNT> V_AXIS = {1, 2, 2, 0, 0, 1};
constexpr std::array<int, FACE_COUNT> NORMAL_AXIS = {0, 0, 1, 1, 2, 2};
constexpr std::array<int, 6> QUAD_INDICES = {0, 1, 2, 0, 2, 3};
constexpr std::array<int, 6> FLIPPED_INDICES = {1, 2, 3, 1, 3, 0};

using CornerColors = std::array<Color, CORNER_COUNT>;
using CornerStretch = std::array<Vector3, CORNER_COUNT>;
using CornerLevels = std::array<int, CORNER_COUNT>;
using Mask = std::array<uint16_t, SIZE * SIZE>;

struct PaletteTable {
    PackedInt32Array color_ids;
    PackedFloat32Array variations;
    PackedByteArray emissive;
    PackedByteArray hidden;
    PackedByteArray liquid;

    bool is_valid() const {
        const int64_t count = color_ids.size();
        return count > 0 && variations.size() == count && emissive.size() == count && hidden.size() == count &&
               liquid.size() == count;
    }

    Vector2 uv(uint8_t material) const { return Vector2(variations[material], color_ids[material]); }
};

struct FaceTable {
    PackedVector3Array normals;
    PackedInt32Array normal_offsets;
    PackedFloat32Array shades;
    PackedVector3Array corners;
    PackedInt32Array ao_offsets;
    PackedFloat32Array ao_curve;

    bool is_valid() const {
        if (normals.size() != FACE_COUNT || normal_offsets.size() != FACE_COUNT || shades.size() != FACE_COUNT ||
            corners.size() != FACE_COUNT * CORNER_COUNT || ao_offsets.size() != FACE_COUNT * CORNER_COUNT * 3 ||
            ao_curve.size() != CORNER_COUNT) {
            return false;
        }
        for (int face = 0; face < FACE_COUNT; ++face) {
            const int64_t front = normal_offsets[face];
            if (front < -MAX_NEIGHBOUR_OFFSET || front > MAX_NEIGHBOUR_OFFSET) {
                return false;
            }
            for (int sample = 0; sample < CORNER_COUNT * 3; ++sample) {
                const int64_t offset = front + ao_offsets[face * CORNER_COUNT * 3 + sample];
                if (offset < -MAX_NEIGHBOUR_OFFSET || offset > MAX_NEIGHBOUR_OFFSET) {
                    return false;
                }
            }
        }
        return true;
    }

    Color shade(int face, int level) const {
        const float factor = shades[face] * ao_curve[level];
        return Color(factor, factor, factor);
    }
};

template <typename Packed, typename Element> Packed pack(const std::vector<Element> &source) {
    Packed result;
    result.resize(source.size());
    std::copy(source.begin(), source.end(), result.ptrw());
    return result;
}

struct Surface {
    std::vector<Vector3> vertices;
    std::vector<Vector3> normals;
    std::vector<Color> colors;
    std::vector<Vector2> uvs;
    std::vector<int32_t> indices;

    void add_quad(const FaceTable &faces, int face, const Vector3 &base, const Vector2 &uv,
                  const CornerColors &quad_colors, bool flip, const CornerStretch &stretch = {}) {
        const int32_t first = static_cast<int32_t>(vertices.size());
        for (int corner = 0; corner < CORNER_COUNT; ++corner) {
            vertices.push_back(base + faces.corners[face * CORNER_COUNT + corner] + stretch[corner]);
            normals.push_back(faces.normals[face]);
            colors.push_back(quad_colors[corner]);
            uvs.push_back(uv);
        }
        for (int index : flip ? FLIPPED_INDICES : QUAD_INDICES) {
            indices.push_back(first + index);
        }
    }

    Array to_arrays(real_t voxel_size) {
        Array arrays;
        if (vertices.empty()) {
            return arrays;
        }
        for (Vector3 &vertex : vertices) {
            vertex *= voxel_size;
        }
        arrays.resize(Mesh::ARRAY_MAX);
        arrays[Mesh::ARRAY_VERTEX] = pack<PackedVector3Array>(vertices);
        arrays[Mesh::ARRAY_NORMAL] = pack<PackedVector3Array>(normals);
        arrays[Mesh::ARRAY_COLOR] = pack<PackedColorArray>(colors);
        arrays[Mesh::ARRAY_TEX_UV] = pack<PackedVector2Array>(uvs);
        arrays[Mesh::ARRAY_INDEX] = pack<PackedInt32Array>(indices);
        return arrays;
    }
};

struct ArrayOutput {
    Surface opaque;
    Surface emissive;
    Surface water;

    Dictionary finish(real_t voxel_size) {
        Dictionary result;
        result["opaque"] = opaque.to_arrays(voxel_size);
        result["emissive"] = emissive.to_arrays(voxel_size);
        result["water"] = water.to_arrays(voxel_size);
        return result;
    }
};

struct PackedOutput {
    std::vector<uint8_t> opaque;
    std::vector<uint8_t> emissive;
    std::vector<uint8_t> water;
    std::array<std::optional<float>, MAX_COLUMN + 1> variations;
    bool requires_classic = false;

    static void append_word(std::vector<uint8_t> &bytes, uint32_t word) {
        for (int shift = 0; shift < 32; shift += 8) {
            bytes.push_back(static_cast<uint8_t>(word >> shift));
        }
    }

    void add_quad(const PaletteTable &palette, int face, const Vector3i &cell, uint8_t material,
                  int width, int height, const CornerLevels &levels, bool flip) {
        if (requires_classic) {
            return;
        }
        const int column = palette.color_ids[material];
        const float variation = palette.variations[material];
        if (column < 1 || column > MAX_COLUMN || (variations[column] && *variations[column] != variation)) {
            requires_classic = true;
            return;
        }
        variations[column] = variation;
        std::vector<uint8_t> &bytes =
            palette.liquid[material] ? water : (palette.emissive[material] ? emissive : opaque);
        // QuadCodec reserves all other bits and writes both words in little-endian order.
        const uint32_t word_0 = cell.x | (cell.y << 5) | (cell.z << 10) | ((width - 1) << 15) |
                                ((height - 1) << 20) | (face << 25) | (static_cast<uint32_t>(flip) << 28);
        const uint32_t word_1 =
            column | (levels[0] << 8) | (levels[1] << 10) | (levels[2] << 12) | (levels[3] << 14);
        append_word(bytes, word_0);
        append_word(bytes, word_1);
    }

    Dictionary finish(real_t) const {
        Dictionary columns;
        if (!requires_classic) {
            for (int column = 1; column <= MAX_COLUMN; ++column) {
                if (variations[column]) {
                    columns[column] = *variations[column];
                }
            }
        }
        Dictionary result;
        result["opaque"] = requires_classic ? PackedByteArray() : pack<PackedByteArray>(opaque);
        result["emissive"] = requires_classic ? PackedByteArray() : pack<PackedByteArray>(emissive);
        result["water"] = requires_classic ? PackedByteArray() : pack<PackedByteArray>(water);
        result["variations"] = columns;
        result["requires_classic"] = requires_classic;
        return result;
    }
};

int run_width(const Mask &mask, int u, int v, uint16_t key) {
    int width = 1;
    while (u + width < SIZE && mask[u + width + v * SIZE] == key) {
        ++width;
    }
    return width;
}

int run_height(const Mask &mask, int u, int v, int width, uint16_t key) {
    int height = 1;
    while (v + height < SIZE) {
        const auto start = mask.begin() + u + (v + height) * SIZE;
        if (std::any_of(start, start + width, [key](uint16_t cell) { return cell != key; })) {
            break;
        }
        ++height;
    }
    return height;
}

struct ColumnBounds {
    uint8_t min_y = SIZE;
    uint8_t max_y = 0;
};

struct SliceBounds {
    std::array<ColumnBounds, SIZE> columns;
    int min_y = SIZE;
    int max_y = -1;
};

SliceBounds build_slice_bounds(const uint8_t *slice) {
    constexpr std::array<uint8_t, SIZE> empty{};
    SliceBounds bounds;
    for (int y = 0; y < SIZE; ++y) {
        const auto *row = slice + y * SIZE;
        if (std::memcmp(row, empty.data(), SIZE) == 0) {
            continue;
        }
        bounds.min_y = std::min(bounds.min_y, y);
        bounds.max_y = y;
        for (int x = 0; x < SIZE; ++x) {
            if (row[x] != 0) {
                auto &column = bounds.columns[x];
                column.min_y = std::min(column.min_y, static_cast<uint8_t>(y));
                column.max_y = y;
            }
        }
    }
    return bounds;
}

template <bool IsPacked> struct ChunkMesh {
    const uint8_t *padded;
    const PaletteTable &palette;
    const FaceTable &faces;
    std::conditional_t<IsPacked, PackedOutput, ArrayOutput> output;
    std::array<std::unique_ptr<Mask>, FACE_COUNT * SIZE> masks;
    // The GDScript dictionary flushes masks in insertion order, which determines array order.
    std::vector<int> mask_order;

    ChunkMesh(const uint8_t *padded, const PaletteTable &palette, const FaceTable &faces)
        : padded(padded), palette(palette), faces(faces) {}

    void collect_face(int face, const Vector3i &local, uint8_t material, int level) {
        const int slot = face * SIZE + local[NORMAL_AXIS[face]];
        if (!masks[slot]) {
            masks[slot] = std::make_unique<Mask>();
            mask_order.push_back(slot);
        }
        (*masks[slot])[local[U_AXIS[face]] + local[V_AXIS[face]] * SIZE] = material * 4 + level + 1;
    }

    int ao_level(int front, int sample) const {
        const bool side_u = padded[front + faces.ao_offsets[sample]] != 0;
        const bool side_v = padded[front + faces.ao_offsets[sample + 1]] != 0;
        const bool diagonal = padded[front + faces.ao_offsets[sample + 2]] != 0;
        return side_u && side_v ? 0 : 3 - side_u - side_v - diagonal;
    }

    void emit_shaded_face(int face, const Vector3i &local, uint8_t material, int front) {
        CornerLevels levels;
        for (int corner = 0; corner < CORNER_COUNT; ++corner) {
            levels[corner] = ao_level(front, (face * CORNER_COUNT + corner) * 3);
        }
        if (std::all_of(levels.begin() + 1, levels.end(), [&](int level) { return level == levels[0]; })) {
            collect_face(face, local, material, levels[0]);
            return;
        }
        const bool flip = levels[0] + levels[2] < levels[1] + levels[3];
        if constexpr (IsPacked) {
            output.add_quad(palette, face, local, material, 1, 1, levels, flip);
        } else {
            CornerColors colors;
            for (int corner = 0; corner < CORNER_COUNT; ++corner) {
                colors[corner] = faces.shade(face, levels[corner]);
            }
            output.opaque.add_quad(faces, face, Vector3(local), palette.uv(material), colors, flip);
        }
    }

    void emit_voxel(const Vector3i &local, uint8_t material, int center) {
        const bool unshaded = palette.emissive[material] || palette.liquid[material];
        for (int face = 0; face < FACE_COUNT; ++face) {
            const int front = center + faces.normal_offsets[face];
            if (padded[front] != 0) {
                continue;
            }
            if (unshaded) {
                collect_face(face, local, material, 3);
            } else {
                emit_shaded_face(face, local, material, front);
            }
        }
    }

    bool mesh(const uint8_t *chunk) {
        const int64_t material_count = palette.color_ids.size();
        const uint8_t *hidden = palette.hidden.ptr();
        for (int z = 0; z < SIZE; ++z) {
            const auto *slice = chunk + z * SIZE * SIZE;
            const auto bounds = build_slice_bounds(slice);
            for (int y = bounds.min_y; y <= bounds.max_y; ++y) {
                const int row = 1 + (y + 1) * PADDED + (z + 1) * STRIDE_Z;
                for (int x = 0; x < SIZE; ++x) {
                    const auto &column = bounds.columns[x];
                    if (y < column.min_y || y > column.max_y) {
                        continue;
                    }
                    const uint8_t material = slice[y * SIZE + x];
                    if (material >= material_count) {
                        return false;
                    }
                    if (material != 0 && !hidden[material]) {
                        emit_voxel(Vector3i(x, y, z), material, row + x);
                    }
                }
            }
        }
        return true;
    }

    void emit_rectangle(int face, int slice, int u, int v, int width, int height, uint16_t cell) {
        const uint8_t material = cell >> 2;
        const int level = cell & 3;
        Vector3i base;
        base[NORMAL_AXIS[face]] = slice;
        base[U_AXIS[face]] = u;
        base[V_AXIS[face]] = v;
        if constexpr (IsPacked) {
            output.add_quad(palette, face, base, material, width, height, {level, level, level, level}, false);
        } else {
            const bool is_water = palette.liquid[material] != 0;
            const bool is_emissive = palette.emissive[material] != 0;
            Surface &surface = is_water ? output.water : (is_emissive ? output.emissive : output.opaque);
            const Color color = is_water || is_emissive ? Color(1, 1, 1) : faces.shade(face, level);
            Vector3 stretch_u;
            Vector3 stretch_v;
            stretch_u[U_AXIS[face]] = width - 1;
            stretch_v[V_AXIS[face]] = height - 1;
            surface.add_quad(faces, face, Vector3(base), palette.uv(material), {color, color, color, color}, false,
                             {Vector3(), stretch_u, stretch_u + stretch_v, stretch_v});
        }
    }

    void merge_mask(int slot) {
        Mask &mask = *masks[slot];
        for (int v = 0; v < SIZE; ++v) {
            for (int u = 0; u < SIZE; ++u) {
                const uint16_t key = mask[u + v * SIZE];
                if (key == 0) {
                    continue;
                }
                const int width = run_width(mask, u, v, key);
                const int height = run_height(mask, u, v, width, key);
                for (int row = v; row < v + height; ++row) {
                    std::fill_n(mask.begin() + u + row * SIZE, width, 0);
                }
                emit_rectangle(slot / SIZE, slot % SIZE, u, v, width, height, key - 1);
            }
        }
    }

    Dictionary finish(real_t voxel_size) {
        for (int slot : mask_order) {
            merge_mask(slot);
        }
        return output.finish(voxel_size);
    }
};

template <bool IsPacked>
Dictionary build_chunk(const uint8_t *padded, const uint8_t *chunk, const Dictionary &palette, const Dictionary &faces,
                       real_t voxel_size) {
    const PaletteTable materials{palette["color_ids"], palette["variations"], palette["emissive"], palette["hidden"],
                                 palette["liquid"]};
    const FaceTable directions{faces["normals"], faces["normal_offsets"], faces["shades"],
                               faces["corners"], faces["ao_offsets"],     faces["ao_curve"]};
    ChunkMesh<IsPacked> mesh(padded, materials, directions);
    if (chunk != nullptr) {
        ERR_FAIL_COND_V(!materials.is_valid() || !directions.is_valid(), Dictionary());
        ERR_FAIL_COND_V(!mesh.mesh(chunk), Dictionary());
    }
    return mesh.finish(voxel_size);
}

template <bool IsPacked>
Dictionary build_chunk(const PackedByteArray &padded, const PackedByteArray &chunk, const Dictionary &palette,
                       const Dictionary &faces, real_t voxel_size) {
    ERR_FAIL_COND_V(!chunk.is_empty() && (padded.size() != PADDED * STRIDE_Z || chunk.size() != CHUNK_VOLUME),
                    Dictionary());
    return build_chunk<IsPacked>(padded.ptr(), chunk.is_empty() ? nullptr : chunk.ptr(), palette, faces, voxel_size);
}

void fill_padded(const std::array<const uint8_t *, NEIGHBOUR_COUNT> &neighbours, uint8_t *out) {
    for (int z = -1; z <= SIZE; ++z) {
        const int neighbour_z = z < 0 ? 0 : (z == SIZE ? 2 : 1);
        const int chunk_z = (z + SIZE) % SIZE;
        for (int y = -1; y <= SIZE; ++y) {
            const int neighbour_y = y < 0 ? 0 : (y == SIZE ? 2 : 1);
            const int chunk_y = (y + SIZE) % SIZE;
            const int row = (chunk_y + chunk_z * SIZE) * SIZE;
            const int neighbour = neighbour_y * 3 + neighbour_z * 9;
            const uint8_t *left = neighbours[neighbour];
            const uint8_t *middle = neighbours[neighbour + 1];
            const uint8_t *right = neighbours[neighbour + 2];
            out[0] = left == nullptr ? 0 : left[row + SIZE - 1];
            if (middle == nullptr) {
                std::memset(out + 1, 0, SIZE);
            } else {
                std::memcpy(out + 1, middle + row, SIZE);
            }
            out[PADDED - 1] = right == nullptr ? 0 : right[row];
            out += PADDED;
        }
    }
}

} // namespace

String VoxelMesherNative::version() { return "4"; }

void VoxelMesherNative::_bind_methods() {
    ClassDB::bind_static_method("VoxelMesherNative",
                                D_METHOD("build_overworld_columns", "area", "options", "tables", "noises"),
                                &VoxelMesherNative::build_overworld_columns);
    ClassDB::bind_static_method("VoxelMesherNative", D_METHOD("version"), &VoxelMesherNative::version);
    ClassDB::bind_static_method("VoxelMesherNative",
                                D_METHOD("build_arrays", "padded", "chunk", "palette", "faces", "voxel_size"),
                                &VoxelMesherNative::build_arrays);
    ClassDB::bind_static_method(
        "VoxelMesherNative", D_METHOD("build_arrays_from_neighbours", "neighbours", "palette", "faces", "voxel_size"),
        &VoxelMesherNative::build_arrays_from_neighbours);
    ClassDB::bind_static_method("VoxelMesherNative", D_METHOD("build_packed", "padded", "chunk", "palette", "faces"),
                                &VoxelMesherNative::build_packed);
}

Dictionary VoxelMesherNative::build_arrays(const PackedByteArray &padded, const PackedByteArray &chunk,
                                            const Dictionary &palette, const Dictionary &faces, double voxel_size) {
    return build_chunk<false>(padded, chunk, palette, faces, voxel_size);
}

Dictionary VoxelMesherNative::build_arrays_from_neighbours(const Array &neighbours, const Dictionary &palette,
                                                           const Dictionary &faces, double voxel_size) {
    ERR_FAIL_COND_V(neighbours.size() != NEIGHBOUR_COUNT, Dictionary());
    std::array<PackedByteArray, NEIGHBOUR_COUNT> chunks;
    std::array<const uint8_t *, NEIGHBOUR_COUNT> chunk_data;
    for (int index = 0; index < NEIGHBOUR_COUNT; ++index) {
        const Variant &entry = neighbours[index];
        ERR_FAIL_COND_V(entry.get_type() != Variant::PACKED_BYTE_ARRAY, Dictionary());
        chunks[index] = entry;
        const int64_t size = chunks[index].size();
        ERR_FAIL_COND_V(size != 0 && size != CHUNK_VOLUME, Dictionary());
        chunk_data[index] = size == 0 ? nullptr : chunks[index].ptr();
    }
    const uint8_t *center = chunk_data[CENTER_CHUNK];
    if (center == nullptr) {
        return build_chunk<false>(nullptr, nullptr, palette, faces, voxel_size);
    }
    std::array<uint8_t, PADDED * STRIDE_Z> padded;
    fill_padded(chunk_data, padded.data());
    return build_chunk<false>(padded.data(), center, palette, faces, voxel_size);
}

Dictionary VoxelMesherNative::build_packed(const PackedByteArray &padded, const PackedByteArray &chunk,
                                            const Dictionary &palette, const Dictionary &faces) {
    return build_chunk<true>(padded, chunk, palette, faces, 0.0);
}
