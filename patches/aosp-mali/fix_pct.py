p = "/tmp/gen_supplicant.py"
s = open(p).read()
s = s.replace(
    'android::String16("android.hardware.wifi.supplicant.ISupplicant/default"),',
    'android::String16("android.hardware.wifi.supplicant.ISupplicant/default"),',
)
s = s.replace('ALOGE("wifisupp-stub: add_service failed (%d)", ret);',
              'ALOGE("wifisupp-stub: add_service failed (%%d)", ret);')
open(p, "w").write(s)
print("escaped")
