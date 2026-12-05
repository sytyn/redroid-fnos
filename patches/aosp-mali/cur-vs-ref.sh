#!/bin/bash
W=/path/to/redroid-work
ID=$(docker images -q dyt/redroid:13.0.0-arm64-fake-wifi)
CID=$(docker create $ID true)
docker export $CID | tar -t > /tmp/ref.txt
tar -tf $W/cur.tar | sed 's|^\./||' | sort > /tmp/cur.sorted
sort /tmp/ref.txt | sed 's|/$||' | sort -u > /tmp/ref.sorted
echo ref=$(wc -l < /tmp/ref.sorted) cur=$(wc -l < /tmp/cur.sorted)
echo "== missing in cur (present in ref):"
comm -23 /tmp/ref.sorted <(sed 's|/$||' /tmp/cur.sorted | sort -u) | head -15
echo "== extra in cur:"
comm -13 /tmp/ref.sorted <(sed 's|/$||' /tmp/cur.sorted | sort -u) | head -15
docker rm $CID >/dev/null
