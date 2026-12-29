#!/usr/bin/env bash
# Runs the offline tests of all extensions (plain Lua with a stub database; FG isn't needed) and checks
# the syntax of every script, those inside the XML files included.
# Lua: Fantasy Grounds uses 5.1, so lua5.1 is preferred; any newer one works. LUA=... picks another.
set -uo pipefail
cd "$(dirname "$0")/.."
LUA="${LUA:-$(command -v lua5.1 || command -v lua5.4 || command -v lua)}"
[ -n "$LUA" ] || { echo "Lua not found" >&2; exit 1; }
rc=0
for d in extensions/*/; do
  n=$(basename "$d"); t="tests/$n.lua"
  if [ ! -f "$t" ]; then echo "$n: FAILED, no $t"; rc=1; continue; fi
  out=$("$LUA" "$t" extensions/"$n"/scripts/*.lua 2>&1); st=$?
  c=$(grep -c '^ok' <<<"$out")
  if [ $st -eq 0 ] && [ "$c" -gt 0 ] && ! grep -q '^FAIL' <<<"$out"; then
    echo "$n: $c checks passed"
  else
    echo "$n: FAILED ($c checks passed)"; grep -v '^ok' <<<"$out"; rc=1
  fi
done
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
python3 -I - "$tmp" <<'EOF' || rc=1
import glob, os, shutil, sys
import xml.dom.minidom as m
out = sys.argv[1]
for p in glob.glob("extensions/**/*.lua", recursive=True):
    shutil.copy(p, os.path.join(out, p.replace("/", "+")))
for p in glob.glob("extensions/**/*.xml", recursive=True):
    for i, el in enumerate(m.parse(p).getElementsByTagName("script")):
        s = "".join(c.data for c in el.childNodes if c.nodeType in (c.TEXT_NODE, c.CDATA_SECTION_NODE))
        if s.strip():
            open(os.path.join(out, "%s+script%d.lua" % (p.replace("/", "+"), i + 1)), "w").write(s)
EOF
cat >"$tmp/check" <<'EOF'
local nBad = 0
for i = 1, #arg do
	local f, sErr = loadfile(arg[i])
	if not f then nBad = nBad + 1; print("syntax error: " .. sErr) end
end
print("syntax: " .. (#arg - nBad) .. " of " .. #arg .. " scripts fine")
os.exit((nBad == 0 and #arg > 0) and 0 or 1)
EOF
"$LUA" "$tmp/check" "$tmp"/*.lua || rc=1
exit $rc
