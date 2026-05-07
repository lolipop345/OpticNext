# OpticNext: Next-Gen Graphics for Euro Truck Simulator 2

![OpticNext Banner](OpticNext%20Banner.png)

OpticNext is an open-source graphics enhancement project for Euro Truck Simulator 2 (ETS2). It aims to bridge the gap between legacy simulation visuals and modern rendering standards by implementing advanced post-processing techniques, shader optimizations, and real-time telemetry-driven effects.

## Core Features

- **Advanced Shaders:** Implementation of high-fidelity Ambient Occlusion and dynamic lighting refinements.
- **Cinematic Motion:** Custom-tuned motion blur algorithms designed for high-speed simulation immersion.
- **Telemetry Integration:** Integration with the ETS2 Telemetry SDK to allow real-time visual adjustments based on vehicle data.
- **Performance Optimized:** Built with a focus on maintaining stable frame rates while maximizing visual fidelity.

## Installation

> [!IMPORTANT]
> This project requires the SCS Telemetry SDK to function correctly. Please follow the steps below carefully.

### 1. Prerequisites (SCS SDK Plugin)
Before installing OpticNext, you must set up the telemetry bridge:
1. Download the latest SDK plugin from [RenCloud/scs-sdk-plugin](https://github.com/RenCloud/scs-sdk-plugin).
2. Navigate to your Euro Truck Simulator 2 installation directory (typically `steamapps/common/Euro Truck Simulator 2/bin/win_x64/`).
3. Create a folder named `plugins` if it does not already exist.
4. Place the downloaded SDK binary files into the `plugins/` folder.

### 2. Getting OpticNext
Check the **Releases** section for pre-compiled binaries.

**If no release is available or you prefer to build from source:**
1. Clone the repository to your local machine.
2. Ensure you have **CMake** and **MSVC (Visual Studio)** installed.
3. Run CMake to generate the project files.
4. Compile the `addon` project using MSVC to generate the necessary binaries.
5. Move the compiled addon files to the appropriate game directory as specified in the project documentation.

### 3. Final Step
Activate the mod via the in-game Mod Manager and ensure the plugin is authorized to load upon game startup.

## Technical Overview

OpticNext leverages custom HLSL shaders and post-processing layers to enhance the game's lighting engine. The project focuses on creating a "next-gen" atmosphere without compromising the core simulation experience.

- **Stack:** HLSL, C#, CMake, ETS2 Telemetry SDK.
- **Objective:** High-fidelity visual overhaul with minimal latency.

## Contributing

Contributions are welcome from the community.
- **AI-Assisted Contributions:** We fully support and encourage the use of AI tools (Claude, Gemini, Copilot, etc.) in Pull Requests to improve code quality and documentation.
- **Bug Reports:** Please use the GitHub Issues tab to report bugs or suggest new features.

## License

This is an open-source project. When using or redistributing these assets, please provide attribution to the original repository.

---
*Maintained by [lolipop345](https://github.com/lolipop345)*