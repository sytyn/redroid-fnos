#!/bin/bash
set -e
W=/path/to/redroid-work
rm -rf $W/g1 $W/b1 && mkdir $W/g1 $W/b1
tar -C $W/g1 -xf $W/cur.tar
tar -C $W/b1 -xf $W/cur.tar
rm -rf $W/b1/system/lib $W/b1/vendor/lib
find $W/g1 -type d -name lib | sort > /tmp/gd.txt
find $W/b1 -type d -name lib | sed "s|$W/b1|$W/g1|" | sort > /tmp/bd.txt
echo == in b not g:; comm -13 /tmp/gd.txt /tmp/bd.txt | head -5
echo == in g not b non-target:; comm -23 /tmp/gd.txt /tmp/bd.txt | grep -vE "/(system|vendor)/lib$" | head -10
# symlink targets diff
find $W/g1 -type l | sed "s|$W/g1/||" | sort | while read f; do echo "$f -> $(readlink $W/g1/$f)"; done > /tmp/gl.txt
find $W/b1 -type l | sed "s|$W/b1/||" | sort | while read f; do echo "$f -> $(readlink $W/b1/$f)"; done > /tmp/bl.txt
echo == link diffs:; diff /tmp/gl.txt /tmp/bl.txt | grep -vE "system/lib|vendor/lib" | head -10
# file size diffs for common files
( cd $W/g1 && find . -type f -printf "%p %s\n" | sort ) > /tmp/gsz.txt
( cd $W/b1 && find . -type f -printf "%p %s\n" | sort ) > /tmp/bsz.txt
join /tmp/gsz.txt /tmp/bsz.txt -1 1 -2 1 -o 1.1,1.2,2.2 | awk '$2!=$3' | head -10
echo == missing files in b:; comm -23 <(awk '{print $1}' /tmp/gsz.txt) <(awk '{print $1}' /tmp/bsz.txt) | grep -vE "system/lib|vendor/lib" | head -10
