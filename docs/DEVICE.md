# Devices

## Unified target

| Codename | Device | SoC | GPU |
|---|---|---|---|
| `rock` | Redmi 11 Prime 4G | MediaTek MT6789 | Arm Mali-G57 MC2 |
| `stone` | Xiaomi POCO M5 | MediaTek MT6789 | Arm Mali-G57 MC2 |

The build stages vendor libraries from the shared `vendor_xiaomi_rock` tree and selects Mesa's HIDL Mapper 4.0 integration.

## Supported target

| Item | Baseline |
|---|---|
| Devices | Redmi 11 Prime 4G (`rock`) and Xiaomi POCO M5 (`stone`) |
| SoC | MediaTek MT6789 |
| GPU | Arm Mali-G57 MC2 |
| Kernel GPU interface | Mali KBASE / Job Manager |
| Kernel DDK family | `r32p1` |
| Android integration baseline | Android 16 / API 36 |
| Vendor API level | 31 |
| Build ABIs | ARM64 and ARM32 |

The shared vendor graphics stack exposes Android Graphics Mapper 4.0. The build stages the relevant vendor dependencies and selects Mesa's HIDL Mapper 4.0 integration.

## Validation

The maintainer has confirmed that the generated Mesa/PanVK libraries work on a POCO M5 (`stone`). Runtime validation on Redmi 11 Prime 4G (`rock`) has not yet been confirmed. This records a successful test on the maintainer's device and software environment; it is not a guarantee for every ROM, vendor image, or firmware revision.

Build success and runtime validation are separate:

- **CI validation** checks compilation and packaging.
- **Device validation** checks the generated libraries in a specific device environment.

## Runtime considerations

Compatibility can depend on the vendor mapper/gralloc implementation, Android linker namespaces, EGL/Vulkan loader configuration, SELinux policy, deployment location, and kernel KBASE interface.

## Scope

Only Redmi 11 Prime 4G (`rock`) and POCO M5 (`stone`) are in scope. The package contains shared libraries, not a kernel, boot image, firmware, or complete installer. Any deployment method must be assessed for the exact ROM and include a reliable recovery path.