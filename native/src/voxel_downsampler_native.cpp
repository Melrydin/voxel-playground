#include "voxel_downsampler_native.h"

#include <godot_cpp/core/error_macros.hpp>

#include <algorithm>
#include <array>
#include <cstdint>
#include <map>
#include <vector>

using namespace godot;

namespace {

constexpr int SHIFT = 5;
constexpr int SIZE = 1 << SHIFT;
constexpr int MASK = SIZE - 1;
constexpr int VOLUME = SIZE * SIZE * SIZE;
constexpr int CORNER_COUNT = 8;

using ChunkKey = std::array<int, 3>;

int index_of(int x, int y, int z) { return (x & MASK) + ((y & MASK) << SHIFT) + ((z & MASK) << (SHIFT * 2)); }

// Arithmetic shifts floor negative coordinates, as in the GDScript grid.
ChunkKey key_of(int x, int y, int z) { return {x >> SHIFT, y >> SHIFT, z >> SHIFT}; }

struct FineChunk {
    const uint8_t *data;
    uint64_t rank;
};

class FineGrid {
    std::map<ChunkKey, FineChunk> chunks;
    ChunkKey cached_key{};
    const FineChunk *cached = nullptr;
    bool has_cache = false;

  public:
    void add(const ChunkKey &key, const uint8_t *data, uint64_t rank) { chunks[key] = FineChunk{data, rank}; }

    // `order` is where the GDScript reference first meets this voxel: input chunk rank, then index.
    int voxel(int x, int y, int z, uint64_t &order) {
        const ChunkKey key = key_of(x, y, z);
        if (!has_cache || key != cached_key) {
            const auto found = chunks.find(key);
            cached = found == chunks.end() ? nullptr : &found->second;
            cached_key = key;
            has_cache = true;
        }
        if (cached == nullptr) {
            return 0;
        }
        const int index = index_of(x, y, z);
        order = (cached->rank << SHIFT * 3) | static_cast<uint64_t>(index);
        return cached->data[index];
    }
};

struct CoarseChunk {
    std::vector<uint8_t> data;
    uint64_t first_touch = UINT64_MAX;
};

class Downsampler {
    FineGrid fine;
    Vector3i pivot;
    const PackedByteArray &hidden_flags;
    int threshold;
    std::map<ChunkKey, CoarseChunk> coarse;

    bool is_hidden(int id) const { return id < hidden_flags.size() && hidden_flags[id] != 0; }

    // The most frequent drawn material of the 8 fine cells, hidden when only filler is there,
    // 0 below the threshold. Ties go to the material met first.
    int cell_id(int cx, int cy, int cz, uint64_t &first_touch) {
        std::array<int, CORNER_COUNT> solid{};
        int count = 0;
        for (int corner = 0; corner < CORNER_COUNT; ++corner) {
            uint64_t order = UINT64_MAX;
            const int id = fine.voxel(pivot.x + cx * 2 + (corner & 1), pivot.y + cy * 2 + ((corner >> 1) & 1),
                                      pivot.z + cz * 2 + (corner >> 2), order);
            if (id != 0) {
                solid[count++] = id;
                first_touch = std::min(first_touch, order);
            }
        }
        if (count < threshold) {
            return 0;
        }
        int best = 0;
        int best_count = 0;
        for (int i = 0; i < count; ++i) {
            if (is_hidden(solid[i])) {
                continue;
            }
            int occurrences = 0;
            for (int j = 0; j < count; ++j) {
                occurrences += !is_hidden(solid[j]) && solid[j] == solid[i];
            }
            if (occurrences > best_count) {
                best = solid[i];
                best_count = occurrences;
            }
        }
        return best_count == 0 ? solid[0] : best;
    }

    void store(int cx, int cy, int cz, int id, uint64_t first_touch) {
        CoarseChunk &chunk = coarse[key_of(cx, cy, cz)];
        if (chunk.data.empty()) {
            chunk.data.assign(VOLUME, 0);
        }
        chunk.data[index_of(cx, cy, cz)] = static_cast<uint8_t>(id);
        chunk.first_touch = std::min(chunk.first_touch, first_touch);
    }

    // Coarse cells that overlap the fine chunk; only cells holding a fine voxel can turn solid.
    void visit_chunk(const ChunkKey &key) {
        const int low_x = key[0] * SIZE - pivot.x, low_y = key[1] * SIZE - pivot.y, low_z = key[2] * SIZE - pivot.z;
        for (int cz = low_z >> 1; cz <= (low_z + SIZE - 1) >> 1; ++cz) {
            for (int cy = low_y >> 1; cy <= (low_y + SIZE - 1) >> 1; ++cy) {
                for (int cx = low_x >> 1; cx <= (low_x + SIZE - 1) >> 1; ++cx) {
                    uint64_t first_touch = UINT64_MAX;
                    const int id = cell_id(cx, cy, cz, first_touch);
                    if (id != 0) {
                        store(cx, cy, cz, id, first_touch);
                    }
                }
            }
        }
    }

  public:
    Downsampler(const Vector3i &pivot_, const PackedByteArray &hidden, int threshold_)
        : pivot(pivot_), hidden_flags(hidden), threshold(threshold_ < 1 ? 1 : threshold_) {}

    Dictionary run(const std::vector<std::pair<ChunkKey, PackedByteArray>> &inputs) {
        for (size_t rank = 0; rank < inputs.size(); ++rank) {
            fine.add(inputs[rank].first, inputs[rank].second.ptr(), rank);
        }
        for (const auto &input : inputs) {
            visit_chunk(input.first);
        }
        return ordered_result();
    }

  private:
    // Chunks come back in the order the GDScript reference creates them, so saved files stay byte-identical.
    Dictionary ordered_result() const {
        std::vector<std::pair<uint64_t, ChunkKey>> order;
        for (const auto &entry : coarse) {
            order.emplace_back(entry.second.first_touch, entry.first);
        }
        std::sort(order.begin(), order.end());
        Dictionary result;
        for (const auto &entry : order) {
            const ChunkKey &key = entry.second;
            PackedByteArray packed;
            packed.resize(VOLUME);
            std::copy(coarse.at(key).data.begin(), coarse.at(key).data.end(), packed.ptrw());
            result[Vector3i(key[0], key[1], key[2])] = packed;
        }
        return result;
    }
};

} // namespace

void VoxelDownsamplerNative::_bind_methods() {
    ClassDB::bind_static_method("VoxelDownsamplerNative",
                                D_METHOD("downsample_chunks", "chunks", "pivot", "hidden_flags", "threshold"),
                                &VoxelDownsamplerNative::downsample_chunks);
}

Dictionary VoxelDownsamplerNative::downsample_chunks(const Dictionary &chunks, const Vector3i &pivot,
                                                     const PackedByteArray &hidden_flags, int threshold) {
    std::vector<std::pair<ChunkKey, PackedByteArray>> inputs;
    const Array keys = chunks.keys();
    inputs.reserve(keys.size());
    for (int64_t i = 0; i < keys.size(); ++i) {
        const Vector3i key = keys[i];
        const PackedByteArray data = chunks[keys[i]];
        ERR_FAIL_COND_V(data.size() != VOLUME, Dictionary());
        inputs.emplace_back(ChunkKey{key.x, key.y, key.z}, data);
    }
    return Downsampler(pivot, hidden_flags, threshold).run(inputs);
}
