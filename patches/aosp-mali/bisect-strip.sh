#!/bin/bash
# bisection strip: C1=lib-only C2=+apexlib C3=+framework/arm
set -e
W=/path/to/redroid-work
mk() { # $1=name $2=level
  rm -rf $W/$1 && mkdir $W/$1
  tar -C $W/$1 -xf $W/cur.tar
  rm -rf $W/$1/system/lib $W/$1/vendor/lib
  [ "$2" -ge 2 ] && find $W/$1/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null
  [ "$2" -ge 3 ] && rm -rf $W/$1/system/framework/arm
  tar -C $W/$1 -cf $W/$1.tar .
  rm -rf $W/$1
  docker rmi dyt/redroid:b$1 >/dev/null 2>&1 || true
  docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/$1.tar dyt/redroid:b$1 | tail -1
  rm -f $W/$1.tar
}
mk c1 1
mk c2 2
mk c3 3
docker rm -f c1r c2r c3r >/dev/null 2>&1
for n in c1 c2 c3; do
  rm -rf /tmp/d$n; mkdir -p /tmp/d$n
  docker run -d --name ${n}r --privileged -v /tmp/d$n:/data dyt/redroid:b$n androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
done
sleep 100
docker ps --format "{{.Names}} {{.Status}}" | grep -E "c1r|c2r|c3r"
