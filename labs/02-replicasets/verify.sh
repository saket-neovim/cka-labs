#!/usr/bin/env bash
# Prints PASS/FAIL per task. Read-only. Paste the whole output back.
. "$(dirname "$0")/lib.sh"
k() { kubectl -n "$NS" "$@" 2>/dev/null; }
f() { [ -f "$OUT/$1.txt" ] && tr -d ' \t\r' < "$OUT/$1.txt" | awk 'NF' | tr '\n' ' ' | sed 's/ $//'; }
t() { # number, description, got, want
  if [ "$3" = "$4" ]; then echo "PASS  Task $1  $2"
  else echo "FAIL  Task $1  $2 (got: '${3:-nothing}')"; fi; }
rs() { k get rs "$1" -o jsonpath="$2"; }
# one line per Pod matching a selector: image phase ready ownerKind/ownerName
pods() { k get pod -l "$1" -o jsonpath='{range .items[*]}{.spec.containers[0].image} {.status.phase} {.status.containerStatuses[0].ready} {.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}{end}'; }
# "<count> <distinct lines>"
sum() { awk 'NF{n++; s[$0]=1} END{printf "%d", n; for (l in s) printf " | %s", l}'; }

t 1 "Pod and ReplicaSet count" "$(f count)" "15 5"
i=$(f info); case "$i" in "4 busybox777 0 ImagePullBackOff"|"4 busybox777 0 ErrImagePull") i=ok ;; esac
t 2 "new-replica-set report" "$i" ok
d=$(f deleted); g="no new-replica-set Pod name in deleted.txt"
case "$d" in new-replica-set-?????) if k get pod "$d" >/dev/null; then g="$d still exists"; else g=ok; fi ;; esac
t 3 "Pod deleted" "$g" ok
t 4 "image fixed, scaled to 5" "$(pods name=busybox-pod | sum)" "5 | busybox:1.37 Running true ReplicaSet/new-replica-set"
u=$(rs new-replica-set '{.metadata.uid}'); if [ -n "$u" ] && [ "$u" = "$(cat "$OUT/.nrs-uid" 2>/dev/null)" ]; then u=same; else u=recreated; fi
t 4 "ReplicaSet kept, not recreated" "$u" same
t 5 "replicaset-1 running" "$(rs replicaset-1 '{.status.readyReplicas}')" 2
t 5 "replicaset-2 running" "$(rs replicaset-2 '{.status.readyReplicas}')" 2
w=$(rs web-rs '{.spec.replicas} {.status.readyReplicas} {.spec.template.spec.containers[0].image} {.spec.template.metadata.labels.app}/{.spec.template.metadata.labels.tier}')
t 6 "web-rs" "$w" "3 3 nginx:1.27-alpine web-rs/web"
e=$(rs web-rs '{.spec.selector.matchExpressions[?(@.key=="tier")].operator} {.spec.selector.matchExpressions[?(@.key=="tier")].values[*]}')
case "$e" in "In web web-canary"|"In web-canary web") e=ok ;; esac
t 6 "web-rs set-based selector" "$e" ok
[ -s "$OUT/web-rs.yaml" ] && m=ok || m=""
t 6 "web-rs manifest saved" "$m" ok
t 7 "debug Pod released and Running" "$(pods debug=true | sum)" "1 | nginx:1.27-alpine Running true /"
t 7 "frontend still has 3" "$(pods app=frontend | grep ReplicaSet/frontend | sum)" "3 | nginx:1.27-alpine Running true ReplicaSet/frontend"
t 8 "stray Pod identified" "$(f stray)" payments-k8m2x
t 8 "payments all correct" "$(pods app=payments | sum) $(rs payments '{.spec.replicas}')" "3 | nginx:1.27-alpine Running true ReplicaSet/payments 3"
if k get ns "$NS" >/dev/null && [ -z "$(k get rs legacy -o name)" ]; then l=gone; else l="legacy still exists"; fi
t 9 "legacy ReplicaSet deleted" "$l" gone
t 9 "legacy Pods left running" "$(pods app=legacy | sum)" "2 | nginx:1.27-alpine Running true /"
t 10 "batch scaled to 2" "$(rs batch '{.spec.replicas} {.status.readyReplicas}')" "2 2"
if k get rs batch >/dev/null && [ -z "$(k get pod -l drain=me -o name)" ]; then v=gone; else v="drain=me Pod still there"; fi
t 10 "the drain=me Pod was the one removed" "$v" gone
