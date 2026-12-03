# ashmem 内核模块（Android 15/16 必需）

## 背景

Android 13+ 移除 ashmem 后，redroid 用 `androidboot.use_memfd=true` 可以启动；但 **Android 15/16** 的 SurfaceFlinger 仍会因为没有 `/dev/ashmem` 崩溃：

```
F libc: Fatal signal 6 ... surfaceflinger
E ashmem: Unable to open ashmem device: No such file or directory
```

对应上游 issue：redroid-doc #571、#934。

## 方案

从 `remote-android/redroid-modules` 编译 `ashmem_linux.ko`，适配 fnOS 的 **6.18.18.c1276-trim** 内核。

### 适配点（`patches/ashmem-6.18.patch`）

| 原代码 | 6.18 改法 |
|---|---|
| `register_shrinker(&shrinker)` / `unregister_shrinker` | `shrinker_alloc()` + `shrinker_register()` + `shrinker_free()` |
| `vma->vm_flags &= ~...`（只读） | `vm_flags_clear(vma, ...)` |
| `current->mm->get_unmapped_area`（已移除） | 删除该 f_op 覆盖 |
| `kallsyms_lookup_name()`（不导出） | kprobe 解析 `shmem_zero_setup` |

## 编译

```bash
sudo bash scripts/build-ashmem.sh
```

等价步骤：

```bash
K=$(uname -r)
cd /path/to/build/rmods
curl -fL -o m.tgz "https://gh-proxy.com/https://github.com/remote-android/redroid-modules/archive/refs/heads/master.tar.gz"
tar xzf m.tgz && cd redroid-modules-master
patch -p1 < /path/to/patches/ashmem-6.18.patch
cd ashmem
make -C /lib/modules/$K/build M=$PWD modules

mkdir -p /lib/modules/$K/updates
cp ashmem_linux.ko /lib/modules/$K/updates/
depmod -a
echo ashmem_linux > /etc/modules-load.d/redroid-ashmem.conf
modprobe ashmem_linux
```

## 验证

```bash
ls -l /dev/ashmem          # crw-rw-rw- 10, 263
lsmod | grep ashmem
```

容器侧还需要设备节点，控制台创建实例时会自动加：

```
--device /dev/ashmem:/dev/ashmem
```

## 注意

- **内核升级后必须重编**：`.ko` 与内核版本/ABI 绑定。升级 fnOS 后如果 Android 15/16 又起不来，先看 `ls /dev/ashmem`。
- `depmod` 可能提示 `fstatat(... alternatives)`，无害。
- 模块是 GPL v2，未签名内核（fnOS 没开 `CONFIG_MODULE_SIG`）可以直接加载。
