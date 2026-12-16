# Meridian in Unreal Engine 5.9

This is a Windows C++ renderer and survey camera for the same landscape exported by the adjacent Meridian game. The season, lighting, vegetation, surveyor pose and objects come from a single snapshot. The Linux desktop, Wayland windows, walking animations and input routing live in the Godot experiment. Unreal opens only the 3D landscape.

## Explore

Double-click `Explore.cmd` in a prepared Windows copy. The launcher uses the local editor in game mode, in a 1600 × 940 window capped at 160 FPS. The first launch can take a minute or more to compile shaders.

| Control | Action |
| --- | --- |
| W / A / S / D | Fly forward, strafe left, fly backward, strafe right |
| E / Q | Rise / descend |
| Right-drag or arrow keys | Look around |
| Left Shift | Travel four times faster |
| Wheel | Adjust travel speed |
| R or Home | Return to the exported camera and default speed |
| Esc | Exit |

The camera flies freely through geometry. The surveyor and all exported props stay in place.

## Make a fresh Windows copy

Use the sibling experiment's Linux setup and a Windows-local destination of your choice. From `experiments/meridian` in WSL, copy the small project and bake the current world. Use a new folder for the first run. The bake requires a working Wayland session.

```bash
dest=/mnt/d/Code/Meridian/unreal
mkdir -p "$dest/Content/Meridian"
cp -R unreal/{Config,Source,Tools,Explore.cmd,Run.ps1,Meridian.uproject,README.md,.gitignore} "$dest/"
cp game/field/alpine.png "$dest/Content/Meridian/"
./run.sh -- --bake="$dest/Content/Meridian/Landscape.mrd"
```

The binary snapshot and the Windows copy of the sky are ignored by Git. Re-run the bake after scene changes. The engine module loads an updated snapshot on the next launch without another C++ build.

Install Unreal Engine 5.9 with the Windows target and Visual Studio 2022 C++ Build Tools including MSVC 14.44, a Windows SDK and a .NET Framework SDK. The launcher looks in the current user's Epic Games folder and Program Files. For another installation use `-EngineRoot 'D:\Epic Games\UE_5.9'` or set `UE_5_9_ROOT` in the current PowerShell. Run the following in the Windows `unreal` folder.

```powershell
.\Run.ps1 -Build -Offscreen -VerifyControls
.\Explore.cmd
```

For a machine that has only the C++ tools and Windows SDK, `.\Run.ps1 -Build -PrepareSdk -Offscreen` also prepares the .NET Framework headers and x64 import libraries required by UnrealBuildTool. This optional switch downloads Microsoft's 4.6.2 SDK cabinet, verifies the pinned SHA-256 and Microsoft signature, and extracts the needed files beneath `Saved`. The AutoSDK path applies only to the build and is restored afterwards. No MSI installation or registry change is required. Use `-Build` after editing C++ or updating the engine.

## Check the renderer

The calibration test generates its own tiny MRD in `Saved`, separately from the exported world. It exercises a controller's movement, turning, reset and right-drag, validates 500 viewport draws, checks camera projection, color and front/back winding in a real PNG, and verifies rejection of an invalid vertex index. The final negative test deliberately emits a malformed-mesh error. No OS input is synthesized.

```powershell
.\Tools\Test-Meridian.ps1
.\Run.ps1 -Offscreen -Sweep -Width 1600 -Height 940
.\Run.ps1 -Offscreen -Sweep -Width 3840 -Height 1600
.\Tools\Measure-Meridian.ps1 -Adapters @(0,1)
```

The last command repeats the two resolutions on both adapters for three rounds each. On a single-GPU computer use `-Adapters @(0)` instead. Each interval uses 360 warm-up and 2,400 timed draws. The CSV, scene captures and individual logs go to a uniquely named folder under `Saved`. See the [measurements](../evidence/README.md) for results on the development PC.

- `-Adapter N` chooses the Direct3D adapter index. Check the adapter printed by the script on each machine.
- `-Samples 1`, `2` or `4` changes MSAA. The default is 2.
- `-Scene 'C:\path\Scene.mrd'` selects an alternate world. `-Sky 'C:\path\alpine.png'` replaces its final sky mesh. For `Landscape.mrd` the launcher detects the adjacent PNG or the one in `../game/field`. `-UseMeshSky` keeps the fallback dome.
- `-Offscreen` uses the editor command binary with a real D3D11 offscreen viewport. `-Capture` accepts a new PNG path, otherwise a unique filename is generated under `Saved`. Keep measurements separate from interactive sessions.
- The optional `-Sweep` moves the view through a deterministic lateral and yaw cycle during measurement. The PNG returns to the original framing. The default probe warms up for 300 frames, then measures 1,200. Override with `-Warmup` and `-Frames`.

Each probe counts completed game-viewport draw submissions, compares them to the requested frame count and waits for the GPU at each measurement boundary. Mean FPS is draws divided by elapsed wall time, including the final GPU drain. The median and 95th percentile describe game-thread tick spacing. Readback and PNG encoding happen after the timed interval. These offscreen throughput figures exclude display synchronization, Wayland app composition and device input latency. A long final GPU drain can increase the maximum frame time.

## Rendering details

UE uses its empty Entry map, Direct3D 11, forward shading, a compact RGBA8 scene buffer and 2× MSAA. Lumen, Nanite, ray tracing, mesh shadows, eye adaptation and post-processing are disabled. The engine's unlit vertex-color material and a project-local gamma of one preserve the baked sRGB values. Geometry batches share a material and submit each source triangle once. A scene view extension scopes two-sided rasterization to this world, preserving both faces of open leaves and cloth without duplicating indices. Each batch is static with collision and navigation disabled. The optional sky wraps a cylinder of painted color over a camera-centered sphere, matching the mirrored yaw, elevation, horizon haze and zenith blend of `game/field/sky.gdshader`. The renderer prepares the sky texture once at load.

The offline exporter in `game/mrd.gd` and `game/bake_detail.gd` clips nearby foliage to its opacity contour, welds edge vertices, samples the stitched flags and bakes a view of the viaduct reflection. The Linux version shades these surfaces at runtime. The Windows comparison holds the time of day, water reflection, foliage and pose still.

`MRD1` is little-endian. The header is four magic bytes, six float32 values for camera position and direction, a float32 vertical FOV in degrees, and a uint32 mesh count. Each mesh begins with uint32 vertex and index counts. A vertex contains three float32 coordinates and four RGBA bytes. Indices are uint32 triangle lists. The renderer maps Godot coordinates (x, y, z) in metres to Unreal coordinates (-z, x, y) in centimetres, multiplying by 100. Source data is opaque. Limits are 256 MiB per snapshot, four million vertices and 24 million indices per individual mesh. Generated shader cache, binaries and logs are disposable.

The launcher uses UE's editor assets and project-local filesystem shader cache. Shipping a standalone build would require cooking the materials, staging the exported world and replacing the editor-only startup command. This project intentionally keeps the comparison independent of the production checkout.
