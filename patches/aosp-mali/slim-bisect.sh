#!/bin/bash
# bisect: rebuild $W/root from scratch applying ONE layer at a time
# usage: slim-bisect.sh <layer>   layer in: oat | lib32 | apps | fonts | bin
set -e
W=/path/to/redroid-work
L=$1
rm -rf $W/root $W/base2 && mkdir -p $W/base2
tar -xf $W/base-rootfs.tar -C $W/base2
mv $W/base2 $W/root
tar -xf /tmp/system-cur.tgz -C $W/root
mkdir -p $W/root/vendor && tar -xf /tmp/vendor-cur.tgz -C $W/root/vendor
# fix rootfs symlinks that system tgz overrode (bin,etc,lib64,... at /)
# (same layout fix as before)
for d in bin etc sbin lib lib64 system_ext product; do
  [ -e $W/root/$d ] || continue
  [ -d $W/root/system/$d ] && rm -rf $W/root/system/$d
done
cp -a $W/root/bin $W/root/etc $W/root/lib64 $W/root/system/ 2>/dev/null || true
[ -L $W/root/init ] && rm -f $W/root/init
cp $W/root/system/bin/init $W/root/init
chmod 755 $W/root/init

R=$W/root
case "$L" in
  oat)   rm -rf $R/system/framework/oat $R/vendor/oat ;;
  lib32) rm -rf $R/system/lib $R/vendor/lib $R/system/framework/arm ;;
  apps)  for a in Traceur EasterEgg NfcNci PacProcessor PrintRecommendationService PrintSpooler BasicDreams WallpaperBackup SimAppDialog BookmarkProvider HTMLViewer CompanionDeviceManager CtsShimPrebuilt CtsShimPrivPrebuilt ManagedProvisioning; do rm -rf $R/system/app/$a $R/system/priv-app/$a; done; rm -rf $R/product/app/LatinIME $R/product/app/Camera2 $R/product/app/DeskClock $R/product/app/Gallery2 ;;
  fonts) cd $R/system/fonts && for f in Caladea CarroisGothic Compliant Cutive DroidSerif Heebo Libera Lobster Montserrat Nunito Quicksand RobotoFlex-Regular Tinos; do rm -f ${f}*.ttf; done; cd / ;;
  bin)   rm -f $R/system/bin/simpleperf $R/system/bin/gdbserver64 $R/system/bin/gdbserver ;;
  none)  ;;
esac

rm -f $W/new-rootfs.tar; tar -C $R -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-test-$L >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-test-$L | tail -1
echo "tag=test-$L"
