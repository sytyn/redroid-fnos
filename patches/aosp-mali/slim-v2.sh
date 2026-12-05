#!/bin/bash
# slim pass v2: remove 32-bit libs, unused apps, extra fonts, debug bins (KEEP oat)
set -e
W=/path/to/redroid-work
R=$W/root

# 1) 32-bit runtime (arm64-only device)
rm -rf $R/system/lib $R/vendor/lib $R/system/framework/arm $R/lib 2>/dev/null || true
# keep /lib symlink? it pointed at /system/lib; drop it
rm -f $R/lib 2>/dev/null || true

# 2) unused apps
for a in Traceur EasterEgg NfcNci PacProcessor PrintRecommendationService PrintSpooler \
         BasicDreams WallpaperBackup SimAppDialog BookmarkProvider HTMLViewer CompanionDeviceManager \
         CtsShimPrebuilt CtsShimPrivPrebuilt ManagedProvisioning CameraExtensionsProxy; do
  rm -rf $R/system/app/$a $R/system/priv-app/$a $R/product/app/$a $R/product/priv-app/$a 2>/dev/null || true
done
for a in LatinIME Camera2 DeskClock Gallery2 Calendar; do
  rm -rf $R/product/app/$a $R/product/priv-app/$a 2>/dev/null || true
done

# 3) extra fonts (keep CJK)
cd $R/system/fonts 2>/dev/null && {
  for f in Caladea CarroisGothic Compliant Cutive DroidSerif Heebo Lobster Montserrat Nunito Quicksand RobotoFlex-Regular Tinos; do
    rm -f ${f}*.ttf 2>/dev/null || true
  done
  cd /
} || true

# 4) debug tools
rm -f $R/system/bin/simpleperf $R/system/bin/gdbserver64 $R/system/bin/gdbserver 2>/dev/null || true

du -sk $R | cut -f1
rm -f $W/new-rootfs.tar; tar -C $R -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3-lite >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3-lite | tail -1
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep fake-wifi-v3
