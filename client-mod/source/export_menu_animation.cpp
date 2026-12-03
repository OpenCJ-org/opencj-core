// OpenCJ-authored build adapter; see ../LICENSE for the component license.
// Build-time adapter for OpenAssetTools; dependency notices and usage are in
// assets/main-menu/animation-inputs.md. No game animation data is embedded.

#include "XAnim/CompiledXAnimLoader.h"
#include <nlohmann/json.hpp>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>

using nlohmann::json;

json frame_indices(const std::vector<uint16_t>& indices, size_t count)
{
    if (!indices.empty())
    {
        if (indices.size() != count)
        {
            throw std::runtime_error("Animation key count does not match its values");
        }
        return indices;
    }
    json result = json::array();
    if (count == 1)
    {
        result.push_back(0);
    }
    else if (count > 1)
    {
        throw std::runtime_error("Animated track has no keyframe indices");
    }
    return result;
}

template<typename FullFrames, typename HalfFrames>
json rotations(const FullFrames& full, const HalfFrames& half,
               const std::vector<uint16_t>& indices)
{
    json values = json::array();
    if (full.empty() && half.empty())
    {
        values.push_back({0.0, 0.0, 0.0, 1.0});
    }
    for (const auto& frame : full)
    {
        double magnitude = 0.0;
        for (auto component : frame.value)
        {
            magnitude += static_cast<double>(component) * component;
        }
        magnitude = std::sqrt(magnitude);
        if (magnitude <= 0.0)
        {
            throw std::runtime_error("Invalid zero quaternion");
        }
        values.push_back({frame.value[0] / magnitude, frame.value[1] / magnitude,
                          frame.value[2] / magnitude, frame.value[3] / magnitude});
    }
    for (const auto& frame : half)
    {
        const double magnitude = std::hypot(frame.value[0], frame.value[1]);
        if (magnitude <= 0.0)
        {
            throw std::runtime_error("Invalid zero half quaternion");
        }
        // IW3 half quaternions represent rotation about local Z: (z,w).
        values.push_back({0.0, 0.0, frame.value[0] / magnitude, frame.value[1] / magnitude});
    }
    return {{"frames", frame_indices(indices, values.size())}, {"values", values}};
}

json translations(const xanim::TransTrack& track)
{
    json values = json::array();
    if (track.m_type == xanim::TransType::NO_TRANS)
    {
        values.push_back({0.0, 0.0, 0.0});
    }
    else if (track.m_type == xanim::TransType::TRANS_NO_SIZE)
    {
        values.push_back(track.m_constant);
    }
    else
    {
        for (const auto& frame : track.m_frames_u8)
        {
            values.push_back({track.m_mins[0] + track.m_size[0] * frame.value[0],
                              track.m_mins[1] + track.m_size[1] * frame.value[1],
                              track.m_mins[2] + track.m_size[2] * frame.value[2]});
        }
        for (const auto& frame : track.m_frames_u16)
        {
            values.push_back({track.m_mins[0] + track.m_size[0] * frame.value[0],
                              track.m_mins[1] + track.m_size[1] * frame.value[1],
                              track.m_mins[2] + track.m_size[2] * frame.value[2]});
        }
    }
    return {{"frames", frame_indices(track.m_indices, values.size())},
            {"values", values},
            {"type", static_cast<int>(track.m_type)}};
}

json delta_translations(const xanim::CommonDeltaTransTrack& track)
{
    json values = json::array();
    if (track.m_constant)
    {
        values.push_back(*track.m_constant);
    }
    else
    {
        for (const auto& frame : track.m_frames_u8)
        {
            values.push_back({track.m_mins[0] + track.m_size[0] * frame.value[0],
                              track.m_mins[1] + track.m_size[1] * frame.value[1],
                              track.m_mins[2] + track.m_size[2] * frame.value[2]});
        }
        for (const auto& frame : track.m_frames_u16)
        {
            values.push_back({track.m_mins[0] + track.m_size[0] * frame.value[0],
                              track.m_mins[1] + track.m_size[1] * frame.value[1],
                              track.m_mins[2] + track.m_size[2] * frame.value[2]});
        }
    }
    return {{"frames", frame_indices(track.m_indices, values.size())}, {"values", values}};
}

