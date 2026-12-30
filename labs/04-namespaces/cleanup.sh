#!/usr/bin/env bash
# Removes this lab's namespaces (and everything in them) and the files it created.
. "$(dirname "$0")/lib.sh"

# Put the context back before its namespace disappears.
current=$(kubectl config view --minify -o jsonpath='{..namespace}')
case " $ALL_NS " in
  *" ${current:-none} "*) kubectl config set-context --current --namespace=default ;;
esac

# Namespaces made by setup.sh carry the lab label.
kubectl delete ns -l "$LABEL" --ignore-not-found
# qa has no label. Delete it only if setup.sh ran on this cluster, which proves it didn't exist before the lab.
if [ "$(cat "$OUT/.setup-context" 2>/dev/null)" = "$ctx" ]; then
  kubectl delete ns qa --ignore-not-found
fi

# Only fixed file names, and only from inside the lab's answer folder.
if cd "$OUT" 2>/dev/null; then
  rm -f count.txt blue.txt dns.txt dev-db.txt scale.txt qa.yaml
  rm -f .setup-context .ns-count .uid-payments .uid-team-quota .uid-report .uid-compute-quota .uid-release
  cd .. && { rmdir lab04 2>/dev/null || echo "Kept $OUT because it holds other files."; }
fi
echo "Lab 4 cleaned up."
