import re

path = "/tmp/gen_supplicant.py"
s = open(path).read()
bad = '''    if cls == "StubP2pIface":
        ctor = "
  explicit StubP2pIface(std::string n) : name_(std::move(n)) {}"
        extra = "

 private:
  std::string name_;"
'''
good = '''    if cls == "StubP2pIface":
        ctor = "\\n  explicit StubP2pIface(std::string n) : name_(std::move(n)) {}"
        extra = "\\n\\n private:\\n  std::string name_;"
'''
assert bad in s, "pattern not found"
s = s.replace(bad, good)
open(path, "w").write(s)
print("fixed")
