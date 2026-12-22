#!/usr/bin/env bash
# Prints PASS/FAIL per task. Read-only. Paste the whole output back.
. "$(dirname "$0")/lib.sh"
k() { kubectl -n "$NS" "$@" 2>/dev/null; }
f() { [ -f "$OUT/$1.txt" ] && tr -d ' \t\r' < "$OUT/$1.txt"; }
p() { k get pod "$1" -o jsonpath="$2"; }
t() { # number, description, got, want
  if [ "$3" = "$4" ]; then echo "PASS  Task $1  $2"
  else echo "FAIL  Task $1  $2 (got: '${3:-nothing}')"; fi; }
ready='{.status.phase}/{.status.containerStatuses[*].ready}'

t 1 "Pod count" "$(f count)" 5
t 2 "nginx Pod" "$(p nginx '{.spec.containers[*].image} {.metadata.labels.tier} '"$ready")" "nginx:1.27-alpine web Running/true"
t 3 "newpods image" "$(f image)" busybox:1.37
t 4 "newpods placement" "$(sort "$OUT/nodes.txt" 2>/dev/null | awk 'NF{print $1,$2}')" \
  "$(k get pod -l app=newpods --no-headers -o custom-columns=P:.metadata.name,N:.spec.nodeName | sort | awk '{print $1,$2}')"
w=$(f webapp | tr '\n' ' ')
case "$w" in "2 1/2 ImagePullBackOff "|"2 1/2 ErrImagePull ") w=ok ;; esac
t 5 "webapp report" "$w" ok
if k get pod nginx >/dev/null && ! k get pod webapp >/dev/null; then d=gone; else d="webapp exists, or nginx is missing"; fi
t 6 "webapp deleted" "$d" gone
t 7 "redis Pod" "$(p redis '{.spec.containers[*].image} '"$ready")" "redis:7-alpine Running/true"
if k get events --field-selector involvedObject.name=redis -o jsonpath='{range .items[*]}{.involvedObject.uid}{"\n"}{end}' | sort -u | awk 'END{exit NR!=1}'; then u=same; else u="Pod was recreated, or its events expired"; fi
t 7 "redis fixed in place" "$u" same
t 8 "toolbox Pod" "$(p toolbox '{.spec.containers[*].image} {.spec.restartPolicy} '"$ready")" "busybox:1.37 Never Running/true"
if grep -qi 'welcome to nginx' "$OUT/page.txt" 2>/dev/null; then g=ok; else g=""; fi
t 8 "page fetched from nginx" "$g" ok
id=$(p nginx '{.status.containerStatuses[0].containerID}'); id=${id#containerd://}; c=$(f container-id)
if [ "${#c}" -ge 12 ] && [ "${id#"$c"}" != "$id" ]; then c=ok; fi
t 9 "container ID from crictl" "$c" ok
t 10 "orders-api healthy" "$(p orders-api '{.spec.containers[*].name} {.spec.containers[*].image} {.metadata.labels.app}/{.metadata.labels.tier} {.spec.containers[0].env[0].value} '"$ready")" \
  "api busybox:1.37 orders/backend ap-south-1 Running/true"
if grep -q 'not found' "$OUT/error.txt" 2>/dev/null; then e=ok; else e=""; fi
t 10 "error line saved" "$e" ok
