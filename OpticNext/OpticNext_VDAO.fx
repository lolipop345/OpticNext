#include "OpticNext_Telemetry.fxh"
#include "OpticNext_Math.h"

// ------------------------------------------------------------------------------------------------
// OpticNext_AO.fx - Unified Ambient Occlusion (GTAO, VDAO, HBAO) & Güneş Gölgeleri
// ------------------------------------------------------------------------------------------------
// BAŞTAN AŞAĞI YAZILDI - Kömür Karası hatasını çözen Power Curve ve Çoklu Motor Mimarisi

uniform int AO_Engine <
    ui_type = "combo";
    ui_items = "GTAO (Fiziksel Yüzey Tabanlı)\0VDAO (Volumetrik Derinlik Tabanlı)\0HBAO (Ufuk Çizgisi Tabanlı)\0";
    ui_label = "AO Motoru (Engine)";
    ui_tooltip = "Hangi matematiksel gölge motorunun kullanılacağını seçin.";
> = 1;

uniform float AO_MaxDistance <
    ui_type = "slider";
    ui_min = 10.0; ui_max = 500.0;
    ui_label = "Maksimum Mesafe";
> = 100.0;

uniform float AO_Radius < 
    ui_type = "slider"; 
    ui_min = 0.1; ui_max = 10.0; 
    ui_label = "AO Yarıçapı"; 
> = 2.0;

uniform float AO_Intensity < 
    ui_type = "slider"; 
    ui_min = 0.0; ui_max = 5.0; 
    ui_label = "AO Yoğunluğu"; 
> = 2.0;

uniform float AO_Contrast <
    ui_type = "slider";
    ui_min = 1.0; ui_max = 4.0;
    ui_label = "AO Kontrastı (Anti-Kömür)";
    ui_tooltip = "Düzlüklerdeki hafif siyahlıkları (kömür) yok edip, çukurları daha siyah yapar. Değer arttıkça düzlükler temizlenir.";
> = 1.8;

uniform float AO_ShadowLength <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 5.0;
    ui_label = "Güneş Gölgeleri Uzunluğu";
> = 1.5;

uniform int AO_Quality <
    ui_type = "combo";
    ui_items = "Hızlı (Fast)\0Dengeli (Good)\0Yüksek (Best)\0Ultra\0";
    ui_label = "AO Kalitesi";
> = 1;

texture texColor : COLOR;
sampler sColor { Texture = texColor; };

texture texAO { Width = BUFFER_WIDTH / 2; Height = BUFFER_HEIGHT / 2; Format = RG16F; };
sampler sAO { Texture = texAO; };

