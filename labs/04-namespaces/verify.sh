#!/usr/bin/env bash
# Prints PASS/FAIL per task. Read-only. Paste the whole output back.
. "$(dirname "$0")/lib.sh"
g() { kubectl "$@" 2>/dev/null; }
f() { [ -f "$OUT/$1.txt" ] && tr -d ' \t\r' < "$OUT/$1.txt" | awk 'NF' | tr '\n' ' ' | sed 's/ $//'; }
t() { # number, description, got, want
  if [ "$3" = "$4" ]; then echo "PASS  Task $1  $2"
  else echo "FAIL  Task $1  $2 (got: '${3:-nothing}')"; fi; }
kept() { # namespace, kind, name
  local u; u=$(g -n "$1" get "$2" "$3" -o jsonpath='{.metadata.uid}')
  if [ -n "$u" ] && [ "$u" = "$(cat "$OUT/.uid-$3" 2>/dev/null)" ]; then echo same; else echo recreated-or-missing; fi; }
# "desired ready"
state() { g -n "$1" get deploy "$2" -o jsonpath='{.spec.replicas} {.status.readyReplicas}'; }

t 1 "namespace and research Pod counts" "$(f count)" "$(cat "$OUT/.ns-count" 2>/dev/null) 3"
t 2 "namespace of the blue Pod" "$(f blue)" finance
t 3 "redis Pod in finance" "$(g -n finance get pod redis -o jsonpath='{.spec.containers[0].image} {.metadata.labels.tier} {.status.containerStatuses[0].ready}')" "redis:7-alpine db true"
t 4 "qa namespace labels" "$(g get ns qa -o jsonpath='{.metadata.labels.team} {.metadata.labels.env}')" "qa test"
m=""; grep -q 'kind: *Namespace' "$OUT/qa.yaml" 2>/dev/null && m=ok
t 4 "qa manifest saved" "$m" ok
r=$(g -n qa get deploy qa-web -o jsonpath='{.status.readyReplicas}')
[ "${r:-0}" -ge 2 ] && r=ok
t 4 "qa-web running" "$(g -n qa get deploy qa-web -o jsonpath='{.spec.template.spec.containers[0].image}') $r" "nginx:1.27-alpine ok"
t 5 "default namespace of the context" "$(g config view --minify -o jsonpath='{..namespace}')" research
t 6 "DNS names" "$(f dns)" "db-service db-service.dev db-service.dev.svc.cluster.local"
t 6 "answer from the dev database" "$(f dev-db)" dev-database
t 7 "qa-quota limits" "$(g -n qa get quota qa-quota -o jsonpath='{.spec.hard.pods} {.spec.hard.count/deployments\.apps}')" "4 2"
t 7 "qa-web scaled against the quota" "$(state qa qa-web)" "6 4"
t 7 "READY value recorded" "$(f scale)" "4/6"
t 8 "payments running" "$(state billing payments)" "4 4"
t 8 "team-quota allows exactly 4 Pods" "$(g -n billing get quota team-quota -o jsonpath='{.spec.hard.pods}') $(kept billing quota team-quota)" "4 same"
t 8 "payments kept, not recreated" "$(kept billing deploy payments)" same
t 9 "report running" "$(state analytics report)" "3 3"
t 9 "report requests" "$(g -n analytics get deploy report -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu} {.spec.template.spec.containers[0].resources.requests.memory}')" "100m 64Mi"
t 9 "compute-quota unchanged" "$(g -n analytics get quota compute-quota -o jsonpath='{.spec.hard.requests\.cpu} {.spec.hard.requests\.memory}') $(kept analytics quota compute-quota)" "500m 512Mi same"
t 9 "report kept, not recreated" "$(kept analytics deploy report)" same
t 10 "release running" "$(state staging release) $(g -n staging get deploy release -o jsonpath='{.spec.template.spec.serviceAccountName}')" "2 2 deployer"
t 10 "release kept, not recreated" "$(kept staging deploy release)" same
