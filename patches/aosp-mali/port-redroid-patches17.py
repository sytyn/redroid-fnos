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
     '    CHECKCALL(mkdir("/dev/dm-user", 0755));\n'
     '    CHECKCALL(mount("devpts", "/dev/pts", "devpts", 0, NULL));',
     '    CHECKCALL(mkdir("/dev/dm-user", 0755));\n'
     '    mount("/system/etc", "/etc", "none", MS_BIND, NULL); // cgroup fix\n'
     '    unshare(CLONE_NEWCGROUP);\n'
     '    CHECKCALL(mount("devpts", "/dev/pts", "devpts", 0, NULL));')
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
edit("packages/modules/Connectivity/service/jni/com_android_server_connectivity_ClatCoordinator.cpp",
     "    if (fatal) abort();\n",
     "    fatal = false;\n    if (fatal) abort();\n")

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

# system/vold: ignore project quota error
edit("system/vold/Utils.cpp",
     '        PLOG(ERROR) << "Failed to set project id on " << path;\n'
     '        return ret;\n',
     '        PLOG(ERROR) << "Failed to set project id on " << path;\n')

print("all A17 redroid patches applied")
