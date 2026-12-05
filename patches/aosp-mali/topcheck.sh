#!/bin/bash
set -e
W=/path/to/redroid-work
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
echo "ID=$ID"
CID=$(docker create $ID true)
docker export $CID > $W/cur.tar
docker rm $CID >/dev/null
rm -rf $W/curtree && mkdir $W/curtree
tar -C $W/curtree -xf $W/cur.tar
echo "=== top-level ==="
ls -la $W/curtree | head -40
echo "=== checks ==="
for f in apex system vendor system/apex system/bin/sh; do
  if [ -L $W/curtree/$f ]; then echo "$f: LINK -> $(readlink $W/curtree/$f)";
  elif [ -d $W/curtree/$f ]; then echo "$f: DIR($(ls $W/curtree/$f | wc -l))";
  elif [ -f $W/curtree/$f ]; then echo "$f: FILE($(stat -c %s $W/curtree/$f))";
  else echo "$f: MISSING"; fi
done
