#include "OpticNext_Telemetry.fxh"
#include "OpticNext_Math.h"

// ------------------------------------------------------------------------------------------------
// OpticNext_SSGI.fx - Işık Hızında Ekran Uzayı Küresel Aydınlatma (SSGI)
// ------------------------------------------------------------------------------------------------
// Titremeyi önlemek için yepyeni Spatial Bilateral Blur (Uzamsal Bulanıklaştırma) eklenmiştir.
// VRAM darboğazını atlar, ALU üzerinde saf matematikle hesaplar.

uniform float SSGI_MaxDistance <
    ui_type = "slider";
    ui_min = 10.0; ui_max = 500.0;
    ui_label = "Maksimum Mesafe";
> = 100.0;

uniform float SSGI_Intensity < 
    ui_type = "slider"; 
    ui_min = 0.0; ui_max = 5.0; 
    ui_label = "GI Yoğunluğu"; 
> = 1.0;

uniform float SSGI_Radius < 
    ui_type = "slider"; 
    ui_min = 0.1; ui_max = 10.0; 
    ui_label = "GI Işın Yarıçapı"; 
> = 3.0;

uniform float SSGI_SunlightIntensity <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 10.0;
    ui_label = "Telemetri Güneş Şiddeti";
    ui_tooltip = "SCS Oyun Saatine bağlı güneşin kabine ve çevreye vurma şiddeti";
> = 2.0;

uniform int SSGI_Quality <
    ui_type = "combo";
    ui_items = "Fast\0Good\0Best\0";
    ui_label = "GI Kalitesi";
> = 1;

texture texColor : COLOR;
sampler sColor { Texture = texColor; };

texture texColorHalf { Width = BUFFER_WIDTH / 2; Height = BUFFER_HEIGHT / 2; Format = RGBA16F; };
sampler sColorHalf { Texture = texColorHalf; };

texture texGI { Width = BUFFER_WIDTH / 2; Height = BUFFER_HEIGHT / 2; Format = RGBA16F; };
sampler sGI { Texture = texGI; };

// 1. Pass: Renk Tamponunu (Half-Res) Kaydet
void CopyColor_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float4 color : SV_Target) {
    color = tex2D(sColor, texcoord);
}

// 2. Pass: Işık Hızında SSGI 
void GI_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float4 outputGI : SV_Target) {
    float depth = ReShade::GetLinearizedDepth(texcoord);
    if (depth > 0.99) { outputGI = float4(0,0,0,0); return; } // Gökyüzü

    float3 pos = Math::GetViewPos(texcoord);
    float fade = 1.0 - smoothstep(SSGI_MaxDistance * 0.5, SSGI_MaxDistance, pos.z);
    if (fade <= 0.0) { outputGI = float4(0,0,0,0); return; }
    
    float3 n = Math::ReconstructNormal(texcoord);
    
    float noise = Math::IGN(vpos.xy);
    float3 giColor = float3(0,0,0);
    int samples = SSGI_Quality == 0 ? 4 : (SSGI_Quality == 1 ? 8 : 12);
    
    float noiseAngle = noise * 2.3999632;
    float2 dir;
    sincos(noiseAngle, dir.x, dir.y);
    dir = float2(dir.y, dir.x);
    
    const float GA_C = -0.7373688;
    const float GA_S = 0.6754902;
    
    float invRadiusSq = 1.0 / (SSGI_Radius * SSGI_Radius);
    float radiusScale = SSGI_Radius * 0.1 / max(pos.z, 0.1);
    float invSamples = 1.0 / (float)samples;
    
    [loop]
    for(int i = 0; i < samples; i++) {
        float r = (i + noise) * invSamples;
        float2 offset = dir * r * radiusScale;
        dir = float2(dir.x * GA_C - dir.y * GA_S, dir.x * GA_S + dir.y * GA_C);
        
        float2 sampleUV = texcoord + offset;
        float3 samplePos = Math::GetViewPos(sampleUV);
        
        float3 diff = samplePos - pos;
        float distSq = dot(diff, diff);
        
        [flatten]
        if (distSq > 0.0001 && distSq < (SSGI_Radius * SSGI_Radius)) {
            // Sıçrayan ışığı yönlendir (NoL)
            float NoL = Math::CalculateHorizonOcclusion(float3(0,0,1), diff, n, distSq, (SSGI_Radius * SSGI_Radius));
            
            // Güvenli renk okuması (NaN engelleme)
            float3 bounceColor = max(tex2Dlod(sColorHalf, float4(sampleUV, 0.0, 0.0)).rgb, 0.0); 
            giColor += bounceColor * NoL;
        }
    }
    
    float3 finalLight = (giColor / (float)samples * SSGI_Intensity);
    outputGI = float4(finalLight * fade, 1.0);
}

// 3. Pass: 5-Tap Titreme Önleyici Kenar Korumalı Blur (Bilateral) & Upsample Blend
void BlendGI_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float3 color : SV_Target) {
    float3 originalColor = tex2D(sColor, texcoord).rgb;
    
    // Titremeyi önlemek için GI sonucunu yumuşatıyoruz (AO'daki gibi Bilateral)
    float3 gi = float3(0.0, 0.0, 0.0);
    float weightSum = 0.0;
    float centerDepth = ReShade::GetLinearizedDepth(texcoord);
    float2 off = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT);
    float radius = SSGI_Quality == 0 ? 1.0 : (SSGI_Quality == 1 ? 2.0 : 3.0);
    
    float2 offsets[5] = {
        float2(0.0, 0.0),
        float2(1.0, 1.0),
        float2(-1.0, -1.0),
        float2(1.0, -1.0),
        float2(-1.0, 1.0)
    };
    
    [unroll]
    for(int i = 0; i < 5; i++) {
        float2 uv = texcoord + offsets[i] * off * radius * 2.0; 
        float d = ReShade::GetLinearizedDepth(uv);
        float w = exp(-abs(centerDepth - d) * 5000.0); 
        
        // Siyah çizgi patlamasını önlemek için NaN ve negatif değer kontrolü
        float3 sampleGI = max(tex2Dlod(sGI, float4(uv, 0.0, 0.0)).rgb, 0.0);
        
        gi += sampleGI * w;
        weightSum += w;
    }
    gi /= max(weightSum, 0.0001);
    
    // YASSGI ve gerçek fizik mantığı: GI, yüzeyin albedosu ile çarpılarak toplanır. 
    // Siyah bir yüzey ışığı yansıtmaz, beyaz yüzey çok yansıtır. Bu "yanık" görüntüleri çözer!
    float3 albedo = max(originalColor, 0.05); // Tamamen zifiri karanlık alanlara bile hafif ışık düşsün diye min 0.05
    color = saturate(originalColor + (gi * albedo));
}

technique OpticNext_SSGI
{
    pass {
        VertexShader = PostProcessVS;
        PixelShader = CopyColor_PS;
        RenderTarget = texColorHalf;
    }
    pass {
        VertexShader = PostProcessVS;
        PixelShader = GI_PS;
        RenderTarget = texGI;
    }
    pass {
        VertexShader = PostProcessVS;
        PixelShader = BlendGI_PS;
    }
}
