#!/bin/bash
docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}" | grep only64
docker ps -a --format "{{.Names}} {{.Status}}" | grep -E "n64" || echo no-n64
docker exec n64 sh -c "getprop sys.boot_completed; ls /system/lib 2>&1 | head -1; ls /system/bin/app_process32 2>&1 | head -1; cmd wifi set-wifi-enabled enabled 2>/dev/null; sleep 5; dumpsys wifi 2>/dev/null | grep -m1 Wi-Fi" 2>&1
