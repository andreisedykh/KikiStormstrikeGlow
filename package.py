"""Build a release ZIP with an explicit version, e.g. python3 package.py 1.0.3."""
from pathlib import Path
import re
import sys
import zipfile

root = Path(__file__).resolve().parent
name = "KikiStormstrikeGlow"
version = sys.argv[1]
toc = (root / (name + ".toc")).read_text(encoding="utf-8")
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    sys.exit("Expected a release version like 1.0.3")
for field, value in (("Interface", "16001"), ("Version", version)):
    if re.findall(r"^## " + field + r": *(.*)$", toc, re.M) != [value]:
        sys.exit(f"Expected ## {field}: {value}")
if name + ".lua" not in toc.splitlines():
    sys.exit("Missing Lua entry in TOC")
with zipfile.ZipFile(name + ".zip", "w", zipfile.ZIP_DEFLATED) as archive:
    for ext in (".toc", ".lua"):
        archive.write(root / (name + ext), name + "/" + name + ext)
