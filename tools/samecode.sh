#!/bin/bash
# Verify a layout-only change to Sources against the current HEAD.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .out/mc
work=$(mktemp -d "$PWD/.out/samecode.XXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"
host="$(dirname "$(xcrun -f swiftc)")/../lib/swift/host"
xcrun swiftc -module-cache-path .out/mc -I "$host" -L "$host" -Xlinker -rpath -Xlinker "$host" \
    tools/SameCode.swift -o "$work/check"

python3 -I - "$work" <<'PY'
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import subprocess
import sys

old = Path(sys.argv[1])
files = sorted(Path("Sources").glob("*.swift"))
tracked = subprocess.check_output(["git", "ls-tree", "-rz", "--name-only", "HEAD", "Sources"])
names = {Path(s.decode()) for s in tracked.split(b"\0") if s}
expected = {p for p in names if p.parent == Path("Sources") and p.suffix == ".swift"}
if not expected or set(files) != expected:
    sys.exit(f"Source file list differs from HEAD: {expected ^ set(files)}")

(old / "Sources").mkdir()
for path in files:
    (old / path).write_bytes(subprocess.check_output(["git", "show", f"HEAD:{path}"]))

status = subprocess.run([old / "check", old, *files]).returncode

# Use the same relative path and module name on both sides. Accessor
# addresses and trailing_semi flags are also incidental to this comparison.
def dump(root, path):
    p = subprocess.run(["xcrun", "swiftc", "-dump-parse", path], cwd=root, capture_output=True)
    tree = p.stdout
    if not tree.startswith(b"(source_file ") or not tree.rstrip().endswith(b")"):
        raise ValueError("missing parse dump")
    errors = re.findall(rb"^.*?:\d+:\d+: error: (.*)$", p.stderr, re.M)
    if p.returncode or errors:
        # Swift 6.1 sometimes looks up types while dumping default closures
        # in isolation. Require a clean parse and identical diagnostics too.
        known = rb"cannot find type '.*?' in scope|broken standard library: cannot find Array type|@escaping attribute only applies to function types"
        if p.returncode != 1 or not errors or any(not re.fullmatch(known, e) for e in errors):
            raise ValueError(p.stderr.decode()[:500])
        subprocess.run(["xcrun", "swiftc", "-parse", path], cwd=root, check=True)
    file = re.escape(bytes(path))
    tree = re.sub(rb" range=\[" + file + rb":\d+:\d+ - line:\d+:\d+\]", b"", tree)
    tree = re.sub(rb"@" + file + rb":\d+:\d+", b"", tree)
    tree = re.sub(rb"<anonymous @ 0x[0-9a-fA-F]+>", b"<anonymous>", tree)
    return re.sub(rb" trailing_semi\b", b"", tree), errors

def check(path):
    try:
        before, old_errors = dump(old, path)
        after, errors = dump(".", path)
        if old_errors != errors:
            raise ValueError("diagnostics changed")
        if before != after:
            for number, (a, b) in enumerate(zip(before.splitlines(), after.splitlines()), 1):
                if a != b:
                    raise ValueError(f"dump line {number}: {a.strip()!r} -> {b.strip()!r}")
            raise ValueError("parse dump lengths differ")
        return True, bool(errors)
    except (ValueError, subprocess.CalledProcessError) as error:
        print(path, error, file=sys.stderr)
        return False, False

with ThreadPoolExecutor(max_workers=4) as pool:
    results = list(pool.map(check, files))
matches = sum(ok for ok, _ in results)
print(f"Matching parse dumps: {matches}/{len(files)}")
print("Files with matching isolated type diagnostics and clean -parse:", sum(w for _, w in results))
sys.exit(1 if status or matches != len(files) else 0)
PY
