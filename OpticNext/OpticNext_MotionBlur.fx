#include "OpticNext_Telemetry.fxh"
#include "OpticNext_Math.h"

// ================================================================================================
// OpticNext_MotionBlur.fx — UE5 Benzeri "Velocity Buffer" + Micro Optical Flow
// ================================================================================================
// 1. Ekranın %90'ı için Telemetri (0 Hata, 0 Yük).
// 2. Karşıdan gelen NPC araçlar ve dönen tekerlekler için "Micro Optical Flow".
// ================================================================================================

uniform float frametime < source = "frametime"; >;

uniform float MB_Intensity <
    ui_type    = "slider";
    ui_min     = 0.0; ui_max = 5.0; ui_step = 0.05;
    ui_label   = "Bulanıklık Yoğunluğu (Intensity)";
> = 1.0;

uniform float MB_ShutterAngle <
    ui_type    = "slider";
    ui_min     = 0.0; ui_max = 360.0; ui_step = 5.0;
    ui_label   = "Perde Açısı (Shutter Angle °)";
> = 180.0;

uniform float MB_TargetFPS <
    ui_type    = "slider";
    ui_min     = 24.0; ui_max = 240.0; ui_step = 1.0;
    ui_label   = "Hedef FPS";
> = 60.0;

uniform int MB_Samples <
    ui_type    = "slider";
    ui_min     = 4; ui_max = 64;
    ui_label   = "Örnek Sayısı (Kalite)";
> = 24;

uniform float MB_DepthThreshold <
    ui_type    = "slider";
    ui_min     = 0.001; ui_max = 1.0; ui_step = 0.001;
    ui_label   = "Kabin Koruma Hassasiyeti (Masking)";
> = 0.05;

uniform float MB_CabinDistance <
    ui_type    = "slider";
    ui_min     = 0.1; ui_max = 8.0; ui_step = 0.1;
    ui_label   = "Kabin İçi Mesafe Sınırı (m)";
> = 1.5;

uniform bool MB_EnableCoMoverTracking <
    ui_type    = "radio";
    ui_label   = "Co-Mover Koruması (Aynı Hızdaki Araçlar)";
    ui_tooltip = "Sizinle aynı hızda giden objelerin (Araç, Tren vb.) bulanıklaşmasını engeller.";
> = true;

uniform bool MB_EnableWheelBlur <
    ui_type    = "radio";
    ui_label   = "Tekerlek Bulanıklığı [EXPERIMENTAL]";
    ui_tooltip = "Yanınızda giden veya dönen araç tekerleklerini yapay zekayla bulup bulanıklaştırır.";
> = false;

uniform float MB_MaxVelocityUV <
    ui_type    = "slider";
    ui_min     = 0.01; ui_max = 0.5; ui_step = 0.01;
    ui_label   = "Maksimum Hız Sınırı";
> = 0.15;

uniform int MB_DebugMode <
    ui_type    = "combo";
    ui_items   = "Kapalı (Normal)\0Hız Vektörü Isı Haritası\0Co-Mover Maskesi\0";
    ui_label   = "Hata Ayıklama (Debug)";
> = 0;

texture texColor : COLOR;
sampler sColor { Texture = texColor; };

// ================================================================================================
// Pass 0: Önceki Kareyi Kaydetme (Normal + Derinlik)
// ================================================================================================
// X,Y = Normal, Z = Depth
texture texPrevData { Width = BUFFER_WIDTH; Height = BUFFER_HEIGHT; Format = RGBA16F; };
sampler sPrevData { Texture = texPrevData; };

void StoreData_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float4 prevData : SV_Target) {
    float3 normal = Math::ReconstructNormal(texcoord);
    float depth = ReShade::GetLinearizedDepth(texcoord) * FAR_PLANE;
    prevData = float4(normal.xy, depth, 0.0);
}

// ================================================================================================
// Pass 1: HIZ HARİTASI ÜRETİMİ (Velocity Buffer + Co-Mover Yapay Zeka)
// ================================================================================================
texture texVelocity { Width = BUFFER_WIDTH; Height = BUFFER_HEIGHT; Format = RG16F; MipLevels = 4; };
sampler sVelocity { Texture = texVelocity; };

