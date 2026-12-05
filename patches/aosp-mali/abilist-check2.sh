#!/bin/bash
W=/path/to/redroid-work
rm -rf $W/T && mkdir $W/T
tar -C $W/T -xf $W/cur.tar system/build.prop vendor/build.prop system/etc/prop.default vendor/etc/prop.default product/build.prop system_ext/build.prop vendor/etc/init/boringssl_self_test.rc system/etc/init/boringssl_self_test.rc 2>/dev/null
echo "== system/build.prop abilist:"; grep abilist $W/T/system/build.prop
echo "== vendor/build.prop:"; grep abilist $W/T/vendor/build.prop 2>/dev/null
echo "== prop.default:"; grep abilist $W/T/system/etc/prop.default 2>/dev/null
echo "== product/build.prop:"; grep abilist $W/T/product/build.prop 2>/dev/null
echo "== vendor boringssl rc:"; cat $W/T/vendor/etc/init/boringssl_self_test.rc 2>/dev/null
echo "== system boringssl rc:"; cat $W/T/system/etc/init/boringssl_self_test.rc 2>/dev/null
echo "== ro.zygote:"; grep -h "ro.zygote" $W/T/system/build.prop $W/T/vendor/build.prop 2>/dev/null
rm -rf $W/T
