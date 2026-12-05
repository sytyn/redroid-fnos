import re

p = "/path/to/aosp/device/redroid/redroid_arm64/device.mk"
s = open(p).read()
if "vendor/gapps" not in s:
    s += "\n# MindTheGApps (Google apps: Play Store, GmsCore, Gsf)\n$(call inherit-product, vendor/gapps/arm64/arm64-vendor.mk)\n"
    open(p, "w").write(s)
print("gapps inherited")

# patch arm64-vendor.mk: comment PRODUCT_COPY_FILES + proprietary product lines
p2 = "/path/to/aosp/vendor/gapps/arm64/arm64-vendor.mk"
s2 = open(p2).read()
if "#PRODUCT_COPY_FILES" not in s2:
    s2 = re.sub(r"^PRODUCT_COPY_FILES \+ =", "#PRODUCT_COPY_FILES +=", s2, flags=re.M)
    s2 = re.sub(r"^vendor/gapps/arm64/proprietary/product", "#vendor/gapps/arm64/proprietary/product", s2, flags=re.M)
    open(p2, "w").write(s2)
print("vendor.mk patched")

# libsketchology Android.bp (MarkupGoogle)
import os, pathlib
mk = "/path/to/aosp/vendor/gapps/arm64/proprietary/product/app/MarkupGoogle/Android.bp"
pathlib.Path(mk).parent.mkdir(parents=True, exist_ok=True)
if not os.path.exists(mk):
    open(mk, "w").write('''cc_prebuilt_library_shared {
    name: "libsketchology_native",
    srcs: ["lib/arm64/libsketchology_native.so"],
    shared_libs: [],
    stl: "none",
    system_shared_libs: [],
    vendor: true,
}
''')
    print("markup bp created")

# append latinime libs to vendor/gapps/arm64/Android.bp
p3 = "/path/to/aosp/vendor/gapps/arm64/Android.bp"
s3 = open(p3).read()
if "libjni_latinimegoogle" not in s3:
    s3 += '''
cc_prebuilt_library_shared {
    name: "libjni_latinimegoogle",
    srcs: ["proprietary/product/lib/libjni_latinimegoogle.so"],
    shared_libs: [],
    stl: "none",
    system_shared_libs: [],
    vendor: true,
}

cc_prebuilt_library_shared {
    name: "libjni_latinimegoogle_64",
    srcs: ["proprietary/product/lib64/libjni_latinimegoogle.so"],
    shared_libs: [],
    stl: "none",
    system_shared_libs: [],
    vendor: true,
}
'''
    open(p3, "w").write(s3)
print("latinime bp added")