void VelocityBuffer_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float2 velocity : SV_Target) {
    if (SCS_TelemetryActive < 0.5) { velocity = float2(0,0); return; }

    float curDepth = ReShade::GetLinearizedDepth(texcoord) * FAR_PLANE;
    float dynWeight = Math::GetDynamicWeight(curDepth, MB_CabinDistance);

    if (dynWeight <= 0.01) { velocity = float2(0,0); return; }

    float3 curNormal = Math::ReconstructNormal(texcoord);

    // 1. KAMERA/TELEMETRİ HIZI (Asfalt, Dağlar, Sabit Çevre)
    float2 telVel = Math::CalculatePixelVelocity(
        texcoord, curDepth, SCS_Speed, SCS_HeadRotation, 
        SCS_AngularVelocity, MB_ShutterAngle, MB_TargetFPS
    );

    // 2. CO-MOVER KONTROLÜ (Bize eşlik eden nesneler)
    float4 prevData = tex2Dlod(sPrevData, float4(texcoord, 0, 0));
    float3 prevNormal = float3(prevData.xy, sqrt(max(1.0 - dot(prevData.xy, prevData.xy), 0.0)));
    
    // YZ Maskesi: Bizimle aynı hızda giden objeler (kamyon dorsesi, yan şeritteki araç) 1.0 döner.
    float coMoverMask = 0.0;
    if (MB_EnableCoMoverTracking) {
        coMoverMask = Math::GetCoMoverMask(curNormal, curDepth, prevNormal, prevData.z);
    }
    
    // 3. TEKERLEK (WHEEL) KONTROLÜ (Yepyeni Normal Map Mantığı)
    float wheelMask = 0.0;
    if (MB_EnableWheelBlur) {
        wheelMask = Math::GetWheelMask(curNormal, curDepth, prevNormal, prevData.z);
    }

    // Maskeyi yoğunluğa göre uygula (1.0 - Mask = Statik dünya)
    float finalWeight = saturate(1.0 - coMoverMask);
    
    // Tekerlekler için Yapay Hız (Dikey bulanıklık - Aracın hızına orantılı)
    float2 wheelVel = float2(0.0, SCS_Speed * 0.005) * wheelMask;
    
    velocity = (telVel * finalWeight) + wheelVel;
    velocity *= MB_Intensity * dynWeight;
}

// ================================================================================================
// Pass 2: GATHER-AS-SCATTER BLUR (UE5 Mantığı)
// ================================================================================================
void MotionBlur_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float3 color : SV_Target) {
    float3 centerColor = tex2D(sColor, texcoord).rgb;

    if (MB_DebugMode == 1) {
        float2 dbgVel = tex2D(sVelocity, texcoord).xy;
        color = float3(abs(dbgVel.x) * 20.0, abs(dbgVel.y) * 20.0, 0.0);
        return;
    }
    
    float centerDepth = ReShade::GetLinearizedDepth(texcoord) * FAR_PLANE;

    if (MB_DebugMode == 2) {
        float3 curNormal = Math::ReconstructNormal(texcoord);
        float4 prevData = tex2Dlod(sPrevData, float4(texcoord, 0, 0));
        float3 prevNormal = float3(prevData.xy, sqrt(max(1.0 - dot(prevData.xy, prevData.xy), 0.0)));
        
        float coMover = Math::GetCoMoverMask(curNormal, centerDepth, prevNormal, prevData.z);
        float wheel = Math::GetWheelMask(curNormal, centerDepth, prevNormal, prevData.z);
        
        // Co-Mover mavi, Tekerlek Kırmızı olacak
        color = float3(wheel, 0.0, coMover);
        return;
    }

    if (SCS_TelemetryActive < 0.5) {
        color = centerColor;
        return;
    }

    // Hız Haritasından (Mip 0) okuma yapıyoruz. İstersen Mip 1 (texcoord, 0, 1) yaparak pürüzsüzleştirebilirsin.
    float2 vel = tex2Dlod(sVelocity, float4(texcoord, 0, 0)).xy;
    float len = length(vel);

    if (len > MB_MaxVelocityUV) {
        vel = (vel / len) * MB_MaxVelocityUV;
    }

    if (len < 0.0001) {
        color = centerColor;
        return;
    }
    
    float3 accumColor = centerColor;
    float accumWeight = 1.0;
    
    float jitter = Math::IGN(vpos.xy) - 0.5;
    
    [loop]
    for (int i = 0; i < MB_Samples; i++) {
        if (i == MB_Samples / 2) continue; 
        
        float t = (float(i) / float(MB_Samples - 1)) - 0.5;
        float2 sampleUV = texcoord + vel * t;
        
        if (any(sampleUV < 0.0) || any(sampleUV > 1.0)) continue;
        
        float sampleDepth = ReShade::GetLinearizedDepth(sampleUV) * FAR_PLANE;
        float trailWeight = smoothstep(0.5, 0.1, abs(t));
        
        float weight = trailWeight;
        if (sampleDepth < centerDepth - MB_DepthThreshold * FAR_PLANE) {
            weight = 0.0; 
        }
        
        accumColor += tex2Dlod(sColor, float4(sampleUV, 0, 0)).rgb * weight;
        accumWeight += weight;
    }
    
    color = accumColor / accumWeight;
}

technique OpticNext_MotionBlur
{
    // 1. Ekranın hız haritasını (Velocity Buffer) çıkar
    pass {
        VertexShader = PostProcessVS;
        PixelShader  = VelocityBuffer_PS;
        RenderTarget = texVelocity;
    }
    // 2. Hız haritasına göre bulanıklaştır
    pass {
        VertexShader = PostProcessVS;
        PixelShader  = MotionBlur_PS;
    }
    // 3. Bir sonraki kare için derinlik ve normalleri kaydet
    pass {
        VertexShader = PostProcessVS;
        PixelShader  = StoreData_PS;
        RenderTarget = texPrevData;
    }
}
