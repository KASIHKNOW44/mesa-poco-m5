#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${OUT:-"$ROOT/out"}
ART="$OUT/artifacts"
STAGE="$OUT/package-stage"
ZIP="$ART/mesa-rock-stone.zip"
ARM32="$ART/armv7a-linux-androideabi"
ARM64="$ART/aarch64-linux-android"
FILES=(libEGL_mesa.so libGLESv1_CM_mesa.so libGLESv2_mesa.so libgallium_dri.so)
VULKAN=vulkan.panvk.so

command -v patchelf >/dev/null || { echo "patchelf is required to normalize Android RUNPATH" >&2; exit 2; }

# Complete package: EGL/GLES/Gallium under egl/, PanVK HAL under hw/.
for file in "${FILES[@]}" "$VULKAN"; do
  [[ -s "$ARM64/$file" ]] || { echo "Missing ARM64 output: $ARM64/$file" >&2; exit 2; }
  if [[ "${PACKAGE_ARM64_ONLY:-false}" != true ]]; then
    [[ -s "$ARM32/$file" ]] || { echo "Missing ARM32 output: $ARM32/$file" >&2; exit 2; }
  fi
done

rm -rf "$STAGE"
mkdir -p "$STAGE/lib64/egl" "$STAGE/lib64/hw" "$ART"
if [[ "${PACKAGE_ARM64_ONLY:-false}" != true ]]; then
  mkdir -p "$STAGE/lib/egl" "$STAGE/lib/hw"
fi

for file in "${FILES[@]}"; do
  if [[ "${PACKAGE_ARM64_ONLY:-false}" != true ]]; then
    install -m 0644 "$ARM32/$file" "$STAGE/lib/egl/$file"
  fi
  install -m 0644 "$ARM64/$file" "$STAGE/lib64/egl/$file"
done

if [[ "${PACKAGE_ARM64_ONLY:-false}" != true ]]; then
  install -m 0644 "$ARM32/$VULKAN" "$STAGE/lib/hw/$VULKAN"
fi
install -m 0644 "$ARM64/$VULKAN" "$STAGE/lib64/hw/$VULKAN"

# EGL/GLES load libgallium_dri.so from the same egl/ directory.
# Use an explicit origin-relative path instead of Mesa's upstream DRI layout.
for abi_dir in "$STAGE/lib/egl" "$STAGE/lib64/egl"; do
  [[ -d "$abi_dir" ]] || continue
  for file in libEGL_mesa.so libGLESv1_CM_mesa.so libGLESv2_mesa.so; do
    patchelf --set-rpath '$ORIGIN' "$abi_dir/$file"
    [[ "$(patchelf --print-rpath "$abi_dir/$file")" == '$ORIGIN' ]] || {
      echo "RUNPATH normalization failed: $abi_dir/$file" >&2
      exit 3
    }
  done
done

rm -f "$ZIP"
(cd "$STAGE" && zip -X -q -r "$ZIP" lib lib64)
echo "Created $ZIP"
unzip -l "$ZIP"
