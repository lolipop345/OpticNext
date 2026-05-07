#pragma once
#include "ReShade.fxh"

// ------------------------------------------------------------------------------------------------
// OpticNext_Math.h - Işık Hızında Hesaplayıcı (Fast Math Engine) v2.0
// ------------------------------------------------------------------------------------------------
// PBR, Motion Blur (UE5-stil, 4-pass), Tonemapping ve ACES formülleri.
// DEĞIŞIKLIK: CalculatePixelVelocity artık float speed yerine float3 viewSpaceLinearVel alıyor.
// Bu sayede yanal drift (şerit değiştirme), tümsek titremeleri de doğru hesaplanıyor.

// Kararlılık için 32-bit (float) zorlanmıştır (16-bit taşkınlarını önler).
#define FAST_HALF float
#define FAST_HALF2 float2
#define FAST_HALF3 float3
#define FAST_HALF4 float4

#define PI 3.14159265359
#define HALF_PI 1.57079632679
#define FAR_PLANE 1000.0

namespace Math
{
    // ==========================================
    // 1. Uzay & Geometri (View Space & Normals)
    // ==========================================

    float3 GetViewPos(float2 uv) {
        float z = ReShade::GetLinearizedDepth(uv) * FAR_PLANE;
        float2 clipPos = uv * 2.0 - 1.0;
        clipPos.y *= -1.0;
        clipPos.x *= (float)BUFFER_WIDTH / (float)BUFFER_HEIGHT;
        return float3(clipPos * z, z);
    }

    // 5-Tap Perspektif Doğru Normal Rekonstrüksiyonu (NaN Korumalı)
    float3 ReconstructNormal(float2 uv) {
        float2 off = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT);
        float3 pC = GetViewPos(uv);
        float3 pL = GetViewPos(uv + float2(-off.x, 0));
        float3 pR = GetViewPos(uv + float2( off.x, 0));
        float3 pT = GetViewPos(uv + float2(0, -off.y));
        float3 pB = GetViewPos(uv + float2(0,  off.y));

        float3 dpL = pC - pL, dpR = pR - pC;
        float3 dpT = pC - pT, dpB = pB - pC;

        float3 ddx = dot(dpL, dpL) < dot(dpR, dpR) ? dpL : dpR;
        float3 ddy = dot(dpT, dpT) < dot(dpB, dpB) ? dpT : dpB;

        float3 crossVec = cross(ddx, ddy);
        float sqLen = dot(crossVec, crossVec);

