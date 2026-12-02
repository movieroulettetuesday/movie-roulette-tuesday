#!/bin/sh
# Build phase: copy movies.json into the bundle without whitespace (about 540 KB -> 300 KB).
# The readable file stays in git; only the bundled copy is compact. Same keys, same order, same values.
set -e
in="${SCRIPT_INPUT_FILE_0:?}"; out="${SCRIPT_OUTPUT_FILE_0:?}"
mkdir -p "$(dirname "$out")"
/usr/bin/python3 - "$in" "$out" <<'PY'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, encoding="utf-8") as f:
    data = json.load(f)
with open(dst, "w", encoding="utf-8") as f:
    f.write(json.dumps(data, ensure_ascii=False, separators=(",", ":")))
PY
