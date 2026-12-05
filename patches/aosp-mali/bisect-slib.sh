#!/bin/bash
W=/path/to/redroid-work
# list system/lib files
cd $W/P/system/lib 2>/dev/null && find . -type f | sort > /tmp/slib.txt || (rm -rf $W/Px && mkdir $W/Px && tar -C $W/Px -xf $W/cur.tar system/lib && cd $W/Px/system/lib && find . -type f | sort > /tmp/slib.txt)
N=$(wc -l < /tmp/slib.txt); echo "total=$N"
# build two halves
HALF=$((N/2))
head -$HALF /tmp/slib.txt > /tmp/h1.txt; tail -n +$((HALF+1)) /tmp/slib.txt > /tmp/h2.txt
mkhalf() { # $1=tag $2=listfile
  rm -rf $W/$1 && mkdir $W/$1
  tar -C $W/$1 -xf $W/cur.tar
  rm -rf $W/$1/system/lib $W/$1/vendor/lib
  mkdir -p $W/$1/system/lib
  while read -r f; do cp -a $W/cur-lib-src/$f $W/$1/system/lib/ 2>/dev/null; done < $2
  tar -C $W/$1 -cf $W/$1.tar .
  docker rmi dyt/redroid:$1 >/dev/null 2>&1 || true
  docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/$1.tar dyt/redroid:$1 | tail -1
  rm -f $W/$1.tar
}
rm -rf $W/cur-lib-src; mkdir $W/cur-lib-src
tar -C $W/cur-lib-src -xf $W/cur.tar system/lib
mkhalf half1 /tmp/h1.txt
mkhalf half2 /tmp/h2.txt
rm -rf $W/half1 $W/half2
for t in half1 half2; do
  rm -rf /tmp/d$t; mkdir -p /tmp/d$t
  docker rm -f r$t >/dev/null 2>&1 || true
  docker run -d --name r$t --privileged -v /tmp/d$t:/data dyt/redroid:$t androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
done
sleep 75
docker ps --format "{{.Names}} {{.Status}}" | grep -E "half1|half2"
