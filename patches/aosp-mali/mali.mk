# Copyright (C) 2022 The Android Open Source Project
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# Mali GPU (user-space binaries from cnflysky/redroid-rk3588) + redroid
# fake-device stack. Wired into the build via device/redroid/redroid.mk.

# ---- Mali GPU user-space ----------------------------------------------------
# Copied from /path/to/mali-overlay/mali on the build host.
MALI_FILES := \
    lib64/egl/libGLES_mali.so \
    lib/egl/libGLES_mali.so \
    lib64/hw/gralloc.mali.so \
    lib/hw/gralloc.mali.so \
    lib64/hw/memtrack.mali.so \
    lib/hw/memtrack.mali.so \
    bin/hw/gralloc.mali \
    lib64/libmali.so \
    lib/libmali.so

# Mali dependency libraries (g18p0-01eac0-2)
MALI_DEPS := \
    lib64/libbacktrace.so \
    lib64/libdmabufheap.so \
    lib64/libdrm_stack.so \
    lib64/libexpat.so \
    lib64/libgpudataproducer.so \
    lib64/libgraphengine.so \
    lib64/libmali_animengine.so \
    lib64/libmali_config_reader_generic.so \
    lib64/libmali_hooks.so \
    lib64/libmali_instrumentation.so \
    lib64/libmali_platform_mali.so \
    lib64/libmali_vdk_framework.so \
    lib64/libmali_vdk_tools.so \
    lib64/libmali_waylandso.so \
    lib64/libmali_zobserve.so \
    lib64/libvalhallacore.so \
    lib64/libwbsgrader.so

PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator-V1-service

PRODUCT_COPY_FILES += $(foreach f,$(MALI_FILES),vendor/redroid/mali/$(f):$(TARGET_COPY_OUT_VENDOR)/$(f))
PRODUCT_COPY_FILES += $(foreach f,$(MALI_DEPS),vendor/redroid/mali/lib64/$(f):$(TARGET_COPY_OUT_VENDOR)/lib64/$(f))
PRODUCT_COPY_FILES += vendor/redroid/mali/mali.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/mali.rc

# ---- Fake GNSS (GPS) HAL ------------------------------------------------------
# Registers a gps provider so mock-location apps work in the container.
PRODUCT_PACKAGES += android.hardware.gnss-service.example

# ---- Fake WiFi ----------------------------------------------------------------
# Stub vendor HAL (libwifi_hal_1_0.so) + its descriptor: the legacy wifi
# service initializes against it even though the container has no nl80211.
PRODUCT_PACKAGES += libwifi_hal_1_0_impl
PRODUCT_COPY_FILES += \
    vendor/redroid/mali/wifi/vendor_hals/stub.xml:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/vendor_hals/stub.xml

# wificond nl80211 shim + preload + iface setup scripts (see 60-redroid-wifi.rc)
PRODUCT_PACKAGES += libwificond_nl80211shim
PRODUCT_COPY_FILES += \
    vendor/redroid/mali/wificond/wificond-preload.sh:$(TARGET_COPY_OUT_VENDOR)/bin/wificond-preload.sh \
    vendor/redroid/mali/wificond/60-redroid-wifi.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/60-redroid-wifi.rc \
    vendor/redroid/mali/wificond/wifi-iface-setup.sh:$(TARGET_COPY_OUT_VENDOR)/bin/wifi-iface-setup.sh
