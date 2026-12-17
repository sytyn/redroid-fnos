#!/usr/bin/env python3
"""Port redroid A15 boot patches (redroid-patches/android-15.0.0_r1) to the
AOSP 17 source tree at the given path.  Idempotent: skips edits already made.
Usage: python3 port-redroid-patches17.py [/path/to/aosp17]
"""
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else "/path/to/aosp17")


def edit(rel, old, new, count=1):
    p = ROOT / rel
    s = p.read_text()
    if new in s:
        return
    if old not in s:
        raise SystemExit(f"pattern not found in {rel}:\n{old[:200]}")
    if s.count(old) != count:
        raise SystemExit(f"pattern appears {s.count(old)} times in {rel} (want {count})")
    p.write_text(s.replace(old, new))
    print(f"patched {rel}")


# system/libhwbinder: HIDL counterpart of frameworks/native IPCThreadState hack.
# Without a non-null calling SID, hwservicemanager aborts in
# getBinderCallingContext() (CHECK_EQ(getServingStackPointer(), nullptr)).
edit("system/libhwbinder/IPCThreadState.cpp",
     '            mCallingPid = tr.sender_pid;\n'
     '            mCallingSid = reinterpret_cast<const char*>(tr_secctx.secctx);\n'
     '            mCallingUid = tr.sender_euid;\n',
     '            mCallingPid = tr.sender_pid;\n'
     '            mCallingSid = "HACKED";\n'
     '            mCallingUid = tr.sender_euid;\n')

# system/core/init mount_namespace.cpp: with a single mount namespace
# (bootstrap_ns_id == default_ns_id) setns() to the same namespace fails with
# EINVAL, breaking post-fs-data at enter_default_mount_ns.
edit("system/core/init/mount_namespace.cpp",
     'Result<void> SwitchToMountNamespaceIfNeeded(MountNamespace target_mount_namespace) {\n'
     '    if (IsRecoveryMode()) {\n'
     '        // we don\'t have multiple namespaces in recovery mode or if apex is not updatable\n'
     '        return {};\n'
     '    }\n'
     '\n'
     '    const std::string current_namespace_id = GetMountNamespaceId();\n',
     'Result<void> SwitchToMountNamespaceIfNeeded(MountNamespace target_mount_namespace) {\n'
     '    if (IsRecoveryMode()) {\n'
     '        // we don\'t have multiple namespaces in recovery mode or if apex is not updatable\n'
     '        return {};\n'
     '    }\n'
     '    if (bootstrap_ns_id == default_ns_id) {\n'
     '        // redroid: single mount namespace, nothing to switch\n'
     '        return {};\n'
     '    }\n'
     '\n'
     '    const std::string current_namespace_id = GetMountNamespaceId();\n')

# packages/modules/Connectivity/bpf/netd: do not abort netd when eBPF/bpfloader
# setup fails in a container (netd main already ignores a non-zero return).
edit("packages/modules/Connectivity/bpf/netd/NetdUpdatable.cpp",
     '    if (!ret.ok()) {\n'
     '        LOG(ERROR) << __func__ << ": Failed: " << ret.error().message();\n'
     '        abort();\n'
     '    }\n'
     '    return 0;\n',
     '    if (!ret.ok()) {\n'
     '        LOG(ERROR) << __func__ << ": Failed: " << ret.error().message();\n'
     '        return -1;  // redroid: continue without bpf\n'
     '    }\n'
     '    return 0;\n')

# system/core/init: container-safe shutdown paths
# - never write to /proc/sysrq-trigger (procfs is host-global and a privileged
#   container writing "i" kills every process on the host)
edit("system/core/init/reboot_utils.h",
     '#define PROC_SYSRQ "/proc/sysrq-trigger"',
     '#define PROC_SYSRQ "/dev/null" // redroid container safety')
# - never invoke the reboot syscall from the container
edit("system/core/init/reboot_utils.cpp",
     'void __attribute__((noreturn)) RebootSystem(unsigned int cmd, const std::string& rebootTarget,\n'
     '                                            const std::string& reboot_reason) {\n'
     '    LOG(INFO) << "Reboot ending, jumping to kernel";\n',
     'void __attribute__((noreturn)) RebootSystem(unsigned int cmd, const std::string& rebootTarget,\n'
     '                                            const std::string& reboot_reason) {\n'
     '    LOG(ERROR) << "RebootSystem blocked in redroid container";\n'
     '    _exit(1);\n'
     '    LOG(INFO) << "Reboot ending, jumping to kernel";\n')
