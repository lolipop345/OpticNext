#pragma once

// ------------------------------------------------------------------------------------------------
// OpticNext_Telemetry.fxh - SCS Software SDK Telemetry Variables via Texture (Perf Mode Safe)
// ------------------------------------------------------------------------------------------------
// Performans Modu açıkken ReShade'in "uniform" değişkenleri sabitlemesini önlemek için,
// C++ eklentisi (Addon) telemetri verilerini 6x1 RGBA32F formatında bir dokuya yazar.

texture texOpticNextTelemetry { Width = 7; Height = 1; Format = RGBA32F; };
sampler sOpticNextTelemetry { Texture = texOpticNextTelemetry; };

// ------------------------------------------------------------------------------------------------
// Veri Okuma Makroları (Shader'lar için sanki bir değişkenmiş gibi çalışır)
// ------------------------------------------------------------------------------------------------
#define SCS_LinearVelocity  (tex2Dfetch(sOpticNextTelemetry, int2(0,0)).xyz)
#define SCS_AngularVelocity (float3(tex2Dfetch(sOpticNextTelemetry, int2(0,0)).w, tex2Dfetch(sOpticNextTelemetry, int2(1,0)).xy))
#define SCS_Speed           (tex2Dfetch(sOpticNextTelemetry, int2(1,0)).z)
#define SCS_GameTime        (tex2Dfetch(sOpticNextTelemetry, int2(1,0)).w)

#define SCS_Rotation        (tex2Dfetch(sOpticNextTelemetry, int2(2,0)).xyz)
#define SCS_TelemetryActive (tex2Dfetch(sOpticNextTelemetry, int2(2,0)).w)

#define SCS_Position        (tex2Dfetch(sOpticNextTelemetry, int2(3,0)).xyz)

#define SCS_Lights          (tex2Dfetch(sOpticNextTelemetry, int2(4,0)))
#define SCS_ExtraData       (tex2Dfetch(sOpticNextTelemetry, int2(5,0)))
#define SCS_HeadRotation    (tex2Dfetch(sOpticNextTelemetry, int2(6,0)).xyz)
