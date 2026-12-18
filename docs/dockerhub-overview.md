# Docker Hub 仓库 README 文案

仓库：<https://hub.docker.com/r/sytyn/redroid>

## 怎么添加到 Docker Hub

Docker CLI 的 `docker push` **不会**上传仓库 README，需要单独在网页或 API 设置：

1. 打开 <https://hub.docker.com/r/sytyn/redroid>
2. 在页面顶部找到 **Edit**（或 Overview 区域的编辑按钮 / Add a README）
3. 填写：
   - **Short description**：`Self-built Android 10-17 ANGLE (Vulkan/Mali-G610) redroid images for RK3588 / fnOS`
   - **Full description / About**：粘贴下方 Markdown
4. `Save` 即可。
5. 顺便在仓库设置里加 Topics：`redroid`, `android`, `angle`, `mali`, `rk3588`, `fnos`, `docker`

也可以用 Docker Hub API 更新描述（需要先在 Docker Hub → Account settings → Security 创建 Access Token）：

```bash
curl -X PATCH https://hub.docker.com/v2/repositories/sytyn/redroid/ \
  -H "Authorization: Bearer <DOCKER_HUB_PAT>" \
  -H "Content-Type: application/json" \
  -d '{
    "description": "Self-built Android 10-17 ANGLE (Vulkan/Mali-G610) redroid images for RK3588 / fnOS",
    "full_description": "...Markdown 内容..."
  }'
```

> 仅推镜像不需要 PAT；更新仓库说明/设置需要 PAT 或网页登录。

## 可直接粘贴的 Docker Hub README

```markdown
# redroid-fnos — Android 10–17 ANGLE for RK3588 / fnOS

Self-built **arm64** Android images for [redroid](https://github.com/remote-android/redroid-doc)
on RK3588 / RK3588S with **ANGLE over Vulkan (Mali-G610)**.

Built from AOSP + redroid patches, with Mali-G610 userspace/ANGLE injected.
Tested on fnOS (Orange Pi 5 Plus, kernel 6.18, Mali CSF driver `/dev/mali0`).

## Images

| Tag | Android | Renderer | GPU mode |
|---|---|---|---|
| `17.0.0-angle` | Android 17 | ANGLE (Vulkan / Mali-G610) | `guest` |
| `16.0.0-angle` | Android 16 | ANGLE (Vulkan / Mali-G610) | `guest` |
| `15.0.0-angle` | Android 15 | ANGLE (Vulkan / Mali-G610) | `guest` |
| `14.0.0-angle` | Android 14 | ANGLE (Vulkan / Mali-G610) | `guest` |
| `13.0.0-angle` | Android 13 | ANGLE (Vulkan / Mali-G610) | `mali` |
| `12.0.0-angle` | Android 12 | ANGLE (Vulkan / Mali-G610) | `mali` |
| `11.0.0-angle` | Android 11 | ANGLE (Vulkan / Mali-G610) | `mali` |
| `10.0.0-angle` | Android 10 | ANGLE (Vulkan / Mali-G610) | `mali` |

- Architecture: **linux/arm64** only.
- All images use ANGLE (`ro.hardware.egl=angle`, `ro.hardware.vulkan=rk3588`) on top of the
  Mali-G610 Vulkan driver.
- Default resolution: 720×1280 @ 320 dpi (can be overridden with `androidboot.redroid_*`).
- `17.0.0-angle` is the version verified on fnOS (Android 17, full fresh `/data` boot:
  `sys.boot_completed=1`, ANGLE Mali-G610, zero crash logcat lines and tombstones, launcher focused).

## Requirements

- RK3588 / RK3588S host with Mali-G610 kernel driver (`/dev/mali0`) and Vulkan userspace support
- Docker with `--privileged` (or equivalent device mapping for `/dev/mali0`)
- For Android 15/16/17: host `/dev/ashmem` available

## Quick start

```bash
docker pull sytyn/redroid:17.0.0-angle

docker run -d --name redroid17 \
  --privileged \
  --cap-drop=SYS_BOOT \
  --security-opt label=disable \
  -p 5597:5555 \
  -v /data/android17angle:/data \
  sytyn/redroid:17.0.0-angle \
  androidboot.redroid_gpu_mode=guest \
  androidboot.redroid_width=720 \
  androidboot.redroid_height=1280 \
  androidboot.redroid_dpi=320 \
  androidboot.redroid_fps=60 \
  androidboot.use_memfd=false \
  ro.adb.secure=0
```

Check boot / renderer:

```bash
adb connect 127.0.0.1:5597
adb -s 127.0.0.1:5597 shell getprop sys.boot_completed
adb -s 127.0.0.1:5597 shell dumpsys SurfaceFlinger | grep GLES
# GLES: Google Inc. (ARM), ANGLE (ARM, Vulkan 1.3.231 (Mali-G610 ...), ...)
```

## Notes

- `use_memfd=false` is required for the Mali/ANGLE graphics stack.
- `--cap-drop=SYS_BOOT` is strongly recommended: it prevents an Android container from
  triggering a host poweroff/reboot (especially on Android 15–17).
- Android 10–13 angle containers use `androidboot.redroid_gpu_mode=mali`; Android 14–17 use `guest`.
  The console built for fnOS sets these flags automatically.
- None of these ANGLE images include the old fake WiFi/Bluetooth/GNSS userspace stack
  (that was only in the previous `*-a-mali-wifi-bt` images); Android's normal network stack still works via container networking.
- These images are intended for **RK3588 / fnOS** hardware; on other GPUs the ANGLE Vulkan backend
  will not work.
- No Google Play / GApps included.
```
