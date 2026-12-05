#!/bin/bash
# assemble gapps root using docker create+cp to preserve every link type exactly
set -e
W=/path/to/redroid-work
R=$W/rg2
rm -rf $R && mkdir -p $R

# base layer via docker (exact)
docker rm -f rdtemp >/dev/null 2>&1 || true
docker create --name rdtemp 052fa02c7df6 >/dev/null
docker cp rdtemp:/. $R/ 2>/dev/null || {
  docker export rdtemp > $W/base2.tar
  tar -xf $W/base2.tar -C $R
}
docker rm rdtemp >/dev/null 2>&1 || true
echo "base copied: $(ls $R | wc -l) entries"

# build system layer via docker (exact symlinks: system/vendor, usr/icu, bin mirrors)
IMG=sha256:d9d09989e467297d789d9dba282520b493743d57916df0059b516af5ef3574d  # placeholder replaced below
# find the most recent gapps intermediate image we imported earlier in this session:
CID=d9e9aeb5e8b0bf3c3b31b5756e52d75627e97c0c8292a9dab0ddbaae18eb5c74
docker create --name rdg --entrypoint /bin/sh $CID >/dev/null 2>&1 || {
  echo "create rdg failed"
  exit 1
}
docker cp rdg:/system $R/system-build 2>/dev/null
docker cp rdg:/product $R/product-build 2>/dev/null || true
docker cp rdg:/system_ext $R/system_ext-build 2>/dev/null || true
docker rm rdg >/dev/null 2>&1
echo "build layer copied"
