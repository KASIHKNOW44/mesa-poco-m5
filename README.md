# Mesa for Rock / Stone

Mesa Panfrost (OpenGL ES) and PanVK (Vulkan) builds for the **Redmi 11 Prime 4G (rock)** and **Xiaomi POCO M5 (stone)**.

Both devices use the MediaTek **MT6789** platform with an **Arm Mali-G57 MC2** GPU. This project maintains one shared Android build target for both devices.

## Status

- ARM64 build: passed in the previous validated build.
- ARM32 build: passed in the previous validated build.
- POCO M5 (stone): generated Mesa and PanVK libraries have been tested by the maintainer.
- Redmi 11 Prime 4G (rock): runtime testing has not yet been confirmed.

Build success and device validation are separate. A successful CI run confirms compilation and packaging; it does not guarantee compatibility with every ROM or vendor image.

## What this project builds

The build produces the following Android graphics libraries for both 64-bit and 32-bit processes:

- `libEGL_mesa.so`
- `libGLESv1_CM_mesa.so`
- `libGLESv2_mesa.so`
- `libgallium_dri.so`
- `vulkan.panvk.so`

The EGL/GLES libraries use `RUNPATH=$ORIGIN` to locate the adjacent Gallium library.

The output is packaged as the `mesa-rock-stone.zip` GitHub Actions artifact. It contains shared libraries only; it is not a boot image, kernel, firmware, recovery image, or ready-to-flash installer.

## Target platform

| Component | Configuration |
|---|---|
| Devices | Redmi 11 Prime 4G (`rock`), Xiaomi POCO M5 (`stone`) |
| SoC | MediaTek MT6789 |
| GPU | Arm Mali-G57 MC2 |
| Kernel GPU interface | Mali KBASE / Job Manager (`r32p1`) |
| Android baseline | Android 16 / API 36 |
| Vendor API | 31 |
| Build ABIs | `arm64-v8a`, `armeabi-v7a` |
| Android graphics mapper | HIDL Mapper 4.0 |

## Build

GitHub Actions is the reference build environment.

1. Open [the build workflow](.github/workflows/build.yml).
2. Select **Android Mesa library package** and run the workflow.
3. Keep the default Mesa ref and NDK version unless testing another combination.
4. Download the `mesa-rock-stone` artifact from the completed workflow run.

See the [build documentation](docs/BUILD.md) for source inputs, build modes, and pipeline details.

## Repository layout

```text
.github/workflows/build.yml   GitHub Actions build workflow
scripts/build-mesa.sh         Mesa configuration and compilation
scripts/package-artifact.sh   Library staging and ZIP packaging
docs/BUILD.md                 Build inputs and pipeline
docs/DEVICE.md                Device baseline and validation
docs/ARCHITECTURE.md          Build flow and package layout
```

## Integration notes

This repository contains build automation and packaging scripts. Mesa is fetched from a separate source repository, and proprietary device files are staged during the build rather than committed here.

Runtime compatibility depends on the ROM, vendor mapper/gralloc implementation, Android linker namespaces, graphics loaders, SELinux policy, and kernel KBASE interface. A Mali GPU or a similar Android version alone does not establish compatibility.

Only `rock` and `stone` are in scope. Do not replace the stock graphics stack without a device-specific deployment plan and a tested rollback path.

## Credits and licensing

- [Mesa](https://www.mesa3d.org/) provides the graphics stack and driver framework.
- [riza220201/mesa-mobile](https://github.com/riza220201/mesa-mobile) is the upstream Android-focused reference for this work.
- [Anomali1304/mesa-mobile](https://github.com/Anomali1304/mesa-mobile) is the Mesa source fork configured by this build.

The MIT license in this repository applies to its original build scripts and documentation only. Mesa and other third-party components retain their respective licenses.
