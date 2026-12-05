#!/bin/bash
# S1: strip ONLY system/lib (no other surgery). S2: strip only vendor/lib.
set -x
W=/path/to/redroid-work
for name in s1a s2a; do
  O=$W/$name; rm -rf $O && mkdir $O
  tar -C $O -xf $W/cur.tar
  if [ $name = s1a ]; then rm -rf $O/system/lib; else rm -rf $O/vendor/lib; fi
  tar -C $O -cf $W/$name.tar .
  docker rmi dyt:redroid:test-$name >/dev/null 2>&1 || true
  docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/$name.tar dyt:redroid:test-$name | tail -1
done
rm -rf $W/s1a $W/s2a $W/s1a.tar $W/s2a.tar
docker rm -f x1a x2a >/dev/null 2>&1
rm -rf /tmp/dx1a /tmp/dx2a; mkdir -p /tmp/dx1a /tmp/dx2a
docker run -d --name x1a --privileged -v /tmp/dx1a:/data dyt:redroid:test-s1a androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
docker run -d --name x2a --privileged -v /tmp/dx2a:/data dyt:redroid:test-s2a androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 90
docker ps --format "{{.Names}} {{.Status}}" | grep -E "x1a|x2a"
