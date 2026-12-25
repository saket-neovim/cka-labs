#!/usr/bin/env bash
# Prints PASS/FAIL per task. Read-only. Paste the whole output back.
. "$(dirname "$0")/lib.sh"
k() { kubectl -n "$NS" "$@" 2>/dev/null; }
f() { [ -f "$OUT/$1.txt" ] && tr -d ' \t\r' < "$OUT/$1.txt" | awk 'NF' | tr '\n' ' ' | sed 's/ $//'; }
t() { # number, description, got, want
  if [ "$3" = "$4" ]; then echo "PASS  Task $1  $2"
  else echo "FAIL  Task $1  $2 (got: '${3:-nothing}')"; fi; }
d() { k get deploy "$1" -o jsonpath="$2"; }
# "<count> <distinct lines>" of: image ready, for Pods matching a selector
pods() { k get pod -l "$1" -o jsonpath='{range .items[*]}{.spec.containers[0].image} {.status.containerStatuses[0].ready}{"\n"}{end}' | awk 'NF{n++; s[$0]=1} END{printf "%d", n; for (l in s) printf " | %s", l}'; }
kept() { local u; u=$(d "$1" '{.metadata.uid}'); if [ -n "$u" ] && [ "$u" = "$(cat "$OUT/.uid-$1" 2>/dev/null)" ]; then echo same; else echo recreated; fi; }
# desired updated ready available
state() { d "$1" '{.spec.replicas} {.status.updatedReplicas} {.status.readyReplicas} {.status.availableReplicas}'; }

t 1 "Deployment, ReplicaSet, Pod and ready counts" "$(f count)" "4 5 10 5"
rsname=$(cat "$OUT/.frontend-rs" 2>/dev/null)
i=$(f info); case "$i" in "busybox888 4 0 ImagePullBackOff $rsname"|"busybox888 4 0 ErrImagePull $rsname") i=ok ;; esac
t 2 "frontend-deployment report" "$i" ok
t 3 "deployment-1 running" "$(state deployment-1)" "2 2 2 2"
t 3 "deployment-2 running" "$(state deployment-2)" "2 2 2 2"
t 4 "httpd-frontend" "$(state httpd-frontend) $(d httpd-frontend '{.spec.template.spec.containers[0].image}')" "3 3 3 3 httpd:2.4-alpine"
t 5 "api replicas and image" "$(state api) $(d api '{.spec.template.spec.containers[0].image}')" "4 4 4 4 nginx:1.27-alpine"
t 5 "api container name and port" "$(d api '{.spec.template.spec.containers[0].name} {.spec.template.spec.containers[0].ports[0].containerPort}')" "api 80"
t 5 "api Pod labels" "$(d api '{.spec.template.metadata.labels.app} {.spec.template.metadata.labels.tier}')" "api backend"
t 5 "api rollout strategy" "$(d api '{.spec.strategy.type} {.spec.strategy.rollingUpdate.maxSurge} {.spec.strategy.rollingUpdate.maxUnavailable}')" "RollingUpdate 1 0"
[ -s "$OUT/api.yaml" ] && m=ok || m=""
t 5 "api manifest saved" "$m" ok
t 6 "frontend-deployment fixed" "$(state frontend-deployment) $(pods app=frontend-deployment)" "4 4 4 4 4 | busybox:1.37 true"
t 6 "frontend-deployment kept, not recreated" "$(kept frontend-deployment)" same
t 6 "ReplicaSet count recorded" "$(f rs-count)" 2
t 7 "cache rolled out" "$(state cache) $(pods app=cache)" "2 2 2 2 2 | nginx:1.27-alpine true"
t 7 "cache kept, not recreated" "$(kept cache)" same
t 8 "orders report" "$(f orders)" "3/3 1"
t 8 "orders restored" "$(state orders) $(pods app=orders)" "3 3 3 3 3 | nginx:1.27-alpine true"
t 8 "orders kept, not recreated" "$(kept orders)" same
t 9 "checkout running" "$(state checkout) $(pods app=checkout)" "3 3 3 3 3 | nginx:1.27-alpine true"
t 9 "checkout uses the right ServiceAccount" "$(d checkout '{.spec.template.spec.serviceAccountName}')" checkout-sa
t 9 "checkout kept, not recreated" "$(kept checkout)" same
