import re

path = "/tmp/gen_supplicant.py"
s = open(path).read()

old = '''    if t.startswith("g::"):
        # enums are plain C enums (static_cast ok); parcelables need {}
        import subprocess
        return "static_cast<%s>(0)" % t'''
new = '''    if t.startswith("g::"):
        name = t[3:]
        if name in PARCELABLES or not is_enum(name):
            return "%s{}" % t
        return "static_cast<%s>(0)" % t'''
assert old in s, "dflt block not found"
s = s.replace(old, new)

helper = """import os


def is_enum(name):
    for f in os.listdir(HDR):
        if f.endswith(".h"):
            txt = open(HDR + "/" + f).read()
            if re.search(r"enum " + name + r"\\b", txt):
                return True
    return False


PARCELABLES = {"""
s = s.replace("PARCELABLES = {", helper, 1)
open(path, "w").write(s)
print("is_enum added")
