#!/usr/bin/env bash
set -euo pipefail

# Build Mesa for Redmi 11 Prime 4G (rock) and POCO M5 (stone).
# Both devices share the MT6789 / Mali-G57 MC2 platform target.
# Default mode builds against the Android platform and device sysroot.
# MESA_BUILD_MODE=smoke enables the non-installable CI smoke configuration.

NDK=${1:?Pass the installed Android NDK path}
MESA=${2:?Pass the Mesa source checkout path}
AOSP_ROOT=${3:-${AOSP_ROOT:-}}
DEVICE_SYSROOT=${4:-${DEVICE_SYSROOT:-}}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${OUT:-"$ROOT/out"}
HOST="$MESA/host-tools"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
MODE=${MESA_BUILD_MODE:-real}
API=${ANDROID_PLATFORM_API:-36}
NDK_API=${ANDROID_NDK_API:-31}

if [[ ! -x "$BIN/clang" || ! -x "$BIN/clang++" ]]; then
  echo "NDK LLVM compiler not found: $BIN/clang (or clang++)" >&2
  exit 2
fi

if [[ "$MODE" != smoke ]]; then
  [[ -n "$AOSP_ROOT" && -d "$AOSP_ROOT" ]] || {
    echo "Real build requires AOSP_ROOT containing Android platform headers" >&2
    exit 2
  }
  [[ -n "$DEVICE_SYSROOT" && -d "$DEVICE_SYSROOT" ]] || {
    echo "Real build requires DEVICE_SYSROOT containing shared Rock/Stone vendor headers/libs/pkgconfig" >&2
    exit 2
  }
fi

mkdir -p "$OUT" "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

# Host tools must come from the exact Mesa checkout used for the target build.
if [[ ! -f "$HOST/build.ninja" ]]; then
  meson setup "$HOST" "$MESA" \
    -Dbuildtype=release \
    -Dplatforms= \
    -Dgallium-drivers= \
    -Dvulkan-drivers= \
    -Dtools=panfrost \
    -Dgallium-rusticl=false \
    -Dpanfrost-rust=false \
    -Dprecomp-compiler=enabled \
    -Dinstall-precomp-compiler=true \
    -Dllvm=enabled \
    -Dmesa-clc=enabled \
    -Dinstall-mesa-clc=true \
    -Dglx=disabled \
    -Degl=disabled \
    -Dopengl=false \
    -Dstatic-libclc=all
fi
ninja -C "$HOST"

for name in mesa_clc vtn_bindgen2 panfrost_compile; do
  tool=$(find "$HOST" -type f -name "$name" -perm -u+x -print -quit)
  [[ -n "$tool" ]] || { echo "Missing host tool: $name" >&2; exit 3; }
  ln -sf "$tool" "$HOME/.local/bin/$name"
done

# Extra AOSP include roots. DEVICE_SYSROOT is intentionally external: vendor
# binaries and extracted proprietary files must never be committed here.
aosp_includes=()
if [[ "$MODE" != smoke ]]; then
  for d in \
    "$AOSP_ROOT/system/core/libcutils/include" \
    "$AOSP_ROOT/system/core/liblog/include" \
    "$AOSP_ROOT/system/core/libsync/include" \
    "$AOSP_ROOT/system/core/libutils/include" \
    "$AOSP_ROOT/system/core/libsystem/include" \
    "$AOSP_ROOT/system/core/libnativewindow/include" \
    "$AOSP_ROOT/system/core/libhardware/include" \
    "$AOSP_ROOT/hardware/libhardware/include" \
    "$AOSP_ROOT/frameworks/native/libs/nativebase/include" \
    "$AOSP_ROOT/frameworks/native/libs/gralloc/types/include" \
    "$AOSP_ROOT/frameworks/native/libs/binder/ndk/include_cpp" \
    "$AOSP_ROOT/frameworks/native/libs/binder/ndk/include_ndk" \
    "$AOSP_ROOT/frameworks/native/libs/binder/ndk/include_platform" \
    "$AOSP_ROOT/frameworks/native/libs/nativewindow/include" \
    "$AOSP_ROOT/frameworks/native/libs/ui/include" \
    "$AOSP_ROOT/frameworks/native/vulkan/include" \
    "$AOSP_ROOT/hardware/interfaces/graphics/mapper/4.0" \
    "$AOSP_ROOT/hardware/interfaces/graphics/mapper/stable-c/include"; do
    [[ -d "$d" ]] && aosp_includes+=("$d")
  done
