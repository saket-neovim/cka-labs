#!/usr/bin/env bash
# Removes the lab01 namespace and the answer files this lab asks for.
. "$(dirname "$0")/lib.sh"
kubectl delete ns "$NS" --ignore-not-found
for f in count image nodes webapp page container-id error; do rm -f "$OUT/$f.txt"; done
rm -f "$OUT/redis.yaml"
rmdir "$OUT" 2>/dev/null || echo "Kept $OUT because it holds other files."
echo "Lab 1 cleaned up."
