#!/bin/bash
W=/path/to/redroid-work
rm -rf $W/G1 $W/G2 && mkdir $W/G1 $W/G2
tar -C $W/G1 -xf $W/cur.tar
tar -C $W/G2 -xf $W/cur.tar
cd $W/G1 && find . | sort > /tmp/g1n.txt
cd $W/G2 && find . | sort > /tmp/g2n.txt
echo == same names: diff $(diff /tmp/g1n.txt /tmp/g2n.txt | wc -l)
cd $W/G1 && find . -printf "%p %y %s\n" | sort > /tmp/g1i.txt
cd $W/G2 && find . -printf "%p %y %s\n" | sort > /tmp/g2i.txt
echo == same info: diff $(diff /tmp/g1i.txt /tmp/g2i.txt | wc -l)
# import a FRESH repack from G1 and run
tar -C $W/G1 -cf $W/g1.tar .
docker rmi dyt/redroid:test-G1 >/dev/null 2>&1 || true
docker import --platform linux/arm64 --change 'ENTRYPOINT ["/init","androidboot.hardware=redroid"]' $W/g1.tar dyt/redroid:test-G1 | tail -1
rm -f $W/g1.tar
docker rm -f rG1 >/dev/null 2>&1 || true; rm -rf /tmp/drG1; mkdir -p /tmp/drG1
docker run -d --name rG1 --privileged -v /tmp/drG1:/data dyt/redroid:test-G1 androidboot.hardware=redroid androidboot.redroid_gpu_mode=mali androidboot.use_memfd=false >/dev/null
sleep 60; docker ps --format "{{.Names}} {{.Status}}" | grep rG1 || echo rG1-dead
