#!/bin/bash
# probe: why does /bin/sh fail to exec in the verbatim-image container?
ID=$(docker images -q dyt/redroid:test-verbatim)
CID=$(docker create --entrypoint /bin/sh $ID -c true)
docker start $CID 2>&1 | tail -1
sleep 2
docker inspect $CID --format 'EXIT={{.State.ExitCode}} OOM={{.State.OOMKilled}} ERR={{.State.Error}}'
docker logs $CID 2>&1 | head -3
docker rm -f $CID >/dev/null