# - ignore reboot_on_failure services failing (e.g. boringssl / cgroups)
edit("system/core/init/service.cpp",
     '        LOG(ERROR) << "Service " << name_\n'
     '                   << " has \'reboot_on_failure\' option and failed, shutting down system.";\n'
     '        trigger_shutdown(*on_failure_reboot_target_);\n',
     '        LOG(ERROR) << "Service " << name_\n'
     '                   << " has \'reboot_on_failure\' option and failed; ignoring in container.";\n')
edit("system/core/init/service.cpp",
     '    auto reboot_on_failure = make_scope_guard([this] {\n'
     '        if (on_failure_reboot_target_) {\n'
     '            trigger_shutdown(*on_failure_reboot_target_);\n'
     '        }\n'
     '    });',
     '    auto reboot_on_failure = make_scope_guard([this] {\n'
     '        if (on_failure_reboot_target_) {\n'
     '            LOG(ERROR) << "redroid: ignoring exec reboot_on_failure";\n'
     '        }\n'
     '    });',
     count=2)

# system/core/libprocessgroup: keep setting up cgroup2 when v1 controller
# mounts fail on a cgroup2-only host kernel (otherwise /sys/fs/cgroup/system
# is never created and every service fails createProcessGroup with ENOENT).
edit("system/core/libprocessgroup/setup/cgroup_map_write.cpp",
     '        if (!SetupCgroup(descriptor)) {\n'
     '            LOG(ERROR) << "Failed to setup " << name << " cgroup";\n'
     '            return false;\n'
     '        }\n',
     '        if (!SetupCgroup(descriptor)) {\n'
     '            LOG(ERROR) << "Failed to setup " << name << " cgroup (ignored)";\n'
     '        } else {\n'
     '            descriptor.set_mounted(true);\n'
     '        }\n')

# system/fs/fs_mgr/libfstab/boot_config.cpp: read cmdline from /proc/self/cmdline
bc = "system/fs/fs_mgr/libfstab/boot_config.cpp"
s = (ROOT / bc).read_text()
if "#include <algorithm>" not in s:
    s = s.replace("#include <", "#include <algorithm>\n#include <", 1)
    (ROOT / bc).write_text(s)
edit(bc,
     '    android::base::ReadFileToString("/proc/cmdline", &cmdline);\n'
     '    ImportKernelCmdlineFromString(android::base::Trim(cmdline), fn);',
     '    android::base::ReadFileToString("/proc/self/cmdline", &cmdline); // HACKED\n'
     '    std::replace(cmdline.begin(), cmdline.end(), \'\\0\', \' \'); // HACKED\n'
     '    ImportKernelCmdlineFromString(android::base::Trim(cmdline), fn);')
edit(bc,
     '    android::base::ReadFileToString("/proc/cmdline", &cmdline);\n'
     '    return GetKernelCmdlineFromString(android::base::Trim(cmdline), key, out);',
     '    android::base::ReadFileToString("/proc/self/cmdline", &cmdline); // HACKED\n'
     '    std::replace(cmdline.begin(), cmdline.end(), \'\\0\', \' \'); // HACKED\n'
     '    return GetKernelCmdlineFromString(android::base::Trim(cmdline), key, out);')

# system/core/init/first_stage_init.cpp
fsi = "system/core/init/first_stage_init.cpp"
s = (ROOT / fsi).read_text()
if "#include <android-base/strings.h>" not in s:
    s = s.replace("#include <android-base/stringprintf.h>\n",
                  "#include <android-base/stringprintf.h>\n#include <android-base/strings.h>\n#include <sched.h>\n", 1)
    (ROOT / fsi).write_text(s)
edit(fsi,
     '    CHECKCALL(mount("devpts", "/dev/pts", "devpts", 0, NULL));\n',
     '    mount("/system/etc", "/etc", "none", MS_BIND, NULL); // cgroup fix\n'
     '    unshare(CLONE_NEWCGROUP);\n'
     '    CHECKCALL(mount("devpts", "/dev/pts", "devpts", 0, NULL));\n')
# A17 creates /dev/block/loopN in first-stage InitDevices; with no fstab our
# FirstStageMount is unavailable, so create the parent dirs for apexd-bootstrap.
edit(fsi,
     '    mount("/system/etc", "/etc", "none", MS_BIND, NULL); // cgroup fix\n',
     '    mkdir("/dev/block", 0755);\n'
     '    mkdir("/dev/block/mapper", 0755);\n'
     '    mount("/system/etc", "/etc", "none", MS_BIND, NULL); // cgroup fix\n')
