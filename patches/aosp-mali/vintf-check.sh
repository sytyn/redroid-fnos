#!/bin/bash
W=/path/to/redroid-work
echo "== system vintf manifest HIDL libs:"
grep -oE '<library[^>]*>[^<]+' $W/P/system/etc/vintf/manifest.xml | head -20
echo "== which are in system/lib:"
for l in $(grep -oE '<library[^>]*>[^<]+' $W/P/system/etc/vintf/manifest.xml | sed 's/.*>//'); do ls $W/P/system/lib/$l $W/P/system/lib64/$l 2>/dev/null | head -1; done | head -20
echo "== vendor manifest libs:"
grep -oE '<library[^>]*>[^<]+' $W/P/vendor/etc/vintf/manifest.xml 2>/dev/null | sed 's/.*>//' | head -20
echo "== their locations:"
for l in $(grep -oE '<library[^>]*>[^<]+' $W/P/vendor/etc/vintf/manifest.xml 2>/dev/null | sed 's/.*>//'); do
  found=$(ls $W/P/vendor/lib/$l $W/P/vendor/lib64/$l $W/P/system/lib/$l $W/P/system/lib64/$l 2>/dev/null | head -1)
  echo "$l => ${found:-MISSING}"
done
