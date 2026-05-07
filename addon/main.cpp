#include <reshade.hpp>
#include <windows.h>
#include <cstdint>
#include <cstring>
#include "scs_telemetry.hpp"

HANDLE hMapFile = NULL;
void* pBuf = NULL;

void init_mmf() {
    if (hMapFile == NULL) {
        hMapFile = OpenFileMappingA(FILE_MAP_READ, FALSE, "Local\\SCSTelemetry");
        if (hMapFile != NULL) {
            pBuf = MapViewOfFile(hMapFile, FILE_MAP_READ, 0, 0, 32 * 1024);
        }
    }
}

void close_mmf() {
    if (pBuf) { UnmapViewOfFile(pBuf); pBuf = NULL; }
    if (hMapFile) { CloseHandle(hMapFile); hMapFile = NULL; }
}

static void on_reshade_present(reshade::api::effect_runtime *runtime)
{
    init_mmf();

    float linear_velocity[3] = {0.0f, 0.0f, 0.0f};
    float angular_velocity[3] = {0.0f, 0.0f, 0.0f};
    float speed = 0.0f;
    float rotation[3] = {0.0f, 0.0f, 0.0f};
    float position[3] = {0.0f, 0.0f, 0.0f};
    
    // Environment / Sun / Lights data
    uint32_t game_time_abs = 0;
    float lights_data[4] = {0.0f, 0.0f, 0.0f, 0.0f}; // x: LowBeam, y: HighBeam, z: Brake, w: Reverse
    float extra_data[4] = {0.0f, 0.0f, 0.0f, 0.0f};  // x: Wipers, y: BlinkerLeft, z: BlinkerRight, w: Hazard

    bool is_active = false;
    bool is_paused = true;

    if (pBuf) {
        const scsTelemetryMap_t* telemetry = reinterpret_cast<const scsTelemetryMap_t*>(pBuf);
        
        is_active = telemetry->sdkActive;
        is_paused = telemetry->paused;

        if (is_active && !is_paused) {
            // Speed
            speed = telemetry->truck_f.speed;
            
            // Linear Velocity 
            linear_velocity[0] = telemetry->truck_fv.lv_accelerationX;
            linear_velocity[1] = telemetry->truck_fv.lv_accelerationY;
            linear_velocity[2] = telemetry->truck_fv.lv_accelerationZ;
            
            // Angular Velocity
            angular_velocity[0] = telemetry->truck_fv.av_accelerationX;
            angular_velocity[1] = telemetry->truck_fv.av_accelerationY;
            angular_velocity[2] = telemetry->truck_fv.av_accelerationZ;
            
            // Truck DP (Position & Rotation)
            position[0] = static_cast<float>(telemetry->truck_dp.coordinateX);
            position[1] = static_cast<float>(telemetry->truck_dp.coordinateY);
            position[2] = static_cast<float>(telemetry->truck_dp.coordinateZ);

            rotation[0] = static_cast<float>(telemetry->truck_dp.rotationX); 
            rotation[1] = static_cast<float>(telemetry->truck_dp.rotationY); 
            rotation[2] = static_cast<float>(telemetry->truck_dp.rotationZ); 

            // Environment / Time data
            game_time_abs = telemetry->common_ui.time_abs;

            // Lights data
            lights_data[0] = telemetry->truck_b.lightsBeamLow ? 1.0f : 0.0f;
            lights_data[1] = telemetry->truck_b.lightsBeamHigh ? 1.0f : 0.0f;
            lights_data[2] = telemetry->truck_b.lightsBrake ? 1.0f : 0.0f;
            lights_data[3] = telemetry->truck_b.lightsReverse ? 1.0f : 0.0f;

            // Extra Data (Wipers, Blinkers)
            extra_data[0] = telemetry->truck_b.wipers ? 1.0f : 0.0f;
            extra_data[1] = telemetry->truck_b.blinkerLeftOn ? 1.0f : 0.0f;
            extra_data[2] = telemetry->truck_b.blinkerRightOn ? 1.0f : 0.0f;
            extra_data[3] = telemetry->truck_b.lightsHazard ? 1.0f : 0.0f;
        }
    }

    // Update texture variables in ReShade (Performance Mode Safe)
    runtime->enumerate_texture_variables(nullptr, [&](reshade::api::effect_runtime *rt, reshade::api::effect_texture_variable var) {
        char name[256] = "";
        rt->get_texture_variable_name(var, name);

        if (strcmp(name, "texOpticNextTelemetry") == 0) {
            reshade::api::resource_view srv = {};
            reshade::api::resource_view srv_srgb = {};
            rt->get_texture_binding(var, &srv, &srv_srgb);
            if (srv.handle != 0) {
                reshade::api::resource res = rt->get_device()->get_resource_from_view(srv);
                if (res.handle != 0) {
                    float active_val = (is_active && !is_paused) ? 1.0f : 0.0f;
                    float head_rotation[3] = {0.0f, 0.0f, 0.0f};
                    if (is_active && !is_paused && pBuf) {
                        const scsTelemetryMap_t* telemetry = reinterpret_cast<const scsTelemetryMap_t*>(pBuf);
                        head_rotation[0] = telemetry->truck_fp.headOffsetrotationX;
                        head_rotation[1] = telemetry->truck_fp.headOffsetrotationY;
                        head_rotation[2] = telemetry->truck_fp.headOffsetrotationZ;
                    }
                    
                    float data[28] = {
                        linear_velocity[0], linear_velocity[1], linear_velocity[2], angular_velocity[0],
                        angular_velocity[1], angular_velocity[2], speed, static_cast<float>(game_time_abs),
                        rotation[0], rotation[1], rotation[2], active_val,
                        position[0], position[1], position[2], 0.0f,
                        lights_data[0], lights_data[1], lights_data[2], lights_data[3],
                        extra_data[0], extra_data[1], extra_data[2], extra_data[3],
                        head_rotation[0], head_rotation[1], head_rotation[2], 0.0f
                    };

                    reshade::api::subresource_data subres_data = {};
                    subres_data.data = data;
                    subres_data.row_pitch = 28 * sizeof(float);
                    subres_data.slice_pitch = 28 * sizeof(float);

                    rt->get_device()->update_texture_region(subres_data, res, 0, nullptr);
                }
            }
        }
    });
}

BOOL APIENTRY DllMain(HMODULE hModule, DWORD fdwReason, LPVOID)
{
    switch (fdwReason)
    {
    case DLL_PROCESS_ATTACH:
        if (!reshade::register_addon(hModule))
            return FALSE;
        reshade::register_event<reshade::addon_event::reshade_present>(on_reshade_present);
        break;
    case DLL_PROCESS_DETACH:
        close_mmf();
        reshade::unregister_event<reshade::addon_event::reshade_present>(on_reshade_present);
        reshade::unregister_addon(hModule);
        break;
    }
    return TRUE;
}