edit(fsi,
     '        LOG(FATAL) << "Init encountered errors starting first stage, aborting";\n',
     '')
edit(fsi,
     '        if (!fsm) {\n'
     '            LOG(FATAL) << "FirstStageMount not available";\n'
     '        }\n'
     '\n'
     '        if (!created_devices && !fsm->DoCreateDevices()) {\n'
     '            LOG(FATAL) << "Failed to create devices required for first stage mount";\n'
     '        } else if (REBOOT_BOOTLOADER_ON_PANIC && !AttemptingToBootNewSlot()) {\n'
     '            InstallRebootSignalHandlers();\n'
     '        }\n'
     '\n'
     '        if (!fsm->DoFirstStageMount()) {\n'
     '            LOG(FATAL) << "Failed to mount required partitions early ...";\n'
     '        }',
     '        if (!fsm) {\n'
     '            LOG(ERROR) << "FirstStageMount not available";\n'
     '        } else {\n'
     '            if (!created_devices && !fsm->DoCreateDevices()) {\n'
     '                LOG(ERROR) << "Failed to create devices required for first stage mount";\n'
     '            } else if (REBOOT_BOOTLOADER_ON_PANIC && !AttemptingToBootNewSlot()) {\n'
     '                InstallRebootSignalHandlers();\n'
     '            }\n'
     '\n'
     '            if (!fsm->DoFirstStageMount()) {\n'
     '                LOG(ERROR) << "Failed to mount required partitions early ...";\n'
     '            }\n'
     '        }')
edit(fsi,
     '    const char* path = "/system/bin/init";\n'
     '    const char* args[] = {path, "selinux_setup", nullptr};',
     '    const char* path = "/system/bin/init";\n'
     '    std::vector<const char *> args = {path, "second_stage"};\n'
     '    std::string init_cmdline;\n'
     '    android::base::ReadFileToString("/proc/self/cmdline", &init_cmdline);\n'
     '    std::replace(init_cmdline.begin(), init_cmdline.end(), \'\\0\', \' \');\n'
     '    auto cmd_vector = android::base::Split(android::base::Trim(init_cmdline), " ");\n'
     '    int arg_i = 0;\n'
     '    for (const auto& entry : cmd_vector) {\n'
     '        if (arg_i++ == 0) continue; // ignore first arg \'/init\'\n'
     '        args.push_back(entry.c_str());\n'
     '    }\n'
     '    args.push_back(nullptr);')
edit(fsi,
     '    execv(path, const_cast<char**>(args));',
     '    execv(path, const_cast<char**>(args.data()));')

# system/core/init/service.cpp: skip SELinux context lookup for services
edit("system/core/init/service.cpp",
     "static Result<std::string> ComputeContextFromExecutable(const std::string& service_path) {\n",
     "static Result<std::string> ComputeContextFromExecutable(const std::string& service_path) {\n"
     '    se_hack1("HACKED");\n')

# system/core/rootdir/init.rc: keep rootfs writable, skip fusectl
edit("system/core/rootdir/init.rc",
     "    # Mount fusectl\n"
     "    mount fusectl none /sys/fs/fuse/connections\n\n",
     "")
edit("system/core/rootdir/init.rc",
     "    mount rootfs rootfs / remount bind ro nodev\n",
     "")

# frameworks/base ProcessList.java: do not crash system_server on cgroup failure
edit("frameworks/base/services/core/java/com/android/server/am/ProcessList.java",
     "                                throw new AssertionError(errorStr);\n",
     "                                Slog.e(ActivityManagerService.TAG, errorStr);\n")

# packages/modules/Connectivity: netbpfload / clat
nb = "packages/modules/Connectivity/bpf/loader/NetBpfLoad.cpp"
edit(nb,
     '        if (!writeFile("/proc/sys/net/core/bpf_jit_enable", "1\\n")) return 24;\n',
     '        if (!writeFile("/proc/sys/net/core/bpf_jit_enable", "1\\n"))\n'
     '            ALOGE("write 1 to /proc/sys/net/core/bpf_jit_enable FAILED");\n')
edit(nb,
     '        if (!writeFile("/proc/sys/net/core/bpf_jit_kallsyms", "1\\n")) return 25;\n',
     '        if (!writeFile("/proc/sys/net/core/bpf_jit_kallsyms", "1\\n"))\n'
     '            ALOGE("write 1 to /proc/sys/net/core/bpf_jit_kallsyms FAILED");\n')
