# Build

This page documents the workflow in [`.github/workflows/build.yml`](../.github/workflows/build.yml). GitHub Actions is the reference build environment.

## Inputs

| Input | Current selection |
|---|---|
| Mesa source | [`Anomali1304/mesa-mobile`](https://github.com/Anomali1304/mesa-mobile), `main` by default |
| Shared Rock/Stone vendor tree | [`proprietary_vendor_xiaomi_rock`](https://github.com/Asmodeus7999/proprietary_vendor_xiaomi_rock), `lineage-23.2` |
| LineageOS platform headers | `lineage-23.2` |
| VNDK 31 / 34 | Android Git, `master` / `main` |
| Android NDK | `28.2.13676358` by default |
| Android SDK / NDK target | API 36 / API 31 |
| Runner | `ubuntu-24.04` |

The workflow accepts `mesa_ref` and `ndk_version` inputs. Other source repositories currently use branch names, which are mutable; consult the run logs for the exact checked-out revisions.

## Pipeline

1. Install host dependencies and Android SDK/NDK.
2. Fetch the selected Mesa revision.
3. Stage shared Rock/Stone vendor libraries and pkg-config metadata.
4. Stage VNDK libraries, C++ headers, and Android graphics headers.
5. Build Mesa host tools.
6. Cross-compile ARM64 and ARM32 targets.
7. Check Mapper 4.0 selection and selected ELF dependencies.
8. Package the expected libraries and set EGL/GLES `RUNPATH` to `$ORIGIN`.
9. Upload the `mesa-rock-stone` ZIP artifact.

## Build modes

- `MESA_BUILD_MODE=real` (default): requires `AOSP_ROOT` and `DEVICE_SYSROOT`; produces the device-targeted build.
- `MESA_BUILD_MODE=smoke`: uses Android stubs for CI smoke testing. Smoke output is not intended for installation.

## Local invocation

A local build needs the Android NDK, Mesa checkout, Android/LineageOS headers, and a staged shared Rock/Stone sysroot. The workflow is the canonical reference for preparing those inputs.

```sh
MESA_BUILD_MODE=real \
AOSP_ROOT=/path/to/aosp \
DEVICE_SYSROOT=/path/to/device-sysroot \
bash scripts/build-mesa.sh /path/to/android-ndk /path/to/mesa

bash scripts/package-artifact.sh
```

Generated files belong under `out/`; do not commit staged vendor files or build products.