#!/bin/bash
W=/path/to/redroid-work
docker rm -f x >/dev/null 2>&1 || true
docker run --rm --entrypoint /system/bin/toybox dyt/redroid:test-G1 ls / >/dev/null 2>&1 && echo G1-toybox-ok || echo G1-toybox-fail
docker run --rm --privileged --entrypoint /system/bin/toybox dyt/redroid:test-G1 ls / >/dev/null 2>&1 && echo G1-toybox-priv-ok || echo G1-toybox-priv-fail
rm -rf /tmp/dx; mkdir /tmp/dx
docker run -d --name x --privileged -v /tmp/dx:/data --entrypoint /bin/sh dyt/redroid:13.0.0-arm64-fake-wifi -c 'sleep 60' >/dev/null
sleep 2; docker exec x ls /bin/sh && echo v3-exec-ok || echo v3-exec-fail
docker exec x ls /system/bin/toybox && echo toybox-present
docker inspect x --format '{{.State.Status}}'
