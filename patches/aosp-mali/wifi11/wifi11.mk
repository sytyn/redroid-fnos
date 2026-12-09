# Fake Wi-Fi for Android 11: legacy vendor HAL stub + wificond shim + real
# wpa_supplicant with LD_PRELOAD.

PRODUCT_PACKAGES += \
    wpa_supplicant \
    wificond \
    libwifi_hal_1_0_impl \
    libwificond_nl80211shim

PRODUCT_COPY_FILES += \
    vendor/redroid/mali11/wifi11/wifi/vendor_hals/stub.xml:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/vendor_hals/stub.xml \
    vendor/redroid/mali11/wifi11/60-redroid-wifi.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/60-redroid-wifi.rc \
    vendor/redroid/mali11/wifi11/wificond/wificond-preload.sh:$(TARGET_COPY_OUT_VENDOR)/bin/wificond-preload.sh \
    vendor/redroid/mali11/wifi11/wificond/wifi-iface-setup.sh:$(TARGET_COPY_OUT_VENDOR)/bin/wifi-iface-setup.sh \
    vendor/redroid/mali11/wifi11/wifi-autoenable.sh:$(TARGET_COPY_OUT_VENDOR)/bin/wifi-autoenable.sh \
    vendor/redroid/mali11/wifi11/wpa_supplicant.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/wpa_supplicant.conf
