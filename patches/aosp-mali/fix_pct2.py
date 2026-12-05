p = "/tmp/gen_supplicant.py"
s = open(p).read()
s = s.replace('ALOGE("wifisupp-stub: add_service failed (%d)", err);',
              'ALOGE("wifisupp-stub: add_service failed (%%d)", err);')
open(p, "w").write(s)
print("escaped")
