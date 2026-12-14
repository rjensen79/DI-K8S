#!/usr/bin/env bash
# Helm post-renderer wrapper. Reads the rendered manifests on stdin, writes the patched ones on stdout.
# Run by Helm 4 as the plugin "di-postrender". Usage: helm ... --post-renderer di-postrender
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
venv="$here/.venv"
if [ ! -x "$venv/bin/python" ]; then
  python3 -m venv "$venv" >&2
  "$venv/bin/pip" install -q -r "$here/requirements.txt" >&2
fi
exec "$venv/bin/python" -I "$here/post_render.py"
