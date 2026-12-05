#!/bin/bash
# forensic: what does the export tar contain at top level? what does extract produce?
set -e
W=/path/to/redroid-work
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID > $W/exp2.tar
docker rm $CID >/dev/null
echo "== tar top-level =="
tar -tvf $W/exp2.tar | awk '{print $1, $NF}' | grep -E "^[^ ]+ [^/]+$|^[^ ]+ [^/]+ ->" | head -40
echo "== extract test =="
rm -rf $W/ex && mkdir $W/ex
tar -C $W/ex -xf $W/exp2.tar
for f in init bin etc lib64 product system_ext apex system/bin/sh; do
  if [ -L $W/ex/$f ]; then echo "$f: LINK -> $(readlink $W/ex/$f)"; 
  elif [ -d $W/ex/$f ]; then echo "$f: DIR($(ls $W/ex/$f | wc -l))";
  elif [ -f $W/ex/$f ]; then echo "$f: FILE($(stat -c %s $W/ex/$f))";
  else echo "$f: MISSING"; fi
done