// 1. Pass: Unified AO Engine
void AO_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float2 outputAO : SV_Target) {
    float depth = ReShade::GetLinearizedDepth(texcoord);
    if (depth > 0.99) { outputAO = float2(0.0, 1.0); return; }

    float3 pos = Math::GetViewPos(texcoord);
    float fade = 1.0 - smoothstep(AO_MaxDistance * 0.5, AO_MaxDistance, pos.z);
    if (fade <= 0.0) { outputAO = float2(0.0, 1.0); return; }
    
    float3 n = Math::ReconstructNormal(texcoord);
    float noise = Math::Bayer4x4(vpos.xy);
    
    int slices = AO_Quality == 0 ? 3 : (AO_Quality == 1 ? 4 : (AO_Quality == 2 ? 5 : 6)); 
    int steps  = AO_Quality == 0 ? 3 : (AO_Quality == 1 ? 4 : (AO_Quality == 2 ? 5 : 6)); 
    
    float angle_step = PI / (float)slices;
    float radius_px = (AO_Radius * (float)BUFFER_HEIGHT) / pos.z;
    float stride_px = max(2.0, radius_px / (float)steps);
    float2 pixelSize = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT);

    float total_occlusion = 0.0;
    float ao_radius_sq = AO_Radius * AO_Radius;
    float3 v_cam = -normalize(pos); 
    
    [loop]
    for(int i = 0; i < slices; ++i)
    {
        float angle = (i + noise) * angle_step;
        float2 dir_px;
        sincos(angle, dir_px.y, dir_px.x);
        dir_px *= pixelSize;

        float dist_px = stride_px * (0.5 + noise * 0.5); 
        
        [loop]
        for(int s = 0; s < steps; ++s)
        {
            float2 uv1 = texcoord + dir_px * dist_px;
            float2 uv2 = texcoord - dir_px * dist_px;
            
            if(any(uv1 < 0.0) || any(uv1 > 1.0) || any(uv2 < 0.0) || any(uv2 > 1.0)) break;
            
            float3 P1 = Math::GetViewPos(uv1);
            float3 P2 = Math::GetViewPos(uv2);
            
            float3 V1 = P1 - pos;
            float3 V2 = P2 - pos;
            
            float d1 = dot(V1, V1);
            float d2 = dot(V2, V2);
            
            float falloff1 = max(0.0, 1.0 - (d1 / ao_radius_sq)); falloff1 *= falloff1;
            float falloff2 = max(0.0, 1.0 - (d2 / ao_radius_sq)); falloff2 *= falloff2;
            
            if (AO_Engine == 0) // GTAO (SAO Tabanlı)
            {
                if (d1 < ao_radius_sq && d1 > 0.001) {
                    float NoV1 = dot(n, V1);
                    float bias = 0.1 * sqrt(d1);
                    if (NoV1 > bias) total_occlusion += (NoV1 - bias) / (d1 + 0.1) * falloff1;
                }
                if (d2 < ao_radius_sq && d2 > 0.001) {
                    float NoV2 = dot(n, V2);
                    float bias = 0.1 * sqrt(d2);
                    if (NoV2 > bias) total_occlusion += (NoV2 - bias) / (d2 + 0.1) * falloff2;
                }
            }
            else if (AO_Engine == 1) // VDAO (Volumetric Çift Taraflı)
            {
                if (d1 < ao_radius_sq && d2 < ao_radius_sq && d1 > 0.001 && d2 > 0.001) {
                    float3 crevice = V1 + V2;
                    float depth_val = dot(v_cam, crevice);
                    float avg_dist = sqrt(max(d1, d2));
                    float bias = 0.15 * avg_dist; 
                    
                    if (depth_val > bias) {
                        float falloff = min(falloff1, falloff2);
                        float occ = (depth_val - bias) / (avg_dist + 0.1) * falloff;
                        total_occlusion += occ * 2.0; 
                    }
                }
            }
            else // HBAO (Ufuk Açı Tabanlı)
            {
                if (d1 < ao_radius_sq && d1 > 0.001) {
                    float NoV1 = dot(n, V1 * rsqrt(d1)); 
                    float bias = 0.1;
                    if (NoV1 > bias) total_occlusion += (NoV1 - bias) * falloff1 * 0.5;
                }
                if (d2 < ao_radius_sq && d2 > 0.001) {
                    float NoV2 = dot(n, V2 * rsqrt(d2));
                    float bias = 0.1;
                    if (NoV2 > bias) total_occlusion += (NoV2 - bias) * falloff2 * 0.5;
                }
            }
            
            dist_px += stride_px;
        }
    }
    
    int total_samples = slices * steps * 2;
    float ao = total_occlusion / (float)total_samples;
    
    // Optik Dengeleme
    float multiplier = AO_Engine == 1 ? 5.0 : (AO_Engine == 0 ? 3.0 : 4.0);
    ao = saturate(ao * AO_Intensity * multiplier);
    
    // =========================================================
    // ANTI-KÖMÜR FİLTRESİ (Power Curve & Noise Gate)
    // =========================================================
    // Düşük gölgeleri (karlı yoldaki lekeleri) yok eder, çukurları koyu tutar.
    ao = pow(ao, AO_Contrast);
    ao = smoothstep(0.05, 1.0, ao);
    
    // =========================================================
    // CONTACT SHADOWS
    // =========================================================
    float sunShadow = 1.0;
    
    if (AO_ShadowLength > 0.01 && SCS_TelemetryActive > 0.5) {
        float3 sunDirV = Math::GetSunViewDir(SCS_GameTime, SCS_Rotation, SCS_HeadRotation);
        
        float NoL = dot(n, sunDirV);
        if (NoL < 0.0) {
            sunShadow = 0.0; 
        } else {
            float3 rayPos = pos + n * 0.25; 
            int shadowSteps = 6;
            float stepSize = AO_ShadowLength / (float)shadowSteps;

            [loop]
            for (int k = 1; k <= shadowSteps; k++) {
                float3 sampleV = rayPos + sunDirV * (k * stepSize);
                float2 sampleUV = sampleV.xy / sampleV.z;
                sampleUV.x /= ((float)BUFFER_WIDTH / (float)BUFFER_HEIGHT);
                sampleUV.y *= -1.0;
                sampleUV = sampleUV * 0.5 + 0.5;
                
                if (any(sampleUV < 0.0) || any(sampleUV > 1.0)) break;
                
                float sampleZ = ReShade::GetLinearizedDepth(sampleUV) * FAR_PLANE;
                float depthDiff = sampleV.z - sampleZ;
                if (depthDiff > 0.1 && depthDiff < 1.5) {
                    sunShadow = 0.0;
                    break;
                }
            }
        }
    }
    
    outputAO = float2(lerp(0.0, ao, fade), lerp(1.0, sunShadow, fade));
}

