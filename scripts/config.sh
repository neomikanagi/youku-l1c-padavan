#!/usr/bin/env bash
# config.sh <upstream-trunk>: write trunk/.config from upstream's template plus config/.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TRUNK=${1:?usage: config.sh <upstream-trunk>}
cp "$TRUNK/configs/templates/YOUKU/yk-l1c.config" "$TRUNK/.config"
while IFS='=' read -r key value; do
    [[ $key == CONFIG_* ]] || continue
    # An option that upstream renamed must stop the build, not be ignored.
    grep -qE "^#?$key=" "$TRUNK/.config" || { echo "::error::$key is gone from upstream's yk-l1c.config"; exit 1; }
    if [ "$value" = n ]; then sed -i "s|^$key=.*|#&|" "$TRUNK/.config"
    else sed -i -E "s|^#?$key=.*|$key=$value|" "$TRUNK/.config"; fi
done < "$ROOT/config/overrides"
grep '^CONFIG_' "$ROOT/config/additions" >> "$TRUNK/.config"
