#!/usr/bin/env bash
# Package each extensions/<name>/ folder into dist/<name>.ext (a plain zip with
# extension.xml at its root). Folders starting with "_" are templates and skipped.
# Usage: ./build.sh [--install] [name ...]   (no names = build all)
#   --install  also copy each .ext into $FGDATA/extensions
# Before packing, every XML file must be well-formed and every file it references must exist
# (exact upper/lower case, so a wrong case is caught on a Mac too). Failing extensions are
# not built; the others still are, and the script exits 1 at the end.
set -euo pipefail
cd "$(dirname "$0")"
FGDATA="${FGDATA:-$HOME/.smiteworks/fgdata}"
install=0
if [ "${1:-}" = --install ]; then install=1; shift; fi
command -v python3 >/dev/null || { echo "python3 not found; it is needed to check the XML files" >&2; exit 1; }
mkdir -p dist
names=("$@")
if [ ${#names[@]} -eq 0 ]; then
  for d in extensions/*/; do
    n=$(basename "$d"); [[ $n == _* ]] || names+=("$n")
  done
fi

# Checks one extension folder; prints the problems and exits 1 if there are any.
check_extension() {
  python3 -I - "$1" <<'EOF'
import os, sys
import xml.dom.minidom as m

src = sys.argv[1]
# Tags whose "file" attribute names a file in the extension (paths are relative to the extension root).
FILE_TAGS = ("script", "icon", "bitmap", "ttf", "regular", "bold", "italic", "bolditalic", "textfont")
errors = []

def exists_exact(rel):
    # os.path.exists ignores case on a default macOS disk; compare each part with the real listing.
    path = src
    for part in rel.replace("\\", "/").split("/"):
        if part in ("", "."):
            continue
        try:
            if part not in os.listdir(path):
                return False
        except OSError:
            return False
        path = os.path.join(path, part)
    return True

docs = {}
for root, dirs, files in os.walk(src):
    dirs[:] = [d for d in dirs if not d.startswith(".")]
    for f in files:
        if f.endswith(".xml") and not f.startswith("."):
            p = os.path.join(root, f)
            try:
                docs[p] = m.parse(p)
            except Exception as e:
                errors.append("%s: not well-formed: %s" % (p, e))

for p, dom in sorted(docs.items()):
    refs = [(el.tagName, "file", el.getAttribute("file")) for t in FILE_TAGS for el in dom.getElementsByTagName(t)]
    # "source" is a DB field on most controls; only includefile uses it for a file.
    refs += [("includefile", "source", el.getAttribute("source")) for el in dom.getElementsByTagName("includefile")]
    for tag, attr, ref in refs:
        if ref and not exists_exact(ref):
            errors.append('%s: <%s %s="%s"> not found (case must match)' % (p, tag, attr, ref))

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
EOF
}

failed=()
for n in "${names[@]}"; do
  src="extensions/$n"
  [ -f "$src/extension.xml" ] || { echo "no such extension: $n (--install goes before the names)" >&2; failed+=("$n"); continue; }
  rm -f "dist/$n.ext"
  if ! check_extension "$src"; then
    echo "not built: $n" >&2
    failed+=("$n")
    continue
  fi
  (cd "$src" && zip -qr "../../dist/$n.ext" . -x '*.swp' '.*' '*/.*')
  echo "built dist/$n.ext"
  if [ $install -eq 1 ]; then
    cp "dist/$n.ext" "$FGDATA/extensions/"
    echo "installed $FGDATA/extensions/$n.ext"
  fi
done
if [ ${#failed[@]} -gt 0 ]; then
  echo "failed: ${failed[*]}" >&2
  exit 1
fi