edit(nb,
     '        ALOGE("If this triggers randomly, you might be hitting some memory allocation "\n'
     '              "problems or startup script race.");\n'
     '        ALOGE("--- DO NOT EXPECT SYSTEM TO BOOT SUCCESSFULLY ---");\n'
     '        sleep(20);\n'
     '        return 38;',
     '        ALOGE("If this triggers randomly, you might be hitting some memory allocation "\n'
     '              "problems or startup script race.");\n'
     '#if 0\n'
     '        ALOGE("--- DO NOT EXPECT SYSTEM TO BOOT SUCCESSFULLY ---");\n'
     '        sleep(20);\n'
     '        return 38;\n'
     '#endif')
# Shared kernel (containers) may already have BPF programs/maps: do not refuse
# to load; and if loading fails, still set bpf.progs_loaded=1 so init's
# wait_for_prop / late-init does not hang forever.
edit(nb,
     '        if (progId || errno != ENOENT) {\n'
     '            ALOGE("bpfGetNextProgId(zero) returned %u (errno %d)", progId, errno);\n'
     '            return 32;\n'
     '        }\n',
     '        if (progId || errno != ENOENT) {\n'
     '            ALOGW("redroid: existing BPF programs (next=%u errno=%d); continuing",\n'
     '                  progId, errno);\n'
     '        }\n')
edit(nb,
     '        if (mapId || errno != ENOENT) {\n'
     '            ALOGE("bpfGetNextMapId(zero) returned %u (errno %d)", mapId, errno);\n'
     '            return 33;\n'
     '        }\n',
     '        if (mapId || errno != ENOENT) {\n'
     '            ALOGW("redroid: existing BPF maps (next=%u errno=%d); continuing",\n'
     '                  mapId, errno);\n'
     '        }\n')
edit(nb,
     '    // Normal \'initial\' entry point\n'
     '    return android::bpf::doLoad(argv, envp);\n'
     '}\n',
     '    // Normal \'initial\' entry point\n'
     '    int ret = android::bpf::doLoad(argv, envp);\n'
     '    if (ret != 0) {\n'
     '        ALOGE("redroid: NetBpfLoad failed (%d); forcing bpf.progs_loaded=1", ret);\n'
     '        SetProperty("bpf.progs_loaded", "1");\n'
     '        return 0;\n'
     '    }\n'
     '    return ret;\n'
     '}\n')
edit("packages/modules/Connectivity/service/jni/com_android_server_connectivity_ClatCoordinator.cpp",
     "    if (fatal) abort();\n",
     "    fatal = false;\n    if (fatal) abort();\n")
# AOSP 15 patch 0002 (ignore nativeSynchronizeKernelRCU error): A17's JNI
# returns -errno and Java throws; on container kernels without PF_KEY socket
# system_server's batterystats-handler crashes with errno 97.  Always return 0.
edit("packages/modules/Connectivity/staticlibs/native/bpfmapjni/com_android_net_module_util_Bpf.cpp",
     '    const int pfSocket = socket(AF_KEY, SOCK_RAW | SOCK_CLOEXEC, PF_KEY_V2);\n'
     '    if (pfSocket < 0) return -errno;\n'
     '    // On Linux close() will always close the fd, any error it returns is a previous pending error.\n'
     '    if (close(pfSocket)) return -errno;  // in practice cannot fail\n'
     '    return 0;\n',
     '    const int pfSocket = socket(AF_KEY, SOCK_RAW | SOCK_CLOEXEC, PF_KEY_V2);\n'
     '    if (pfSocket < 0) return 0;  // redroid: ignore missing PF_KEY/RCU sync\n'
     '    // On Linux close() will always close the fd, any error it returns is a previous pending error.\n'
     '    if (close(pfSocket)) return 0;\n'
     '    return 0;\n')

# Connectivity NetlinkUtils: A17 trunk_staging enables netlink_no_timeout, making
# getIoTimeoutMs() return 0 (blocking recv indefinitely). In a container the
# NETLINK_INET_DIAG dump in InetDiagMessage.destroyLiveTcpSockets never finishes,
# so NetworkPolicyManager's initService thread hangs forever while holding
# NetworkManagementService.mQuotaLock; every app's StrictMode then blocks in
# setUidCleartextNetworkPolicy, apps ANR "failed to complete startup", and
# system_server's main thread is killed by Watchdog waiting for the latch.
# Restore the A16 300ms IO timeout unconditionally.
edit("packages/modules/Connectivity/staticlibs/device/com/android/net/module/util/netlink/NetlinkUtils.java",
     '    public static long getIoTimeoutMs() {\n'
     '        if (ModuleFlagProvider.isFeatureFlagEnabled(ModuleFlagProvider.FLAG_NETLINK_NO_TIMEOUTS)) {\n'
     '            return 0L;\n'
     '        }\n'
     '        return IO_TIMEOUT_MS;\n'
     '    }\n',
     '    public static long getIoTimeoutMs() {\n'
     '        // redroid: ignore netlink_no_timeout; block forever hangs netd firewall setup\n'
     '        return IO_TIMEOUT_MS;\n'
     '    }\n')

