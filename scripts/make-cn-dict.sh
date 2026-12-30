#!/usr/bin/env bash
# make-cn-dict.sh <EN.footer> <base CN.dict> <additions> > CN.dict
# One line per key of the English dictionary, in its order. A key nobody has
# translated keeps the English text and is reported.
set -euo pipefail
awk -F= -v base="$2" -v add="$3" '
    BEGIN {
        while ((getline l < base) > 0) { k = l; sub(/=.*/, "", k); if (l ~ /^[A-Za-z0-9_]+=/) t[k] = l }
        while ((getline l < add) > 0)  { k = l; sub(/=.*/, "", k); if (l ~ /^[A-Za-z0-9_]+=/) t[k] = l }
    }
    { sub(/\r$/, "") }
    !/^[A-Za-z0-9_]+=/ { print; next }
    $1 in t { sub(/\r$/, "", t[$1]); print t[$1]; next }
    { print; print "untranslated: " $1 > "/dev/stderr" }
' "$1"
