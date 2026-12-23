#!/usr/bin/env bash
# Removes the lab02 namespace and the files this lab created.
. "$(dirname "$0")/lib.sh"
kubectl delete ns "$NS" --ignore-not-found
for f in count info deleted stray; do rm -f "$OUT/$f.txt"; done
rm -f "$OUT/rs-1.yaml" "$OUT/rs-2.yaml" "$OUT/web-rs.yaml" "$OUT/.nrs-uid"
rmdir "$OUT" 2>/dev/null || echo "Kept $OUT because it holds other files."
echo "Lab 2 cleaned up."
