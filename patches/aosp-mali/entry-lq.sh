#!/bin/bash
for t in test-L test-Q; do
  echo "== $t"
  docker rm -f qk >/dev/null 2>&1 || true
  docker run --rm --entrypoint /bin/sh dyt/redroid:$t echo OK-L >/dev/null 2>&1 && echo "  /bin/sh: OK" || echo "  /bin/sh: FAIL"
  docker run --rm --entrypoint /system/bin/sh dyt/redroid:$t echo OK-S >/dev/null 2>&1 && echo "  /system/bin/sh: OK" || echo "  /system/bin/sh: FAIL"
  docker run --rm --entrypoint /init dyt/redroid:$t --help >/dev/null 2>&1 && echo "  /init: OK" || echo "  /init: FAIL"
done
