#!/bin/bash
# Android 12 container compatibility patches for the Bluetooth stack.
# Usage: apply-bt12.sh /path/to/aosp12
set -euo pipefail

SRC=${1:?usage: apply-bt12.sh AOSP_SRC}

python3 - "$SRC" <<'PY'
import os
import sys

src = sys.argv[1]
alarm = os.path.join(src, "system/bt/osi/src/alarm.cc")


def read(p):
    with open(p) as f:
        return f.read()


def write(p, s):
    with open(p, "w") as f:
        f.write(s)


s = read(alarm)
marker = "  if (timer_create(clock_id, &sigevent, timer) == -1) {"
if "retrying with default scheduling" not in s:
    start = s.index(marker)
    end = s.index("  return true;\n}", start)
    new = """  if (timer_create(clock_id, &sigevent, timer) == -1) {
    int rt_errno = errno;
    LOG_ERROR(
        "%s timer_create with RT attrs failed for clock %d: %s; "
        "retrying with default scheduling",
        __func__, clock_id, strerror(rt_errno));
    sigevent.sigev_notify_attributes = nullptr;
    if (timer_create(clock_id, &sigevent, timer) == -1) {
      LOG_ERROR("%s unable to create timer with clock %d: %s", __func__,
                clock_id, strerror(errno));
      if (clock_id == CLOCK_BOOTTIME_ALARM) {
        LOG_ERROR(
            "The kernel might not have support for "
            "timer_create(CLOCK_BOOTTIME_ALARM): "
            "https://lwn.net/Articles/429925/");
        LOG_ERROR(
            "See following patches: "
            "https://git.kernel.org/cgit/linux/kernel/git/torvalds/"
            "linux.git/log/?qt=grep&q=CLOCK_BOOTTIME_ALARM");
      }
      return false;
    }
  }

"""
    s = s[:start] + new + s[end:]
    write(alarm, s)
print("alarm.cc ok")

for rel in [
    "system/bt/stack/btu/btu_task.cc",
    "system/bt/btif/src/btif_a2dp_source.cc",
]:
    p = os.path.join(src, rel)
    s = read(p)
    s = s.replace(
        'LOG(FATAL) << __func__ << ": unable to enable real time scheduling"',
        'LOG(ERROR) << __func__ << ": unable to enable real time scheduling"')
    write(p, s)

# The HCI thread treats a failed SCHED_FIFO as fatal and shuts the module
# down.  In a container that prevents the whole Bluetooth stack from starting.
hci = os.path.join(src, "system/bt/hci/src/hci_layer.cc")
s = read(hci)
s = s.replace(
    """  if (!hci_thread.EnableRealTimeScheduling()) {
    LOG_ERROR("%s unable to make thread RT.", __func__);
    goto error;
  }
""",
    """  if (!hci_thread.EnableRealTimeScheduling()) {
    LOG_ERROR("%s unable to make thread RT; continuing without RT.", __func__);
  }
""")
write(hci, s)
print("RT scheduling patches ok")
PY

echo "applied Android 12 Bluetooth compatibility patches to $SRC"