// 2. Pass: Bilateral Blur & Blend
void BlurAO_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float3 color : SV_Target) {
    float3 originalColor = tex2D(sColor, texcoord).rgb;
    float2 ao_shadow = float2(0.0, 0.0);
    float weightSum = 0.0;
    float centerDepth = ReShade::GetLinearizedDepth(texcoord);
    float3 centerNormal = Math::ReconstructNormal(texcoord);
    float2 off = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT) * 2.0; 
    
    [unroll]
    for(int y = -1; y <= 1; y++) {
        [unroll]
        for(int x = -1; x <= 1; x++) {
            float2 uv = texcoord + float2(x, y) * off;
            float d = ReShade::GetLinearizedDepth(uv);
            float3 n = Math::ReconstructNormal(uv);
            
            float depthWeight = exp(-abs(centerDepth - d) * 3000.0); 
            float normalWeight = pow(max(0.0, dot(centerNormal, n)), 8.0);
            float w = depthWeight * normalWeight;
            
            float2 sampleAO = max(tex2Dlod(sAO, float4(uv, 0.0, 0.0)).xy, 0.0);
            if (any(isnan(sampleAO)) || any(isinf(sampleAO))) sampleAO = float2(0.0, 1.0);
            
            ao_shadow += sampleAO * w;
            weightSum += w;
        }
    }
    ao_shadow /= max(weightSum, 0.0001);
    
    float ao = saturate(ao_shadow.x);
    float sunShadow = saturate(ao_shadow.y);
    
    // =========================================================
    // NİHAİ GÜVENLİK DUVARI
    // =========================================================
    // Kaput altı gibi gerçek çukurlar için AO maksimum %85 karartabilir (1.0 -> 0.15)
    float ambientOcclusion = lerp(1.0, 0.15, ao);
    
    // Güneş gölgeleri en fazla %50 karartabilir
    float directShadow = lerp(0.50, 1.0, sunShadow);

    color = originalColor * ambientOcclusion * directShadow;
}

technique OpticNext_VDAO
{
    pass {
        VertexShader = PostProcessVS;
        PixelShader = AO_PS;
        RenderTarget = texAO;
    }
    pass {
        VertexShader = PostProcessVS;
        PixelShader = BlurAO_PS;
    }
}
