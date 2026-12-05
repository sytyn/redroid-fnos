#!/bin/bash
# DIFF the wh64 candidate against the WORKING test-taronly image, file-by-file
set -e
W=/path/to/redroid-work
docker rm -f dw dwh >/dev/null 2>&1 || true
CID1=$(docker create dyt/redroid:test-taronly true)
CID2=$(docker create dyt/redroid:test-wh64 true)
rm -rf $W/refX $W/candX && mkdir $W/refX $W/candX
docker export $CID1 | tar -C $W/refX -xf -
docker export $CID2 | tar -C $W/candX -xf -
docker rm $CID1 $CID2 >/dev/null
echo "== file type diff (top-level) =="
cd $W/refX && find . -maxdepth 1 \( -type f -o -type l \) | sort | while read -r f; do
  a=$(stat -c "%F:%s" "$f" 2>/dev/null || echo missing)
  b=$(stat -c "%F:%s" "$W/candX/$f" 2>/dev/null || echo missing)
  [ "$a" != "$b" ] && echo "TOPDIFF $f ref=$a cand=$b"
done
echo "== link target diff in system/bin and system/lib64 =="
cd $W/refX/system && find bin lib64 etc -maxdepth 1 -type l | sort | while read -r f; do
  a=$(readlink "$f"); b=$(readlink "$W/candX/system/$f" 2>/dev/null || echo MISSING)
  [ "$a" != "$b" ] && echo "LINKDIFF system/$f ref=$a cand=$b"
done | head -20
echo "== count of files differing by size in system/lib64 =="
( cd $W/refX/system/lib64 && md5sum * 2>/dev/null | sort > /tmp/ref.md5 ) || true
( cd $W/candX/system/lib64 && md5sum * 2>/dev/null | sort > /tmp/cand.md5 ) || true
diff /tmp/ref.md5 /tmp/cand.md5 | head -10 || true
