#!/bin/bash
# Android 11 container compatibility patches for the Bluetooth stack.
# Usage: apply-bt11.sh /path/to/aosp11
set -euo pipefail

SRC=${1:?usage: apply-bt11.sh AOSP_SRC}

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
if "retrying with default scheduling" not in s:
    old = "  sigevent.sigev_notify_attributes = &thread_attr;\n"
    new = """  sigevent.sigev_notify_attributes = &thread_attr;
  if (timer_create(clock_id, &sigevent, timer) == -1) {
    int rt_errno = errno;
    LOG_ERROR(LOG_TAG,
              "%s timer_create with RT attrs failed for clock %d: %s; "
              "retrying with default scheduling",
              __func__, clock_id, strerror(rt_errno));
    sigevent.sigev_notify_attributes = nullptr;
    if (timer_create(clock_id, &sigevent, timer) == 0) {
      return true;
    }
  } else {
    return true;
  }
"""
    if old not in s:
        raise SystemExit("alarm.cc: RT timer marker not found")
    s = s.replace(old, new, 1)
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
print("btu/a2dp RT scheduling patches ok")

# The HCI thread treats a failed SCHED_FIFO as fatal and shuts the module
# down.  In a container that prevents the whole Bluetooth stack from starting.
hci = os.path.join(src, "system/bt/hci/src/hci_layer.cc")
s = read(hci)
old = """  if (!hci_thread.EnableRealTimeScheduling()) {
    LOG_ERROR(LOG_TAG, "%s unable to make thread RT.", __func__);
    goto error;
  }
"""
new = """  if (!hci_thread.EnableRealTimeScheduling()) {
    LOG_ERROR(LOG_TAG, "%s unable to make thread RT; continuing without RT.",
              __func__);
  }
"""
if old not in s:
    raise SystemExit("hci_layer.cc: RT scheduling marker not found")
s = s.replace(old, new, 1)
write(hci, s)
print("hci RT scheduling patch ok")
PY

echo "applied Android 11 Bluetooth compatibility patches to $SRC"