// Keep keyframe times in frames so the renderer can choose its own sampling rate.
json encode_animation(const xanim::CommonXAnimParts& animation, const std::string& name)
{
    if (!std::isfinite(animation.m_frame_rate) || animation.m_frame_rate <= 0.0)
    {
        throw std::runtime_error("Animation must have a positive finite frame rate");
    }
    json result = {
        {"name", name},
        {"fps", animation.m_frame_rate},
        {"last_frame", animation.m_num_frames},
        {"frame_count", animation.m_num_frames + 1},
        {"looped", animation.m_looped},
        {"asset_type", animation.m_asset_type},
        {"quaternion_order", "xyzw"},
        {"rotation_space", "parent_local_absolute"},
        {"translation_space", "offset_from_bind_parent_local"},
        {"time_unit", "frame"},
        {"coordinate_system", "CoD4: X forward, Y left, Z up; translation in game inches"},
        {"tracks", json::array()},
        {"notifies", json::array()}
    };
    for (const auto& track : animation.m_bone_tracks)
    {
        json rotation = rotations(track.m_quat.m_frames, track.m_quat.m_frames2,
                                  track.m_quat.m_indices);
        rotation["type"] = static_cast<int>(track.m_quat.m_type);
        result["tracks"].push_back({
            {"bone", track.m_name},
            {"rotation", rotation},
            {"translation", translations(track.m_trans)}
        });
    }
    for (const auto& notify : animation.m_notifies)
    {
        result["notifies"].push_back({
            {"name", notify.m_name},
            {"normalized_time", notify.m_time}
        });
    }
    if (animation.m_delta_track)
    {
        const auto& delta = *animation.m_delta_track;
        result["delta"] = json::object();
        if (delta.m_quat)
        {
            result["delta"]["rotation"] = rotations(delta.m_quat->m_frames,
                delta.m_quat->m_frames2, delta.m_quat->m_indices);
        }
        if (delta.m_trans)
        {
            result["delta"]["translation"] = delta_translations(*delta.m_trans);
        }
    }
    return result;
}

// Decode a licensed raw XAnim input without embedding it in the source tree.
json read_animation(const std::filesystem::path& input_path)
{
    std::ifstream input(input_path, std::ios::binary);
    if (!input)
    {
        throw std::runtime_error("Cannot open input animation");
    }
    auto decoded = xanim::LoadCompiledXAnim(input);
    if (!decoded)
    {
        throw std::runtime_error(decoded.error());
    }
    return encode_animation(*decoded.value(), input_path.filename().string());
}

int main(int argc, char** argv)
{
    if (argc != 3)
    {
        std::cerr << "usage: export-menu-animation INPUT_XANIM OUTPUT_JSON\n";
        return 2;
    }
    try
    {
        if (std::filesystem::weakly_canonical(argv[1]) ==
            std::filesystem::weakly_canonical(argv[2]))
        {
            throw std::runtime_error("Output must not replace the input animation");
        }
        const auto result = read_animation(argv[1]);
        std::ofstream output(argv[2]);
        if (!output)
        {
            throw std::runtime_error("Cannot open JSON output");
        }
        output << result.dump(2) << '\n';
        if (!output)
        {
            throw std::runtime_error("Cannot write JSON output");
        }
        std::cout << result["name"] << ": " << result["tracks"].size()
                  << " bones, " << result["frame_count"] << " frames @ "
                  << result["fps"] << " fps\n";
    }
    catch (const std::exception& error)
    {
        std::cerr << error.what() << '\n';
        return 1;
    }
    return 0;
}
