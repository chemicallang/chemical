// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <cstdint>
#include <string>
#include "std/chem_string_view.h"

/**
 * Optional, opt-in module capabilities declared in chemical.mod:
 *
 *   caps { fs, net, env, process, unsafe, ffi }
 *
 * Absence of the `caps` statement leaves a module unrestricted (today's
 * behaviour). A declared `caps` statement with an empty body is an explicit
 * empty grant set: every restricted surface is rejected.
 *
 * The bit values are internal to the C++ compiler and are intentionally not
 * mirrored into LabModuleOptions / lab.ch::ModuleOptions (no CBI struct ABI
 * change). build.lab modules set them through Module.setCapabilities.
 */
enum class ModuleCapability : uint32_t {
    Fs = 1u << 0,
    Net = 1u << 1,
    Env = 1u << 2,
    Process = 1u << 3,
    Unsafe = 1u << 4,
    Ffi = 1u << 5,
};

inline constexpr uint32_t capability_bit(ModuleCapability cap) noexcept {
    return static_cast<uint32_t>(cap);
}

inline constexpr uint32_t kAllCapabilities =
        capability_bit(ModuleCapability::Fs) |
        capability_bit(ModuleCapability::Net) |
        capability_bit(ModuleCapability::Env) |
        capability_bit(ModuleCapability::Process) |
        capability_bit(ModuleCapability::Unsafe) |
        capability_bit(ModuleCapability::Ffi);

static constexpr chem::string_view kCapabilityNames[] = {
    "fs", "net", "env", "process", "unsafe", "ffi"
};

inline chem::string_view capability_name(ModuleCapability cap) noexcept {
    switch (cap) {
        case ModuleCapability::Fs: return kCapabilityNames[0];
        case ModuleCapability::Net: return kCapabilityNames[1];
        case ModuleCapability::Env: return kCapabilityNames[2];
        case ModuleCapability::Process: return kCapabilityNames[3];
        case ModuleCapability::Unsafe: return kCapabilityNames[4];
        case ModuleCapability::Ffi: return kCapabilityNames[5];
    }
    return chem::string_view();
}

/**
 * Case-sensitive capability name parser. Returns false for an unknown name
 * without touching `out`.
 */
inline bool parse_capability_name(chem::string_view name, ModuleCapability& out) noexcept {
    if (name == "fs") { out = ModuleCapability::Fs; return true; }
    if (name == "net") { out = ModuleCapability::Net; return true; }
    if (name == "env") { out = ModuleCapability::Env; return true; }
    if (name == "process") { out = ModuleCapability::Process; return true; }
    if (name == "unsafe") { out = ModuleCapability::Unsafe; return true; }
    if (name == "ffi") { out = ModuleCapability::Ffi; return true; }
    return false;
}

/**
 * Parses a comma and/or whitespace separated list of capability names into a
 * bitmask. Unknown tokens are ignored (fail-closed: they never grant a
 * capability). Used by Module.setCapabilities in build.lab.
 */
inline uint32_t parse_capability_list(chem::string_view list) noexcept {
    uint32_t mask = 0;
    const char* data = list.data();
    const size_t size = list.size();
    size_t i = 0;
    while (i < size) {
        while (i < size) {
            const char c = data[i];
            if (c == ',' || c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f') {
                i++;
            } else {
                break;
            }
        }
        const size_t start = i;
        while (i < size) {
            const char c = data[i];
            if (c == ',' || c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f') {
                break;
            }
            i++;
        }
        if (i > start) {
            ModuleCapability cap;
            const chem::string_view token(data + start, i - start);
            if (parse_capability_name(token, cap)) {
                mask |= capability_bit(cap);
            }
        }
    }
    return mask;
}

/**
 * Canonical, comma-separated spelling in declaration order. An empty mask
 * formats to an empty string (used to emit `caps {}` through setCapabilities).
 */
inline std::string format_capability_list(uint32_t mask) {
    std::string out;
    const ModuleCapability order[] = {
        ModuleCapability::Fs,
        ModuleCapability::Net,
        ModuleCapability::Env,
        ModuleCapability::Process,
        ModuleCapability::Unsafe,
        ModuleCapability::Ffi,
    };
    for (ModuleCapability cap : order) {
        if ((mask & capability_bit(cap)) == 0) continue;
        if (!out.empty()) out.push_back(',');
        const auto name = capability_name(cap);
        out.append(name.data(), name.size());
    }
    return out;
}
