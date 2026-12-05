#!/bin/bash
W=/path/to/redroid-work
# diff L(good) vs Q(=L+del system/lib, BAD) EXCLUDING the lib trees
diff -rq $W/L $W/Q 2>/dev/null | grep -vE "/system/lib(/|:| )|Only in .*: system/lib" | head -20
echo === vendor
diff -rq $W/L $W/Q 2>/dev/null | grep -vE "lib" | head -20
