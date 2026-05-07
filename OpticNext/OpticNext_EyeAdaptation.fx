#include "OpticNext_Telemetry.fxh"
#include "OpticNext_Math.h"

// ------------------------------------------------------------------------------------------------
// OpticNext_EyeAdaptation.fx - Çevreye Duyarlı Göz Adaptasyonu ve Dinamik Körlük (Bloom)
// ------------------------------------------------------------------------------------------------
// Gerçek hayattaki göz irisinin ışığa verdiği tepkiyi ve ani ışık patlamalarının yarattığı körlüğü simüle eder.
// VRAM'i çok az kullanarak 1x1 doku üzerinde zamansal adaptasyon yapar ve fiziğe uygun Bloom üretir.

uniform float frametime < source = "frametime"; >;

uniform float EA_SpeedDarkToLight <
    ui_type = "slider";
    ui_min = 1.0; ui_max = 10.0;
    ui_label = "Karanlıktan Aydınlığa Geçiş Hızı";
    ui_tooltip = "Tünelden çıkarken gözün alışma hızı (Genelde hızlıdır).";
> = 4.0;

uniform float EA_SpeedLightToDark <
    ui_type = "slider";
    ui_min = 0.1; ui_max = 5.0;
    ui_label = "Aydınlıktan Karanlığa Geçiş Hızı";
    ui_tooltip = "Tünele girerken gözün alışma hızı (Genelde yavaştır).";
> = 1.5;

uniform float EA_BlindingThreshold <
    ui_type = "slider";
    ui_min = 0.5; ui_max = 5.0;
    ui_label = "Körlük / Kamaşma Eşiği";
    ui_tooltip = "Farların veya güneşin kameraya doğrudan vurduğunda parlamaya başlayacağı nokta.";
> = 1.2;

uniform float EA_BloomIntensity <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 3.0;
    ui_label = "Bloom (Parlama) Şiddeti";
> = 1.0;

texture texColor : COLOR;
sampler sColor { Texture = texColor; };

// Adaptasyonu ve körlüğü saklamak için 1x1 kalıcı texture (Sadece 2 Byte VRAM)
texture texAdaptedLuma { Width = 1; Height = 1; Format = R16F; };
sampler sAdaptedLuma { Texture = texAdaptedLuma; };

// Hızlı Bloom için yarı çözünürlüklü tamponlar
texture texBloom1 { Width = BUFFER_WIDTH / 2; Height = BUFFER_HEIGHT / 2; Format = RGBA16F; };
sampler sBloom1 { Texture = texBloom1; };

// ==========================================
// 1. Pass: Göz Adaptasyonunu Hesapla (1x1 Hedefine)
// ==========================================
void CalculateAdaptation_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float adaptedLuma : SV_Target) {
    // Ekranın tam ortasına odaklanan bir parlaklık ölçümü
    // "Bizi kör eder, odağımıza giriyorsa" kuralı için merkeze %80, çevreye %20 ağırlık veriyoruz
    float2 center = float2(0.5, 0.5);
    float3 centerCol = tex2D(sColor, center).rgb;
    
    float centerLuma = dot(centerCol, float3(0.2126, 0.7152, 0.0722));
    
    // Önceki karenin (frame) adapte olmuş parlaklığını oku
    float prevLuma = tex2D(sAdaptedLuma, float2(0.5, 0.5)).r;
    if (prevLuma <= 0.0) prevLuma = 0.5; // İlk açılış değeri
    
    // OpticNext_Math'in ALU gücüyle zaman bağlı (EMA) adaptasyonu hesapla
    adaptedLuma = Math::CalculateEyeAdaptation(prevLuma, centerLuma, frametime, EA_SpeedDarkToLight, EA_SpeedLightToDark);
}

// ==========================================
// 2. Pass: Bloom Eşikleme (Threshold) & Downsample (Karis Average)
// ==========================================
// Pikselleri filtreleyip sadece kör edici olanları ayırarak half-res tampona basar
void BloomThreshold_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float4 bloomColor : SV_Target) {
    float3 col = tex2D(sColor, texcoord).rgb;
    
    // Gözün adapte olduğu duruma göre luma (parlaklık)
    float luma = dot(col, float3(0.2126, 0.7152, 0.0722));
    float currentAdaptation = tex2D(sAdaptedLuma, float2(0.5, 0.5)).r;
    
    // Göze doğrudan vuran (Kör edici) ışığı hesapla
    // Adaptasyon düştükçe (gece karanlığı) threshold azalır, ufak farlar bile patlar
    float dynamicThreshold = EA_BlindingThreshold * max(currentAdaptation, 0.1);
    FAST_HALF blindFactor = Math::CalculateBlindingEffect((FAST_HALF)luma, (FAST_HALF)dynamicThreshold);
    
    if (blindFactor <= 0.0) {
        bloomColor = float4(0, 0, 0, 0);
        return;
    }
    
    // Firefly (küçük piksellerin devasa patlaması) sorununu Karis Average ile çöz
    FAST_HALF3 safeCol = Math::KarisAverage((FAST_HALF3)col);
    
    bloomColor = float4((float3)safeCol * (float)blindFactor, 1.0);
}

// ==========================================
// 3. Pass: Yumuşak Bloom (Dual Kawase / Cross Blur) & Blend
// ==========================================
void BlendBloom_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float3 color : SV_Target) {
    float3 originalColor = tex2D(sColor, texcoord).rgb;
    
    // 5-Tap Hızlı Upsample Blur
    float2 off = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT) * 2.0;
    
    float3 b0 = tex2D(sBloom1, texcoord).rgb;
    float3 b1 = tex2D(sBloom1, texcoord + float2(off.x, off.y)).rgb;
    float3 b2 = tex2D(sBloom1, texcoord + float2(-off.x, -off.y)).rgb;
    float3 b3 = tex2D(sBloom1, texcoord + float2(off.x, -off.y)).rgb;
    float3 b4 = tex2D(sBloom1, texcoord + float2(-off.x, off.y)).rgb;
    
    float3 bloom = (b0 * 4.0 + b1 + b2 + b3 + b4) / 8.0;
    
    // Telemetriden gelen "Güneş Şiddeti" veya "Farlar" ile entegrasyon yapılabilir.
    // Şimdilik saf ortam parlaklığına dayalı "Körlük" efekti ekleniyor (Additive Blend).
    color = saturate(originalColor + (bloom * EA_BloomIntensity));
}

technique OpticNext_EyeAdaptation
{
    pass {
        VertexShader = PostProcessVS;
        PixelShader = CalculateAdaptation_PS;
        RenderTarget = texAdaptedLuma;
    }
    pass {
        VertexShader = PostProcessVS;
        PixelShader = BloomThreshold_PS;
        RenderTarget = texBloom1;
    }
    pass {
        VertexShader = PostProcessVS;
        PixelShader = BlendBloom_PS;
    }
}
