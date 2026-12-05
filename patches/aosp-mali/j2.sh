#!/bin/bash
W=/path/to/redroid-work
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
# pristine tree from docker export (known-good layout)
rm -rf $W/P $W/C && mkdir $W/P $W/C
CID=$(docker create $ID true); docker export $CID | tar -C $W/P -xf -; docker rm $CID >/dev/null
tar -C $W/C -xf $W/cur.tar
# diff the system tree (exclude the strip targets)
diff -rq $W/P/system $W/C/system 2>&1 | grep -vE "/lib(/:| )|/lib64(/:| )|framework/arm" | head -10
diff -rq $W/P/vendor $W/C/vendor 2>&1 | grep -vE "/lib(/:| )" | head -5
diff $W/P/system/build.prop $W/C/system/build.prop | head -5
ls -la $W/P/system/lib64/libc.so $W/C/system/lib64/libc.so | head -2
md5sum $W/P/system/bin/app_process64 $W/C/system/bin/app_process64 | head -2
# now build J2 = P + delete system/lib, vendor/lib, apex lib dirs, framework/arm
rm -rf $W/J2 && cp -a $W/P $W/J2
rm -rf $W/J2/system/lib $W/J2/vendor/lib $W/J2/system/framework/arm
find $W/J2/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
tar -C $W/J2 -cf $W/j2.tar .
docker rmi dyt/redroid:test-J2 >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/j2.tar dyt/redroid:test-J2 | tail -1
rm -f $W/j2.tar
docker rm -f rj2 >/dev/null 2>&1 || true; rm -rf /tmp/drj2; mkdir -p /tmp/drj2
docker run -d --name rj2 --privileged -v /tmp/drj2:/data dyt/redroid:test-J2 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 60; docker ps --format "{{.Names}} {{.Status}}" | grep rj2 || echo rj2-dead
# final trees cleanup later
