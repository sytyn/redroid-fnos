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
if old in s:
    s = s.replace(old, new, 1)
elif "continuing without RT" not in s:
    raise SystemExit("hci_layer.cc: RT scheduling marker not found")
write(hci, s)
print("hci RT scheduling patch ok")

# BTU_StartUp() calls BTU_ShutDown() -> btu_free_core() when the start-up
# thread cannot get SCHED_FIFO.  btu_init_core() has not run yet at that
# point, so gatt_free() walks an uninitialised list and SIGSEGVs.  Keep the
# stack starting without RT instead (the container has no CAP_SYS_NICE).
btu_init = os.path.join(src, "system/bt/stack/btu/btu_init.cc")
s = read(btu_init)
old = """  if (!bt_startup_thread.EnableRealTimeScheduling()) {
    LOG(ERROR) << __func__ << ": Unable to set real time scheduling policy for "
               << bt_startup_thread;
    BTU_ShutDown();
    return;
  }
"""
new = """  if (!bt_startup_thread.EnableRealTimeScheduling()) {
    LOG(ERROR) << __func__ << ": Unable to set real time scheduling policy for "
               << bt_startup_thread << "; continuing without RT";
  }
"""
if old in s:
    s = s.replace(old, new, 1)
elif "continuing without RT" not in s:
    raise SystemExit("btu_init.cc: RT scheduling marker not found")
write(btu_init, s)
print("btu_init RT scheduling patch ok")
PY

echo "applied Android 11 Bluetooth compatibility patches to $SRC"
