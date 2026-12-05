#!/bin/bash
# build root = base + supplicant test delta (rc/scripts/supplicant/vintf)
set -e
W=/path/to/redroid-work
rm -rf $W/rb && mkdir -p $W/rb
tar -xf $W/base-rootfs.tar -C $W/rb
cp /tmp/60-redroid-wifi.rc $W/rb/vendor/etc/init/60-redroid-wifi.rc
cp /tmp/wificond-preload.sh $W/rb/vendor/bin/wificond-preload.sh; chmod 755 $W/rb/vendor/bin/wificond-preload.sh
cp /tmp/wifisupp-stub.rc $W/rb/vendor/etc/init/wifisupp-stub.rc
cp $W/root/vendor/bin/hw/wifisupp-stub $W/rb/vendor/bin/hw/wifisupp-stub
cp $W/root/vendor/bin/wifi-iface-setup.sh $W/rb/vendor/bin/wifi-iface-setup.sh 2>/dev/null || true
cp /tmp/vendor-manifest.xml $W/rb/vendor/etc/vintf/manifest.xml
rm -rf $W/root-old && mv $W/root $W/root-old
mv $W/rb $W/root
rm -f $W/new-rootfs.tar; tar -C $W/root -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3 >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3 | tail -1
echo rebuilt-v3-clean
