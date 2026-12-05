#!/bin/bash
DST=dyt/redroid:13.0.0-arm64-only-fake-wifi
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}} {{.CreatedSince}}" | grep only64 || echo no-image
ls -la /path/to/redroid-work/keep.txt /path/to/redroid-work/all.txt /path/to/redroid-work/cur 2>&1 | head -6
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi" 2>&1 | tail -5
