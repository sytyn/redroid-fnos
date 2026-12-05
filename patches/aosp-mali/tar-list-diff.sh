#!/bin/bash
W=/path/to/redroid-work
rm -rf $W/g1 $W/b1 && mkdir $W/g1 $W/b1
tar -C $W/g1 -xf $W/cur.tar
tar -C $W/b1 -xf $W/cur.tar
rm -rf $W/b1/system/lib $W/b1/vendor/lib
find $W/b1/system/apex -depth -type d -name lib -exec rm -rf {} + 2>/dev/null || true
rm -rf $W/b1/system/framework/arm
tar -C $W/g1 -cf $W/g1.tar .
tar -C $W/b1 -cf $W/b1.tar .
tar -tvf $W/g1.tar | sort > /tmp/g1l.txt
tar -tvf $W/b1.tar | sort > /tmp/b1l.txt
echo g1=$(wc -l < /tmp/g1l.txt) b1=$(wc -l < /tmp/b1l.txt)
echo "== g-only non-lib:"
comm -23 <(awk '{print $6}' /tmp/g1l.txt) <(awk '{print $6}' /tmp/b1l.txt) | grep -vE "/(system|vendor)/lib(/|$)|system/apex/[^/]+/lib/|framework/arm" | head -20
echo "== b-only:"
comm -13 <(awk '{print $6}' /tmp/g1l.txt) <(awk '{print $6}' /tmp/b1l.txt) | head -10
echo "== attr-change on common names:"
join -j 6 -o 0,1.1,1.5,1.9,2.1,2.5,2.9 <(sort -k6 /tmp/g1l.txt) <(sort -k6 /tmp/b1l.txt) 2>/dev/null | awk '$2!=$5 || $3!=$6 || $4!=$7' | grep -vE "/lib(/|$)" | head -10
rm -f $W/g1.tar $W/b1.tar; rm -rf $W/g1 $W/b1