        // NaN koruma: normalize sıfır vektörde bozulur
        float3 n = sqLen > 0.000001 ? crossVec * rsqrt(sqLen) : float3(0.0, 0.0, 1.0);
        if (n.z > 0.0) n = -n;
        return n;
    }

    // ==========================================
    // 2. Telemetri Tabanlı Güneş & Çevre Hesaplayıcı
    // ==========================================

    float3 CalculateSunDirection(float gameTimeMinutes) {
        float angle = ((gameTimeMinutes / 1440.0) - 0.25) * PI * 2.0;
        return normalize(float3(cos(angle), sin(angle), 0.3));
    }

    float3 CalculateSunColor(float3 sunDir) {
        float sunIntensity = saturate(sunDir.y * 2.0);
        float blend = saturate(pow(max(sunDir.y, 0.0), 0.5));
        return lerp(float3(1.0, 0.4, 0.1), float3(1.0, 0.95, 0.9), blend) * sunIntensity;
    }

    // -------------------------------------------------------------------
    // 3. PBR & SSGI Hesaplayıcıları
    // -------------------------------------------------------------------
    
    // Stabil Gürültü (Bayer Matrix) - TAA Jitter'ından etkilenmez, %100 sabittir!
    float Bayer4x4(float2 vpos) {
        int2 p = int2(vpos.xy) % 4;
        const float b[16] = {
            0.0625, 0.5625, 0.1875, 0.6875,
            0.8125, 0.3125, 0.9375, 0.4375,
            0.2500, 0.7500, 0.1250, 0.6250,
            1.0000, 0.5000, 0.8750, 0.3750
        };
        return b[p.y * 4 + p.x];
    }

    float IGN(float2 pixelPos) {
        float3 magic = float3(0.06711056, 0.00583715, 52.9829189);
        return frac(magic.z * frac(dot(pixelPos, magic.xy)));
    }

    // Güneşi Dünya Uzayından Kamera Uzayına (View Space) Çevirir
    float3 GetSunViewDir(float gameTimeMinutes, float3 truckRotation, float3 headRotation) {
        float3 sunW = CalculateSunDirection(gameTimeMinutes);
        
        // SCS_Rotation ve SCS_HeadRotation (1.0 = 360 derece)
        float yaw = (truckRotation.y + headRotation.x) * 2.0 * PI;
        float pitch = (truckRotation.x + headRotation.y) * 2.0 * PI;
        
        // Yaw Döndürme
        float cY = cos(-yaw), sY = sin(-yaw);
        float3 sunV;
        sunV.x = sunW.x * cY - sunW.z * sY;
        sunV.y = sunW.y;
        sunV.z = sunW.x * sY + sunW.z * cY;
        
        // Pitch Döndürme
        float cP = cos(-pitch), sP = sin(-pitch);
        float3 sunV2;
        sunV2.x = sunV.x;
        sunV2.y = sunV.y * cP - sunV.z * sP;
        sunV2.z = sunV.y * sP + sunV.z * cP;
        
        // Kamera uzayında Y ekseni aşağıya doğrudur (ReShade standardı)
        sunV2.y = -sunV2.y;
        
        return normalize(sunV2);
    }

    float CalculateBounceLuminance(float3 sampleColor) {
        return dot(sampleColor, float3(0.2126, 0.7152, 0.0722));
    }

    float CalculateHorizonOcclusion(float3 V, float3 L, float3 N, float distanceSq, float radiusSq) {
        float NoL = max(0.0, dot(N, L) * rsqrt(distanceSq + 0.0001));
        float falloff = max(0.0, 1.0 - distanceSq / max(radiusSq, 0.0001));
        return NoL * falloff;
    }

    // ==========================================
    // 4. MOTION BLUR - Hız Hesaplayıcıları (v2.0)
    // ==========================================
    // 4. MOTION BLUR & Hız Hesaplayıcıları
    // ==========================================

    float SoftDepthCompare(float depthCurrent, float depthSample, float threshold) {
        return saturate(1.0 - abs(depthCurrent - depthSample) / max(threshold, 0.0001));
    }

    float GetDynamicWeight(float depth, float nearThreshold) {
        return smoothstep(nearThreshold * 0.8, nearThreshold * 1.2, depth);
    }

    // -------------------------------------------------------------------
    // CalculatePixelVelocity v7.0 - ODAK VE ODAK DIŞI (Kamera Uzayı)
    // -------------------------------------------------------------------
    // Kullanıcının "Sağ cama bakınca çok hızlı bulanıklaşır, öne bakınca
    // normal görünür" isteğini birebir simüle eden Gerçek Kamera Uzayı
    // (Camera Space Projection) algoritmasıdır.
    // -------------------------------------------------------------------
    float2 CalculatePixelVelocity(
        float2 uv,
        float  depth,
        float  speed,
        float3 headRotation, // SCS_HeadRotation (Kamera açısı)
        float3 angularVel,
        float  shutterAngle,
        float  targetFPS
    )
    {
        // 1. Sabit Pozlama Süresi (Jitter Yok Edici)
        float exposureTime = (shutterAngle / 360.0) / max(targetFPS, 1.0);
        float dt = exposureTime;

        // 2. Tırın Hızını Kamera Uzayına Dönüştürme (Sağa bakınca yanal akış)
        // SCS_HeadRotation.x genellikle Yaw (Sağa/Sola bakma) eksenidir.
        // SCS SDK'da 1.0 = 360 derece (tam tur) şeklindedir.
        float yaw = headRotation.x * 2.0 * PI;
        float pitch = headRotation.y * 2.0 * PI;
        
        float cosY = cos(yaw);
        float sinY = sin(yaw);
        float cosP = cos(pitch);
        float sinP = sin(pitch);
        
        // Tır ileri (+Z) doğru 'speed' hızıyla gidiyorsa, Kameranın (Gözün)
        // açısından bakıldığında dış dünya ters yöne (-Z) doğru hareket ediyordur.
        // Sağa (Yaw = 90) baktığında, ileri hız kameranın Soluna (-X) akar.
        float V_cam_x = speed * -sinY;
        float V_cam_y = speed * -sinP; // Aşağı/Yukarı bakış etkisi
        float V_cam_z = speed * cosY * cosP;

        // 3. Ekran Uzayına İzdüşüm
        float2 center = float2(0.5, 0.5);
        float aspect = (float)BUFFER_WIDTH / (float)BUFFER_HEIGHT;
        float2 dir = uv - center;
        dir.x *= aspect;

        float safeDepth = max(depth, 1.0);
        
        // İleri/Geri hareketin (Z ekseni) ekrandaki radyal etkisi
        float forwardSpeed = (V_cam_z * dt) / safeDepth;
        float2 radialVel = dir * forwardSpeed;
        
        // Sağa/Sola veya Yukarı/Aşağı hareketin (X, Y) ekrandaki yanal (Pan) etkisi
        float fovScale = 0.8;
        float2 panVel = float2(V_cam_x, V_cam_y) * dt / safeDepth * fovScale;

        // Tırın Kendi Ekseni Etrafında Dönüşü (Direksiyon)
        float2 angularPan = float2(angularVel.y, -angularVel.x) * dt * 0.5;

        float2 finalVel = radialVel + panVel + angularPan;
        finalVel.x /= aspect; // UV uzayına geri döndür
        
        return finalVel;
    }
    
    // McGuire Koni Fonksiyonu: Hız izindeki piksellerin ağırlığını belirler.
    float ConeWeight(float dist, float velLen) {
        return saturate(1.0 - dist / max(velLen, 0.0001));
    }
    
    // McGuire Silindir Fonksiyonu: Arka plan nesnelerinin ön planın arkasına yayılmasını engeller
    float CylinderWeight(float dist, float velLen) {
        return min(velLen / max(dist, 0.0001), 1.0);
    }



    // ==========================================
    // 5. COLOR GRADING, ACES & REAL TONE MATH
    // ==========================================

    float3 sRGBToLinear(float3 color) { return pow(max(color, 0.0), 2.2); }
    float3 LinearTosRGB(float3 color) { return pow(max(color, 0.0), 1.0 / 2.2); }

    float3 InverseToneMap(float3 color, float maxBrightness) {
        float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
        float expandedLuma = luma / max(1.0 - luma, 0.01);
        return color * (expandedLuma / max(luma, 0.0001)) * maxBrightness;
    }

    float3 ACESFitted(float3 color) {
        const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
        return saturate((color * (a * color + b)) / (color * (c * color + d) + e));
    }

    // ==========================================
    // 6. EYE ADAPTATION & BLOOM MATEMATİĞİ
    // ==========================================

    float3 KarisAverage(float3 col) {
        float luma = dot(col, float3(0.2126, 0.7152, 0.0722)) * 0.25;
        return col / (1.0 + luma);
    }

    float CalculateEyeAdaptation(float currentLuma, float targetLuma, float frametime, float speedDarkToLight, float speedLightToDark) {
        float diff = targetLuma - currentLuma;
        float speed = (diff > 0.0) ? speedDarkToLight : speedLightToDark;
        float safeDelta = clamp(frametime * 0.001, 0.001, 0.1);
        return currentLuma + diff * (1.0 - exp(-safeDelta * speed));
    }

    float CalculateBlindingEffect(float centerLuma, float threshold) {
        return max(0.0, centerLuma - threshold);
    }

    // ==========================================
    // 7. YÜZEY VE NESNE ALGILAYICI MATEMATİĞİ
    // ==========================================
    // "Buzlu Cam" ve TAA Titreme hatalarını yok eden, tamamen Geometrik (Derinlik+Normal)
    // analizine dayanan kesin ve pürüzsüz "Aynı Hızdaki Nesne" (Co-Mover) tespiti.
    
    float GetCoMoverMask(float3 curNormal, float curDepth, float3 prevNormal, float prevDepth) {
        float normalDiff = 1.0 - saturate(dot(curNormal, prevNormal));
        
        // ESKİ HATA: Uzak mesafeler için derinlik farkını bağıl (bölerek) hesaplıyordum.
        // Gökyüzü 1000 metrede olduğu için bağıl fark sıfır çıkıyor ve gökyüzünü "araç" sanıyordu!
        // YENİ ÇÖZÜM: Mutlak metre farkı kullanıyoruz. 
        float depthDiffAbs = abs(curDepth - prevDepth);
        
        // Yol Koruması
        float isRoad = smoothstep(0.9, 1.0, abs(curNormal.y));
        
        // Gökyüzü Koruması (Gökyüzü asla bir araç veya tekerlek olamaz)
        float isSky = step(990.0, curDepth);
        
        // Yapay Zeka Kararı:
        // Derinlik farkı kareden kareye 2 metreden az değişiyorsa bu bizimle aynı hızdadır!
        // Toleransı artırıyoruz çünkü süspansiyon sarsıntıları ve ufak hız farkları (89 km/h vs 90 km/h) olabilir.
        float staticFactor = saturate(1.0 - normalDiff * 5.0) 
                           * saturate(1.0 - depthDiffAbs * 0.5);
                           
        return staticFactor * (1.0 - isRoad) * (1.0 - isSky);
    }

    // ==========================================
    // 8. TEKERLEK (WHEEL) ALGILAYICI MATEMATİĞİ
    // ==========================================
    // TAA titremelerini aşmak için sadece Derinlik ve Normal haritasına güvenir.
    
    float GetWheelMask(float3 curNormal, float curDepth, float3 prevNormal, float prevDepth) {
        float normalDiff = 1.0 - saturate(dot(curNormal, prevNormal));
        float depthDiffAbs = abs(curDepth - prevDepth);
        
        float isRoad = smoothstep(0.9, 1.0, abs(curNormal.y));
        float isSky = step(990.0, curDepth);
        
        // Sadece 40 metreden yakın objeler tekerlek olabilir. (Uzak dağların tekerlek sanılmasını önler!)
        float isNear = 1.0 - smoothstep(30.0, 40.0, curDepth); 
        
        // Şart 1: Bize olan mesafesi aynı kalıyor (Mutlak derinlik değişimi çok az)
        float depthStable = saturate(1.0 - depthDiffAbs * 5.0);
        
        // Şart 2: Yüzey geometrisi (Normal) sürekli yön değiştiriyor (Jantlar dönüyor!)
        float normalChanging = smoothstep(0.02, 0.2, normalDiff);
        
        // Eğer derinlik sabitse AMA normal değişiyorsa = Tekerlek!
        return depthStable * normalChanging * (1.0 - isRoad) * (1.0 - isSky) * isNear;
    }
}