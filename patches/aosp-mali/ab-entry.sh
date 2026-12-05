#!/bin/bash
for t in test-L test-Q; do
  for e in "/bin/sh" "/system/bin/sh" "/system/bin/toybox"; do
    docker rm -f ab >/dev/null 2>&1 || true
    docker create --name ab --entrypoint $e dyt/redroid:$t -c 'sleep 30' >/dev/null 2>&1
    docker start ab >/dev/null 2>&1
    sleep 2
    ST=$(docker inspect ab --format '{{.State.Status}} {{.State.ExitCode}}' 2>/dev/null)
    echo "$t entry=$e -> $ST"
    docker rm -f ab >/dev/null 2>&1 || true
  done
done
