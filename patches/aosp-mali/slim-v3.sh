#!/bin/bash
# v3-lite slim pass on $W/root, then rebuild image as ...-v3-lite
set -e
W=/path/to/redroid-work
R=$W/root

# backup once
[ -f $W/root-backup-v3full ] || { echo "backup marker"; }

# 1) 32-bit dead code: arm/armeabi-v7a libs everywhere
rm -rf $R/system/lib $R/vendor/lib $R/system/framework/arm $R/vendor/framework 2>/dev/null || true
find $R -type d -name armeabi-v7a -prune -exec rm -rf {} + 2>/dev/null || true

# 2) odex/vdex (speed profile; first boot recompiles - expected tradeoff)
rm -rf $R/system/framework/oat $R/vendor/oat 2>/dev/null || true

# 3) non-CJK fonts, keep CJK to avoid tofu
cd $R/system/fonts
for f in Caladea CarroisGothic Compliant Cutive DroidSerif Heebo Libera Lobster Montserrat Nunito Quicksand RobotoFlex-Regular Tinos; do
  rm -f ${f}*.ttf 2>/dev/null || true
done
cd /

# 4) unused apps (keep: Settings, SettingsIntelligence, KeyChain, Download*, FusedLocation, Telephony components, GMS/AOSP location & sim)
for a in Traceur EasterEgg NfcNci PacProcessor PrintRecommendationService PrintSpooler \
         BasicDreams WallpaperBackup SimAppDialog BookmarkProvider HTMLViewer CompanionDeviceManager \
         CtsShimPrebuilt CtsShimPrivPrebuilt CertInstaller ManagedProvisioning BuiltInPrintService \
         LatinIME Camera2 DeskClock Gallery2 Calendar Music MusicFX; do
  rm -rf $R/system/app/$a $R/system/priv-app/$a $R/product/app/$a $R/product/priv-app/$a 2>/dev/null || true
done

# 5) dev tools
rm -f $R/system/bin/simpleperf $R/system/bin/gdbserver64 $R/system/bin/gdbserver 2>/dev/null || true

rm -f $W/new-rootfs.tar
tar -C $R -cf $W/new-rootfs.tar .
docker rmi dyt/redroid:13.0.0-arm64-fake-wifi-v3-lite >/dev/null 2>&1 || true
docker import --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/new-rootfs.tar dyt/redroid:13.0.0-arm64-fake-wifi-v3-lite | tail -1
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep -E "v3-lite|v3 "
