# Lab 2: ReplicaSets

**Environment:** kind · **Target time:** 30 minutes · **Risk:** none, it only touches the `lab02` namespace

Jump to the [tasks](#lab).

## Lesson

### What it is and why it exists

A ReplicaSet (RS) keeps a set number of Pods with matching labels running. In [Lab 1](../01-pods/README.md) a deleted
bare Pod stayed deleted. An RS replaces it, including when its node dies.

It has three parts:

- `replicas`: how many Pods you want (defaults to 1).
- `selector`: which Pods count as its own.
- `template`: the Pod to stamp out when there are too few.

You rarely create one directly in real work, because a Deployment (Lab 3) creates and manages ReplicaSets for you.
You still need to read and debug them: every Deployment problem ends up in an RS.

`ReplicationController` (`apiVersion: v1`) is the legacy form. It only supports equality selectors. Don't create new ones.

### How it works

```
              watch                              watch
 ReplicaSet ◄─────── kube-controller-manager ───────► Pods
 (desired: 3)          (ReplicaSet controller)        (matching the selector)
                               │
              too few: create from template, with an ownerReference
              too many: delete
                               │
                               ▼
                        kube-apiserver ◄──► etcd
```

The controller only creates and deletes Pod objects. The scheduler and kubelet do the rest, as for any Pod.

**Trace: you apply an RS with `replicas: 3`**

1. The API server checks that the selector matches the template labels, then stores the RS.
2. The ReplicaSet controller sees it and counts Pods in **the same namespace** that match the selector: 0.
3. It creates 3 Pods from the template, named `<rs-name>-<5 random characters>`. Each gets an `ownerReferences` entry
   pointing at the RS.
4. The scheduler assigns nodes, and each kubelet starts its containers.
5. The controller updates `status.replicas`, `readyReplicas` and `availableReplicas`.

**Trace: you delete one Pod**

1. The controller sees 2 matching Pods, and 3 wanted.
2. It creates 1 new Pod with a new name. It doesn't restart or revive the old one.

A container crash is different: the **kubelet** restarts the container inside the same Pod, and the RS does nothing.

### Selector, labels and ownership

This is the part that gets tested. The **selector** decides which Pods the RS counts. The **ownerReference** records
which Pods it currently controls.

| Situation | Result |
|---|---|
| Template labels don't satisfy the selector | API rejects the RS |
| Template has extra labels beyond the selector | Fine |
| A Pod with no controller owner matches the selector | The RS **adopts** it, whatever image it runs |
| Adoption takes the count above `replicas` | Surplus Pods are deleted, often the newcomer |
| You change a Pod's label so it stops matching | The RS **releases** it and creates a replacement |
| You change `selector` on an existing RS | Rejected: the field is immutable |
| You change the template (image, env and so on) | Existing Pods are **not** touched; only new Pods use it |
| `kubectl delete rs x` | The RS and its Pods are deleted |
| `kubectl delete rs x --cascade=orphan` | Only the RS is deleted; the Pods keep running |

See who owns a Pod:

```bash
kubectl get pod <pod> -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}'
kubectl describe pod <pod> | grep 'Controlled By'
```

### Which Pod goes on scale down

Roughly in this order:

1. Pods that are unscheduled, `Pending` or not Ready.
2. Pods with a lower `controller.kubernetes.io/pod-deletion-cost` annotation (default 0, can be negative).
3. Pods on nodes that hold more replicas of this RS.
4. Newer Pods.

The annotation is a best-effort hint, not a guarantee.

### Full manifest

```yaml
apiVersion: apps/v1          # not v1
kind: ReplicaSet
metadata:
  name: shop
  labels:                    # labels on the RS itself; the selector ignores these
    app: shop
spec:
  replicas: 3
  selector:                  # required, immutable
    matchLabels:
      app: shop
  template:                  # a Pod without apiVersion and kind
    metadata:
      labels:                # must satisfy the selector
        app: shop
        tier: web
    spec:
      containers:
      - name: web
        image: nginx:1.27-alpine
```

**Set-based selector.** Use `matchExpressions` for "one of several values". The operators are `In`, `NotIn`, `Exists`
and `DoesNotExist`. If you give both `matchLabels` and `matchExpressions`, a Pod must satisfy all of them.

```yaml
  selector:
    matchExpressions:
    - key: env
      operator: In
      values: [staging, prod]
```

### Imperative commands

There is **no** `kubectl create replicaset`. Generate a Deployment and convert it:

```bash
kubectl create deployment shop --image=nginx:1.27-alpine --replicas=3 $do > shop.yaml
vim shop.yaml    # kind: ReplicaSet, delete the "strategy: {}" line
kubectl apply -f shop.yaml
```

Then:

```bash
kubectl get rs -o wide                       # IMAGES and SELECTOR columns
kubectl describe rs shop                     # Events show create failures
kubectl get pods -l app=shop --show-labels
kubectl get pods -l 'env in (staging,prod)'
kubectl scale rs shop --replicas=5
kubectl set image rs/shop web=nginx:1.28-alpine     # web = container name; template only
kubectl edit rs shop
kubectl label pod <pod> app=other --overwrite       # "key-" removes a label
kubectl annotate pod <pod> controller.kubernetes.io/pod-deletion-cost=-10
kubectl explain rs.spec --recursive | less
```

To make existing Pods pick up a changed template, delete them (`kubectl delete pod -l app=shop`) or scale to 0 and back.

### Common mistakes and exam traps

- Fixing the template image and stopping there. The broken Pods stay broken until you delete them.
- Writing `apiVersion: v1`. The error is `no matches for kind "ReplicaSet" in version "v1"`.
- Choosing a selector that also matches someone else's Pods.
- Deleting a Pod to "scale down". The RS just replaces it.
- Deleting and recreating the RS when the task says to modify it.
- Using an image such as `busybox` with no `command`. It exits at once and goes into `CrashLoopBackOff`.
- Reading `CURRENT` as healthy. Check `READY`.
- Scaling an RS that a Deployment owns. The Deployment sets it back.

### Where your notes differ from current behaviour

| Your notes | Current |
|---|---|
| `kubectl explain replicaset \| grep VERSION` to find the right `apiVersion` | It prints `VERSION: v1` with `GROUP: apps` on a separate line. Combine them into `apps/v1`, or use `kubectl api-resources \| grep replicaset` |
| Selector must match the template labels exactly | The template needs to **satisfy** the selector. Extra labels are fine |

### Docs to find in the exam

| Search for | Page |
|---|---|
| `replicaset` | Concepts → Workloads → Workload Management → ReplicaSet (full manifest to copy) |
| `labels and selectors` | Concepts → Overview → Objects → Labels and Selectors (`matchExpressions` syntax) |
| `owners and dependents`, `cascading deletion` | Concepts → Architecture → Garbage Collection and related pages |

## Lab

Don't open `setup.sh` or `verify.sh` before you finish. Run everything from the repository root:

```bash
bash labs/02-replicasets/setup.sh
```

It takes about 30 seconds, longer the first time while images download.

### Tasks

Everything is in namespace `lab02`. Files go in `~/cka/lab02/`, which setup creates.

1. **Before changing anything**, write two lines to `~/cka/lab02/count.txt`: the number of Pods, then the number of
   ReplicaSets.
2. Inspect ReplicaSet `new-replica-set`. Write four lines to `~/cka/lab02/info.txt`: desired replicas, image, ready
   replicas, and the waiting reason of its Pods.
3. Delete one Pod of `new-replica-set` and write its name to `~/cka/lab02/deleted.txt`. In your reply, say in one
   sentence what happened next and why.
4. Make `new-replica-set` run **5** Ready Pods on image `busybox:1.37`. Don't delete or recreate the ReplicaSet.
5. `~/cka/lab02/rs-1.yaml` and `~/cka/lab02/rs-2.yaml` are both rejected by the cluster. Fix each file and create
   both ReplicaSets, keeping their names and replica counts.
6. Create a ReplicaSet `web-rs` with 3 replicas of `nginx:1.27-alpine`. Its Pods have labels `app=web-rs` and
   `tier=web`. Its selector must use `matchExpressions`: `tier` is one of `web` or `web-canary`. Save the manifest to
   `~/cka/lab02/web-rs.yaml`.
7. One Pod of ReplicaSet `frontend` needs debugging. Without deleting or restarting it, take it out of the
   ReplicaSet's control and add the label `debug=true`. `frontend` must still have 3 Ready Pods of its own.
8. **Troubleshooting:** users report that some `payments` requests get an old version. ReplicaSet `payments` should
   run 3 Pods on `nginx:1.27-alpine`. Write the name of the wrong Pod to `~/cka/lab02/stray.txt`, then fix it without
   editing the ReplicaSet. Tell me how that Pod got there.
9. Delete ReplicaSet `legacy` but leave its Pods running.
10. Scale ReplicaSet `batch` to 2 so that the Pod removed is the one labelled `drain=me`.

### Verify

```bash
bash labs/02-replicasets/verify.sh
```

### Cleanup

Run this after your review:

```bash
bash labs/02-replicasets/cleanup.sh
```