# system/netd
edit("system/netd/server/BandwidthController.cpp",
     '        ALOGE("Updating quota %s failed (%s)", quotaName.c_str(), toString(file).c_str());\n'
     '        return -res;',
     '        ALOGE("Updating quota %s failed (%s)", quotaName.c_str(), toString(file).c_str());\n'
     '        res = 0; // HACKED\n'
     '        return -res;')
edit("system/netd/server/Controllers.cpp",
     '        // to bootup we will trigger rollback and thus this offers us protection against\n'
     '        // a mainline update breaking things.\n'
     '        exit(2);\n',
     '        // to bootup we will trigger rollback and thus this offers us protection against\n'
     '        // a mainline update breaking things.\n')
edit("system/netd/server/IptablesRestoreController.cpp",
     '    if (target == V6 || target == V4V6) {\n'
     '        res |= sendCommand(IP6TABLES_PROCESS, command, output);\n'
     '    }\n'
     '    return res;\n',
     '    if (target == V6 || target == V4V6) {\n'
     '        res |= sendCommand(IP6TABLES_PROCESS, command, output);\n'
     '    }\n'
     '    res = 0; // ignore iptables error\n'
     '    return res;\n')

# -Werror=unused-but-set-variable after patch 0003 disables the error return.
edit("system/netd/server/TetherController.cpp",
     '        if (int ret = addForwardChainStats(statsList, statsString, parsedIptablesOutput)) {\n'
     '#if 0\n'
     '            return statusFromErrno(-ret, StringPrintf("failed to parse %s tether stats:\\n%s",\n'
     '                                                      target == V4 ? "IPv4": "IPv6",\n'
     '                                                      parsedIptablesOutput.c_str()));\n'
     '#endif\n'
     '        }',
     '        if (int ret = addForwardChainStats(statsList, statsString, parsedIptablesOutput)) {\n'
     '#if 0\n'
     '            return statusFromErrno(-ret, StringPrintf("failed to parse %s tether stats:\\n%s",\n'
     '                                                      target == V4 ? "IPv4": "IPv6",\n'
     '                                                      parsedIptablesOutput.c_str()));\n'
     '#endif\n'
     '            (void)ret; // HACKED\n'
     '        }')

# system/core/libcutils: AOSP 17 uses a per-boot ashmem node /dev/ashmem<boot_id>.
# Container hosts expose the plain /dev/ashmem device only, so system_server's
# ApplicationSharedMemory crashes with ENOENT unless we use /dev/ashmem.
edit("system/core/libcutils/ashmem-dev.cpp",
     'static std::string get_ashmem_device_path() {\n'
     '    static const std::string boot_id_path = "/proc/sys/kernel/random/boot_id";\n'
     '    std::string boot_id;\n'
     '    if (!android::base::ReadFileToString(boot_id_path, &boot_id)) {\n'
     '        ALOGE("Failed to read %s: %m", boot_id_path.c_str());\n'
     '        return "";\n'
     '    }\n'
     '    boot_id = android::base::Trim(boot_id);\n'
     '\n'
     '    return "/dev/ashmem" + boot_id;\n'
     '}\n',
     'static std::string get_ashmem_device_path() {\n'
     '    // redroid container: host kernel exposes the plain /dev/ashmem node\n'
     '    return "/dev/ashmem";\n'
     '}\n')

# system/netd: do not exit(4) when XFRM netlink is unavailable in the container
edit("system/netd/server/Controllers.cpp",
     '    if (!isOk(xStatus)) {\n'
     '        gLog.error("Failed to initialize XfrmController (%s)", netdutils::toString(xStatus).c_str());\n'
     '        exit(4);\n'
     '    };\n',
     '    if (!isOk(xStatus)) {\n'
     '        gLog.error("Failed to initialize XfrmController (%s); ignoring in container",\n'
     '                   netdutils::toString(xStatus).c_str());\n'
     '    };\n')

# system/vold: ignore project quota error
edit("system/vold/Utils.cpp",
     '        PLOG(ERROR) << "Failed to set project id on " << path;\n'
     '        return ret;\n',
     '        PLOG(ERROR) << "Failed to set project id on " << path;\n')

print("all A17 redroid patches applied")
