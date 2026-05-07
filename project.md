# Proje: ETS2 (Prism3D) için ReShade Shader Geliştirme

## Hedefler
- Euro Truck Simulator 2 (Prism3D motoru) için ReShade kullanılarak yüksek performanslı ve gerçekçi grafik shader'ları (HLSL) geliştirmek.
- Hedef donanım: GTX 1650 (NVIDIA Turing) gibi orta segment kartlarda yüksek performans ve optimize sonuçlar elde etmek.

## Teknikler ve Gereksinimler
### 1. Görsel Veri Çıkarımı
- **Depth Buffer:** `Generic Depth` eklentisi ile derinlik verisini almak, `RESHADE_DEPTH_INPUT_IS_REVERSED` vb. ayarlarla doğrusal (linear) derinlik elde etmek.
- **Normal Haritası (Normal Reconstruction):** Prism3D forward rendering kullandığı için gerçek yüzey normallerini derinlik farklarından türetmek (örn. 5-tap perspektif doğru algoritmalar).
- **Luminance:** Dinamik olarak renk verisinden türeterek parlak alan eşiklemeleri (threshold) yapmak.

### 2. Fiziksel Tabanlı Aydınlatma (PBR)
- Cook-Torrance BRDF, GGX dağılımı (NDF), Schlick-GGX geometri fonksiyonu, Fresnel-Schlick.
- Enerji korunumu prensipleri, iletken (metal) ve yalıtkan (dielektrik) ayrımı.

### 3. Ambient Occlusion (AO) ve Global Illumination (GI)
- **GTAO / SSAO:** Ekran uzayı ortam karartması, yarım küre derinlik örneklemesi.
- **Bent Normals (Eğilmiş Normaller):** Işığın en çok geldiği yönü hesaplayarak gereksiz karartmaları önlemek.
- **SSGI:** Ekran uzayı yansımaları ve renk yansıtması, düşük çözünürlükte (half-res) hesaplayıp AO ile harmanlama.

### 4. Ekran Uzayı Yansımaları (SSR)
- DDA (Digital Differential Analyzer) algoritması.
- Performans için Hiyerarşik Z-Buffer (Hi-Z) ve ikili arama (Binary Search) ile rafinasyon.

### 5. Zamansal Teknikler (Temporal)
- TAA, reprojeksiyon ve hız vektörleri (Velocity Buffer yoksa optik akış veya kamera hareketi yaklaşımı).
- Ghosting önlemek için Color Clamping ve Mahalle Örneklemesi (AABB).
- Stokastik örneklemelerde beyaz gürültü yerine Mavi Gürültü (Blue Noise) kullanımı.

### 6. Post-Processing
- **Bloom:** Yüksek performanslı Dual Kawase Bloom (downsample/upsample).
- **Tonemapping:** ACES filmik tonlama eğrisi.
- **Hareket Bulanıklığı (Motion Blur):** Piksel hızı tahmini, blue noise ile jitter, depth threshold ile keskin kenarların korunması.

### 7. Gürültü Giderme (Denoising)
- SVGF (Spatiotemporal Variance-Guided Filter) ve Kenar Duyarlı A-Trous Wavelet Filtresi.

### 8. Donanım Optimizasyonu (GTX 1650 / Turing)
- Eşzamanlı FP32 ve INT32 yürütme.
- Yarım hassasiyet (FP16 / min16float / half) kullanımı (Tonemapping, Bloom gibi post-process işlemleri için).
- Dallanma (Branching) yönetimi ve `[flatten]` kullanımı.
- Erken derinlik testi (Early-Z) ve Stencil maskeleme ile gereksiz piksel işlemelerinden kaçınma.

### 9. ReShade Addon & SCS SDK Entegrasyonu (C++ & Telemetry)
- **SCS Software SDK:** RenCloud/SCS-Software-SDK kullanılarak oyun içi telemetri verileri (araç hızı, rotasyon, kamera hareketleri) DLL üzerinden okunacak.
- **ReShade Addon:** Bu telemetri verileri C++ tabanlı bir ReShade eklentisi (addon) geliştirilerek ReShade ortamına aktarılacak.
- **HLSL İletişimi:** Addon, oyun motorunun veremediği Velocity Buffer gibi bilgileri veya hızı uniform / texture buffer olarak HLSL shader'larına besleyerek, optik akışa kıyasla %100 kesin fiziksel hareket bulanıklığı (Motion Blur) ve zamansal efektlerin (TAA vb.) uygulanmasını sağlayacak.

### 10. Renk Yönetimi ve Real Tone (ACES, Fake HDR, CAS)
- **Raw Film Log & ACEScct:** Doğrusal (Linear) ışığı Film Log uzayına taşıyıp kontrast ezilmesini önlemek. ACES (IDT, LMT, RRT, ODT) pipeline'ını VRAM kullanmadan, doğrudan ALU matris hesaplamalarıyla uygulamak.
- **Fake HDR (SDR to HDR):** LDR (0-1) renk verisini tersine mühendislikle (Inverse Tone Mapping) >1000 nit seviyelerine (scRGB veya HDR10 hissi) genişleterek parlama noktalarını fiziksel doğruluğa oturtmak.
- **Çevreye Duyarlı Adaptasyon & Dinamik Tint:** Ortamdaki luma (parlaklık) değerlerine göre beyaz dengesini (White Balance) ve renk sıcaklığını dinamik ayarlayan matematiksel adaptasyon modelleri.
- **Fiziksel Bloom (Optik Saçılma):** 13-Tap Karis Average downsampling ile firefly (tırtıklanma) önleyici, enerji korunumlu optik lens saçılması.
- **AMD CAS & LumaSharpen:** Görüntünün kontrastlı bölgelerini analiz edip "halo" efekti oluşturmadan TAA bulanıklığını gideren mikro detay keskinleştirme algoritmaları.
