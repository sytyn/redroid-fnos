#!/bin/bash
W=/path/to/redroid-work
echo "== abilist defs in tree:"
grep -rn "abilist" $W/cur/ 2>/dev/null | grep -v Binary | head -20
echo "== boringssl rc:"
cat $W/cur/vendor/etc/init/boringssl_self_test.rc 2>/dev/null
