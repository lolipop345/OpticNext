#include "OpticNext_Telemetry.fxh"
#include "OpticNext_Math.h"

// ------------------------------------------------------------------------------------------------
// OpticNext_RealTone.fx - Doğal Fotorealistik Renk ve Keskinleştirme
// ------------------------------------------------------------------------------------------------
// Abartılı "parlak" HDR görünümü yerine, ETS2'nin yapay renklerini nötralize eden,
// doğaya ve gerçek kamera lensine uygun, yumuşak bir sinematik profil sunar.
// Titremeleri ve NaN patlamalarını engelleyecek şekilde tamamen stabilize edilmiştir.

uniform float RT_Exposure <
    ui_type = "slider";
    ui_min = 0.5; ui_max = 2.0;
    ui_label = "Pozlama (Exposure)";
    ui_tooltip = "Görüntünün genel aydınlık seviyesi. Doğal görünüm için 1.0 önerilir.";
> = 1.0;

uniform float RT_Contrast <
    ui_type = "slider";
    ui_min = 0.5; ui_max = 1.5;
    ui_label = "Kontrast";
> = 1.05;

uniform float RT_Saturation <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 2.0;
    ui_label = "Renk Doygunluğu (Saturation)";
    ui_tooltip = "Gerçekçilik için ETS2'nin aşırı doygunluğunu hafif kısmak iyi olabilir.";
> = 0.95;

uniform float RT_CAS_Strength <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 1.0;
    ui_label = "LumaSharpen Keskinlik";
    ui_tooltip = "Görüntüyü doğal şekilde keskinleştirir. Kenar patlaması yapmaz.";
> = 0.6;

texture texColor : COLOR;
sampler sColor { Texture = texColor; };

// ==========================================
// 1. Pass: Nötral Doğal Tonlama (Natural Color Grading)
// ==========================================
void ColorGrading_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float3 color : SV_Target) {
    float3 originalColor = tex2D(sColor, texcoord).rgb;
    
    // Güvenlik: NaN veya Infinity değerlerini temizle (Siyah ekran / kırmızı kenar hatasını önler)
    if (any(isnan(originalColor)) || any(isinf(originalColor))) {
        originalColor = float3(0.0, 0.0, 0.0);
    }
    
    // sRGB'den Lineer uzaya
    float3 linearColor = pow(max(originalColor, 0.0), 2.2);
    
    // Pozlama
    linearColor *= RT_Exposure;

    // ETS2'nin soluk renkleri yerine doğal bir S-Curve (Logaritmik Kontrast)
    // Bu, beyazların patlamasını yumuşatır, siyahları tatlı bir derinliğe çeker.
    float3 x = max(0.0, linearColor);
    float3 retColor = (x * (6.2 * x + 0.5)) / (x * (6.2 * x + 1.7) + 0.06);

    // Kontrast
    retColor = saturate((retColor - 0.5) * RT_Contrast + 0.5);

    // Renk Doygunluğu (Saturation)
    float luma = dot(retColor, float3(0.2126, 0.7152, 0.0722));
    retColor = lerp(float3(luma, luma, luma), retColor, RT_Saturation);

    // Tekrar sRGB'ye dön (monitör için)
    color = pow(max(retColor, 0.0), 1.0 / 2.2);
}

// ==========================================
// 2. Pass: Doğal Keskinleştirme (LumaSharpen Yaklaşımı)
// ==========================================
// CAS'ın yarattığı NaN patlamalarını ve titremeleri (haloing) çözen güvenli metot.
void Sharpen_PS(float4 vpos : SV_Position, float2 texcoord : TEXCOORD, out float3 color : SV_Target) {
    float3 center = tex2D(sColor, texcoord).rgb;
    
    if (RT_CAS_Strength <= 0.01) {
        color = center;
        return;
    }

    float2 off = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT);
    
    float3 n = tex2D(sColor, texcoord + float2(0.0, -off.y)).rgb;
    float3 s = tex2D(sColor, texcoord + float2(0.0, off.y)).rgb;
    float3 w = tex2D(sColor, texcoord + float2(-off.x, 0.0)).rgb;
    float3 e = tex2D(sColor, texcoord + float2(off.x, 0.0)).rgb;
    
    // Çevredeki 4 pikseli topla ve blur oluştur
    float3 blur = (n + s + w + e) * 0.25;
    
    // Merkez ile blur arasındaki fark, yüksek frekanslı (keskin) detayları verir
    float3 diff = center - blur;
    
    // Keskinliği aşırıya kaçmamak için sınırla (Halo önleyici)
    diff = clamp(diff, -0.05, 0.05);
    
    // Orijinal renge keskinliği ekle
    color = saturate(center + diff * RT_CAS_Strength * 3.0);
}

technique OpticNext_RealTone
{
    pass {
        VertexShader = PostProcessVS;
        PixelShader = ColorGrading_PS;
    }
    pass {
        VertexShader = PostProcessVS;
        PixelShader = Sharpen_PS;
    }
}