fi

build_one() {
  local triple="$1" api_triple="$2" cpu_family="$3" cpu="$4"
  local build_dir="$OUT/$triple"
  local cross_file="$OUT/$triple.ini"
  local abi_lib="$DEVICE_SYSROOT/lib/$triple"
  local abi_pc="$DEVICE_SYSROOT/pkgconfig/$triple"
  local include_args=""
  local lib_args=""

  # Meson reads pkg_config_libdir from the cross file, so filtering only the
  # PKG_CONFIG_LIBDIR environment variable is insufficient.
  local filtered_pc="$OUT/pkgconfig-$triple"
  if [[ "$MODE" != smoke ]]; then
    rm -rf "$filtered_pc"
    mkdir -p "$filtered_pc"
    shopt -s nullglob
    for pc_file in "$abi_pc"/*.pc "$DEVICE_SYSROOT/pkgconfig"/*.pc; do
      pc_name=$(basename "$pc_file")
      case "$pc_name" in
        ui.pc) continue ;;
      esac
      [[ -e "$filtered_pc/$pc_name" ]] || ln -s "$pc_file" "$filtered_pc/$pc_name"
    done
    shopt -u nullglob
  fi

  if [[ "$MODE" != smoke ]]; then
    [[ -d "$abi_lib" ]] || { echo "Missing ABI library dir: $abi_lib" >&2; exit 2; }
    [[ -d "$abi_pc" ]] || { echo "Missing ABI pkg-config dir: $abi_pc" >&2; exit 2; }
    # Use VNDK platform libc++ headers so C++ symbols match std::__1
    # exported by libhidlbase, Mapper 4.0 and libgralloctypes.
    # VNDK 31's locale_bionic.h unconditionally includes the pre-API-21
    # *_l fallback. NDK Bionic ctype.h provides these functions for API 31,
    # so remove only that obsolete fallback include to avoid duplicate
    # inline definitions while retaining the platform libc++ ABI.
    local locale_header="$DEVICE_SYSROOT/platform-cxx/include/support/android/locale_bionic.h"
    if [[ -f "$locale_header" ]]; then
      # Idempotent: ARM64 and ARM32 share this staged sysroot, so the
      # second ABI build must accept a header already patched by the first.
      if grep -qF '#include <support/xlocale/__posix_l_fallback.h>' "$locale_header"; then
        sed -i '\|#include <support/xlocale/__posix_l_fallback.h>|d' "$locale_header"
      fi
      if grep -qF '#include <support/xlocale/__posix_l_fallback.h>' "$locale_header"; then
        echo "Failed to remove obsolete libc++ locale fallback include." >&2
        exit 2
      fi
    else
      echo "Missing VNDK platform libc++ locale_bionic.h" >&2
      exit 2
    fi
    include_args+=" '-I$DEVICE_SYSROOT/platform-cxx/include', '-I$DEVICE_SYSROOT/platform-cxx/cxxabi',"
    for d in "${aosp_includes[@]}" "$DEVICE_SYSROOT/include"; do
      [[ -d "$d" ]] && include_args+=" '-I$d',"
    done
    for d in \
      "$DEVICE_SYSROOT/include/system/libhidl/base/include" \
      "$DEVICE_SYSROOT/include/system/libhidl/transport/include" \
      "$DEVICE_SYSROOT/include/system/libfmq/base" \
      "$DEVICE_SYSROOT/include/system/libhwbinder/include" \
      "$DEVICE_SYSROOT/include/system/libbase/include" \
      "$DEVICE_SYSROOT/include/external/fmtlib/include" \
      "$DEVICE_SYSROOT/include/system/core/libutils/include" \
      "$DEVICE_SYSROOT/include/system/core/libcutils/include" \
      "$DEVICE_SYSROOT/include/system/core/libcutils/include_outside_system" \
      "$DEVICE_SYSROOT/include/system/core/libsystem/include" \
      "$DEVICE_SYSROOT/include/system/core/libprocessgroup/include" \
      "$DEVICE_SYSROOT/include/system/logging/liblog/include_vndk" \
      "$DEVICE_SYSROOT/include/frameworks/native/libs/binder/ndk/include_cpp" \
      "$DEVICE_SYSROOT/include/frameworks/native/libs/binder/ndk/include_ndk" \
      "$DEVICE_SYSROOT/include/frameworks/native/libs/binder/ndk/include_platform" \
      "$DEVICE_SYSROOT/include/frameworks/native/libs/gralloc/types/include"; do
      [[ -d "$d" ]] && include_args+=" '-I$d',"
    done
    # Use the NDK's bionic headers, not VNDK34's generated vendor libc headers.
    # Mixing both defines sockaddr_storage twice and other libc ABI types conflict.
    while IFS= read -r d; do
      include_args+=" '-I$d',"
    done < <(find "$DEVICE_SYSROOT/include/generated-headers" -type d \
      \( -name gen -o -path '*/gen/include' \) \
      ! -path '*/generated-headers/bionic/*' 2>/dev/null | sort -u)
    # LibDRM headers are staged in the Android sysroot by the workflow.
    [[ -f "$DEVICE_SYSROOT/include/libdrm/xf86drm.h" ]] && include_args+=" '-I$DEVICE_SYSROOT/include/libdrm',"
    lib_args="'-L$abi_lib'"
  fi

  cat > "$cross_file" <<EOF_CROSS
[constants]
ndk_path = '$NDK'
ndk_bin = ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin'
ndk_sysroot = ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/sysroot'

[binaries]
ar = ndk_bin / 'llvm-ar'
pkg-config = '/usr/bin/pkg-config'
c = [ndk_bin / 'clang', '--target=${api_triple}${NDK_API}', '--sysroot=' + ndk_sysroot]
cpp = [ndk_bin / 'clang++', '--target=${api_triple}${NDK_API}', '--sysroot=' + ndk_sysroot, '-nostdinc++', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables']
strip = ndk_bin / 'llvm-strip'

[built-in options]
c_args = [$include_args]
cpp_args = [$include_args]
# Link Android platform APIs only when a target actually references them.
# PanVK uses AHardwareBuffer_* and must resolve those symbols from libandroid.
# --as-needed prevents unrelated EGL/GLES/Gallium DSOs from acquiring a
# spurious DT_NEEDED entry merely because this library is on the link line.
c_link_args = [$lib_args, '-lsync']
# VNDK libc++ exports std::__1 and must be linked explicitly: -nostdlib++
# suppresses Clang's automatic NDK libc++ (__ndk1), and the DRI target's
# static C++ objects do not inherit Mapper's pkg-config -lc++ dependency.
# Keep it even before static archives; otherwise --as-needed drops it.
cpp_link_args = [$lib_args, '-lsync', '-nostdlib++', '-Wl,--no-as-needed', '-lc++', '-Wl,--as-needed']

[properties]
sys_root = ndk_sysroot
pkg_config_libdir = '$filtered_pc'

[host_machine]
system = 'android'
cpu_family = '$cpu_family'
cpu = '$cpu'
endian = 'little'
EOF_CROSS

  local platform_args=(
    -Dbuildtype=release
    -Ddefault_library=static
    --cross-file "$cross_file"
    -Dplatforms=android
    -Dplatform-sdk-version="$API"
    -Dandroid-libbacktrace=disabled
    -Dpanfrost-kmds=kbase,panthor
    -Dpanfrost-rust=false
    -Dgallium-rusticl=false
    -Dllvm=disabled
    -Dvulkan-drivers=panfrost
    -Dmesa-clc=system
    -Dprecomp-compiler=system
    -Dgallium-drivers=panfrost
    -Dglx=disabled
    -Dgbm=disabled
    -Dopengl=false
    -Dglvnd=disabled
    -Dzstd=disabled
    -Dvideo-codecs=
  )

  if [[ "$MODE" == smoke ]]; then
    # Build the five-library payload with Android stubs for CI smoke testing.
    # This output is not intended for device installation.
    platform_args+=(
      -Dandroid-stub=true
      -Degl=enabled
      -Dgles1=enabled
      -Dgles2=enabled
      -Degl-lib-suffix=_mesa
      -Dgles-lib-suffix=_mesa
    )
  else
    # Build libdrm from the pinned Mesa subproject as a static dependency.
    # This preserves the expected output layout (no DT_NEEDED libdrm.so) and avoids depending
    # on a vendor libdrm being present for both ARM64 and ARM32.
    # Meson probes Android and mapper dependencies during setup.
    # VNDK31 supplies link libraries; VNDK34 supplies generated AIDL/HIDL headers.
    # ui.pc is excluded so Mesa selects the HIDL Mapper 4.0 implementation.
    export PKG_CONFIG_LIBDIR="$filtered_pc"
    export PKG_CONFIG_SYSROOT_DIR=""
    if ! pkg-config --exists 'android.hardware.graphics.mapper >= 4.0'; then
      echo "Android Mapper 4.0 pkg-config dependency is missing" >&2
      exit 5
    fi
    if [[ -e "$filtered_pc/ui.pc" ]]; then
      echo "ui.pc must remain excluded to select HIDL Mapper 4.0" >&2
      exit 5
    fi
    platform_args+=(
      -Dandroid-stub=false
      -Degl=enabled
      -Dgles1=enabled
      -Dgles2=enabled
      -Degl-lib-suffix=_mesa
      -Dgles-lib-suffix=_mesa
      -Dmesa-clc=system
      -Dprecomp-compiler=system
      -Dallow-fallback-for=libdrm
    )
  fi

  if [[ "$MODE" != smoke ]]; then
    # VNDK34 ships generated Graphics Common AIDL V4 headers, while the
    # Android 16 Mesa source enables API-35+ ChromaSiting values. Their stable
    # AIDL wire values are 4 and 5, but the V4 C++ enum omits their names.
    # Use the stable numeric values so this source also builds against V4.
    python3 - "$MESA/src/util/u_gralloc/u_gralloc_imapper4_api.cpp" <<'PY'
import pathlib, sys

p = pathlib.Path(sys.argv[1])
s = p.read_text()
replacements = {
    "case ChromaSiting::COSITED_VERTICAL:": "case static_cast<ChromaSiting>(4):",
    "case ChromaSiting::COSITED_BOTH:": "case static_cast<ChromaSiting>(5):",
}
for old, new in replacements.items():
    old_count = s.count(old)
    new_count = s.count(new)
    # ARM64 and ARM32 build from the same Mesa checkout. Accept the
    # already-patched form on the second ABI, but reject ambiguous states.
    if old_count == 1 and new_count == 0:
        s = s.replace(old, new, 1)
    elif old_count == 0 and new_count == 1:
        pass
    else:
        raise SystemExit(
            f"Expected exactly one original or patched form for {old!r} in {p}; "
            f"found original={old_count}, patched={new_count}"
        )
p.write_text(s)
PY
    python3 - "$MESA/src/panfrost/vulkan/meson.build" <<'PY'
import pathlib, sys

panvk = pathlib.Path(sys.argv[1])
s = panvk.read_text()
needle = "panvk_deps = []"
replacement = "panvk_deps = []\nif with_platform_android\n  panvk_deps += dep_android\nendif"
if "panvk_deps += dep_android" not in s:
    if needle not in s:
        raise SystemExit("Could not safely locate PanVK dependency block")
    panvk.write_text(s.replace(needle, replacement, 1))
PY
  fi

  rm -rf "$build_dir"
  if [[ "$MODE" != smoke ]]; then
    # Fail early unless the VNDK libc++ headers really produce std::__1.
    local abi_probe="$OUT/$triple-platform-cxx-abi.cpp"
    local abi_probe_obj="$OUT/$triple-platform-cxx-abi.o"
    cat > "$abi_probe" <<'EOF_ABI'
#include <string>
std::string mesa_platform_cxx_abi_probe(std::string value) { return value; }
EOF_ABI
    "$BIN/clang++" --target="${api_triple}${NDK_API}" \
      --sysroot="$NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot" \
      -nostdinc++ -I"$DEVICE_SYSROOT/platform-cxx/include" \
      -I"$DEVICE_SYSROOT/platform-cxx/cxxabi" \
      -c "$abi_probe" -o "$abi_probe_obj"
    if ! "$BIN/llvm-nm" --demangle "$abi_probe_obj" | grep -Fq 'std::__1::basic_string'; then
      echo "Platform C++ ABI probe failed: expected std::__1, not NDK std::__ndk1" >&2
      "$BIN/llvm-nm" --demangle "$abi_probe_obj" >&2 || true
      exit 7
    fi
    echo "Verified platform C++ ABI: std::__1 ($triple)."
  fi
  meson setup "$build_dir" "$MESA" "${platform_args[@]}"
  if [[ "$MODE" != smoke ]]; then
    if ! ninja -C "$build_dir" -t commands | grep -Fq 'u_gralloc_imapper4_api.cpp'; then
      echo "Mapper 4.0 was not selected: u_gralloc_imapper4_api.cpp is absent" >&2
      meson configure "$build_dir" >&2 || true
      exit 5
    fi
    echo "Verified: u_gralloc_imapper4_api.cpp is in the Ninja build graph."
  fi
  ninja -C "$build_dir"

  mkdir -p "$OUT/artifacts/$triple"
  # Keep the Android library filenames expected by the packaging layout.
  local outputs=(libEGL_mesa.so libGLESv1_CM_mesa.so libGLESv2_mesa.so libgallium_dri.so)
  for name in "${outputs[@]}"; do
    found=$(find "$build_dir" -type f -name "$name" -print -quit)
    if [[ -z "$found" ]]; then
      echo "Expected output not found: $name ($triple)" >&2
      find "$build_dir" -type f -name '*.so' | head -80 >&2 || true
      exit 4
    fi
    "$BIN/llvm-strip" --strip-debug "$found" || true
    cp -f "$found" "$OUT/artifacts/$triple/$name"
  done

  # Mesa's Vulkan ICD target is renamed to the Android HAL module name used by
  # The Android HAL layout: /vendor/lib{,64}/hw/vulkan.panvk.so.
  local vk_found=""
  for candidate in vulkan.panvk.so vulkan.panfrost.so libvulkan_panfrost.so; do
    vk_found=$(find "$build_dir" -type f -name "$candidate" -print -quit)
    [[ -n "$vk_found" ]] && break
  done
  if [[ -z "$vk_found" ]]; then
    echo "PanVK was requested but no Vulkan Panfrost ICD was produced ($triple)." >&2
    find "$build_dir" -type f -name '*.so' | head -100 >&2 || true
    exit 4
  fi
  "$BIN/llvm-strip" --strip-debug "$vk_found" || true
  cp -f "$vk_found" "$OUT/artifacts/$triple/vulkan.panvk.so"

  # Vendor modules must not depend on framework-only libandroid.so.
  # Android native-window and hardware-buffer APIs are provided by LL-NDK
  # libnativewindow.so on the target device.
  for artifact in "$OUT/artifacts/$triple"/*.so; do
    if "$BIN/llvm-readelf" -d "$artifact" | grep -Fq 'Shared library: [libandroid.so]'; then
      echo "Forbidden vendor dependency libandroid.so in $(basename "$artifact") ($triple)" >&2
      exit 6
    fi
  done
  if ! "$BIN/llvm-readelf" -d "$OUT/artifacts/$triple/vulkan.panvk.so" |
       grep -Fq 'Shared library: [libnativewindow.so]'; then
    echo "PanVK is missing DT_NEEDED libnativewindow.so ($triple)" >&2
    exit 6
  fi
}

build_one aarch64-linux-android aarch64-linux-android aarch64 armv8
if [[ "${BUILD_ARM32:-true}" == true ]]; then
  build_one armv7a-linux-androideabi armv7a-linux-androideabi arm armv7-a
else
  echo "Skipping ARM32 build (BUILD_ARM32=false)."
fi

if [[ "$MODE" == smoke ]]; then
  echo "Smoke outputs are under $OUT/artifacts (not installable)."
else
  echo "Real Android outputs are under $OUT/artifacts."
  echo "Validate DT_NEEDED against the target device vendor mapper before packaging."
fi
