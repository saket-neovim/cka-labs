# Lab 3: Deployments

**Environment:** kind · **Target time:** 30 minutes · **Risk:** none, it only touches the `lab03` namespace

Jump to the [tasks](#lab).

## Lesson

### What it is and why it exists

A [ReplicaSet](../02-replicasets/README.md) keeps N Pods running, but changing its template leaves the running Pods
alone. A **Deployment** sits above ReplicaSets and handles that change for you: it creates a new ReplicaSet for the
new template, scales it up while scaling the old one down, and keeps the old one so you can go back.

It's the normal way to run a stateless app. Apps that need stable names use a StatefulSet, and one Pod per node uses
a DaemonSet.

### How it works

```
 Deployment  web                     replicas, template, strategy
     │ owns
     ├── ReplicaSet web-7d9c6b5f4    old template, scaled to 0 (kept as history)
     └── ReplicaSet web-5b8f7c9d6    new template, 3 replicas
              │ owns
              ├── Pod web-5b8f7c9d6-x2k4p
              ├── Pod web-5b8f7c9d6-9qmzt
              └── Pod web-5b8f7c9d6-lw7hd
```

Each layer has one job. The Deployment controller manages ReplicaSets. The ReplicaSet controller manages Pods. The
scheduler and kubelet do the rest.

The hash in the names is the `pod-template-hash` label. The Deployment adds it to each ReplicaSet's selector and Pod
labels, so two ReplicaSets with the same `app` label never fight over Pods. Don't edit it.

**Trace: you create a Deployment with `replicas: 3`**

1. The API server validates it and stores it in etcd.
2. The Deployment controller hashes the Pod template and creates ReplicaSet `<name>-<hash>` with 3 replicas.
3. The ReplicaSet controller creates 3 Pods named `<name>-<hash>-<random>`.
4. The scheduler places them and the kubelets start them.
5. Status flows back up: Pod → ReplicaSet → Deployment.

**Trace: you change the image (3 replicas, default strategy)**

The defaults are `maxSurge: 25%` rounded **up** (1) and `maxUnavailable: 25%` rounded **down** (0). So there are at
most 4 Pods, and always at least 3 available. (Pods still shutting down aren't counted, so you may briefly see more.)

| Step | Old RS | New RS | Available |
|---|---|---|---|
| Start | 3 | 0 | 3 |
| Add one new Pod | 3 | 1 | 3 |
| It becomes Ready, so remove an old one | 2 | 1 | 3 |
| Add, wait, remove | 1 | 2 | 3 |
| Add, wait, remove | 0 | 3 | 3 |

If the new Pod never becomes Ready, the rollout stops at the second row. The app stays up on the old Pods, and the
Deployment still looks almost healthy. After `progressDeadlineSeconds` (600) it reports `ProgressDeadlineExceeded`,
but it **does not roll back by itself**.

**What triggers a rollout:** only a change to `spec.template` (image, env, labels, resources and so on). Scaling does
not, and creates no new ReplicaSet or revision.

### Reading `kubectl get deploy`

```
NAME   READY   UP-TO-DATE   AVAILABLE
web    3/3     1            3
```

| Column | Meaning |
|---|---|
| `READY` | Ready Pods / desired Pods. It counts old **and** new Pods |
| `UP-TO-DATE` | Pods built from the current template |
| `AVAILABLE` | Pods that have been Ready for at least `minReadySeconds` |

`3/3` alone does not mean your change is live. Check that `UP-TO-DATE` equals desired too, or run
`kubectl rollout status`.

### Where to look when it's broken

Errors appear at different levels, so go down the chain:

| Symptom | Where the reason is |
|---|---|
| Pods exist but aren't Ready | `kubectl describe pod`, `kubectl logs` |
| **No Pods at all**, or fewer than desired | `kubectl describe rs <new-rs>`, look for `FailedCreate` |
| Nothing changes after an edit | `kubectl describe deploy` (conditions), `kubectl rollout status` |

`FailedCreate` means the Pod was refused before it existed: for example by a quota, an admission rule, or a reference
to an object that is checked at creation time. There is no Pod to describe.

### ServiceAccounts, the short version

A ServiceAccount is an identity for Pods, used when a process in a Pod calls the Kubernetes API. It belongs to one
namespace. Each namespace has one called `default`, which a Pod uses if it names none. It gets permissions through
RBAC (Labs 33 to 35), and its short-lived token is mounted at `/var/run/secrets/kubernetes.io/serviceaccount/`.

A Pod that names a ServiceAccount that doesn't exist is refused at creation. In a Deployment, set it in the Pod
template as `spec.template.spec.serviceAccountName`.

```bash
kubectl get serviceaccounts                      # short name: sa
kubectl create serviceaccount my-sa
kubectl set serviceaccount deploy/web my-sa
```

### Revisions, rollback and pause

Rolling updates get their own lab (Lab 19). This is what you need now.

```bash
kubectl rollout status deploy/web
kubectl rollout history deploy/web
kubectl rollout history deploy/web --revision=2     # shows that revision's template
kubectl rollout undo deploy/web                     # previous revision
kubectl rollout undo deploy/web --to-revision=1
kubectl rollout restart deploy/web                  # new Pods, same image
kubectl rollout pause deploy/web
kubectl rollout resume deploy/web
```

- Each revision is kept as a ReplicaSet. `revisionHistoryLimit` (10) sets how many old ones are kept.
- `undo` copies the old template back, which becomes a **new** revision number.
- While paused, template changes are stored but **not rolled out**. Scaling still works. `undo` and `restart` are
  refused.
- The `CHANGE-CAUSE` column comes from an annotation:
  `kubectl annotate deploy/web kubernetes.io/change-cause="upgrade to 1.28"`

### Full manifest

```yaml
apiVersion: apps/v1
kind: Deployment               # capital D
metadata:
  name: web
  labels:
    app: web
spec:
  replicas: 3                  # a number, not "3"
  revisionHistoryLimit: 10
  minReadySeconds: 0
  strategy:
    type: RollingUpdate        # or Recreate
    rollingUpdate:
      maxSurge: 1              # number or percentage
      maxUnavailable: 0        # both can't be 0
  selector:                    # required and immutable
    matchLabels:
      app: web
  template:
    metadata:
      labels:                  # must satisfy the selector
        app: web
        tier: frontend
    spec:
      containers:
      - name: web
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
```

`Recreate` removes all old Pods before starting new ones. It causes downtime, and is for apps that can't run two
versions at once. It takes no `rollingUpdate` block.

### Imperative commands

```bash
kubectl create deployment web --image=nginx:1.27-alpine --replicas=3 --port=80
kubectl create deployment web --image=nginx:1.27-alpine $do > web.yaml   # then edit and apply
kubectl scale deploy web --replicas=5
kubectl set image deploy/web nginx=nginx:1.28-alpine    # nginx = CONTAINER name
kubectl set env deploy/web MODE=prod
kubectl set serviceaccount deploy/web my-sa
kubectl edit deploy web
kubectl get deploy,rs,pod -o wide
kubectl describe deploy web
kubectl explain deployment.spec.strategy --recursive
```

`kubectl create deployment` labels everything `app=<name>` and names the container after the image (`nginx` for
`nginx:1.27-alpine`). It has no `--labels` flag, so generate the YAML and edit it when a task needs other labels,
another container name or a strategy. Check the container name before `set image`:

```bash
kubectl get deploy web -o jsonpath='{.spec.template.spec.containers[*].name}'
```

### Common mistakes and exam traps

- Reading `READY 3/3` as "the update worked". Check `UP-TO-DATE`.
- Deleting Pods or ReplicaSets to force a change. Fix the Deployment; it replaces them.
- Editing or scaling the ReplicaSet. The Deployment overwrites it.
- Changing `selector`, which is rejected. You'd have to recreate the Deployment.
- Editing the labels in only one of `selector` and `template.metadata.labels`.
- Using the Deployment name where `set image` wants the container name.
- Forgetting a Deployment is paused, then wondering why nothing happens.
- Deleting and recreating when the task says to modify.

### Where your notes differ

Your Deployments page matches current behaviour. It leaves out strategy, the status columns and pause, which are
covered above. You may see `--record` in older material: it's deprecated, so use the annotation.

### Docs to find in the exam

| Search for | Page |
|---|---|
| `deployment` | Concepts → Workloads → Workload Management → Deployments (manifest, rollback, strategy) |
| `update deployment without downtime` | Tasks → Run Applications (rolling update and pause) |
| `kubectl quick reference` | Reference → kubectl → Quick Reference (`set image`, `rollout`) |

## Lab

Don't open `setup.sh` or `verify.sh` before you finish. Run everything from the repository root:

```bash
bash labs/03-deployments/setup.sh
```

It takes about 30 seconds, longer the first time while images download.

### Tasks

Everything is in namespace `lab03`. Files go in `~/cka/lab03/`, which setup creates.

1. **Before changing anything**, write four lines to `~/cka/lab03/count.txt`: the number of Deployments,
   ReplicaSets, Pods, and Ready Pods.
2. Inspect Deployment `frontend-deployment`. Write five lines to `~/cka/lab03/info.txt`: image, desired replicas,
   ready replicas, the waiting reason of its Pods, and the name of its ReplicaSet.
3. `~/cka/lab03/deploy-1.yaml` and `~/cka/lab03/deploy-2.yaml` are both rejected by the cluster. Fix each file and
   create both Deployments, keeping their names and replica counts.
4. Create a Deployment `httpd-frontend` with 3 replicas of `httpd:2.4-alpine`.
5. Create a Deployment `api`: 4 replicas, container name `api`, image `nginx:1.27-alpine`, container port `80`, Pod
   labels `app=api` and `tier=backend`. During updates it may create 1 extra Pod and must never have any Pod
   unavailable. Save the manifest to `~/cka/lab03/api.yaml`.
6. Fix `frontend-deployment` so that 4 Pods run `busybox:1.37` and are Ready. Don't delete or recreate it. Then write
   the number of ReplicaSets it now has to `~/cka/lab03/rs-count.txt`. In your reply, say in one or two sentences why
   the Pods were replaced this time, unlike in Lab 2.
7. The team set `cache` to `nginx:1.27-alpine`, but its Pods still run the old version. Get the new version running
   without recreating the Deployment.
8. A release of `orders` went wrong. **Before fixing it**, write two lines to `~/cka/lab03/orders.txt`: its `READY`
   value and its `UP-TO-DATE` value. Then return it to the last working version.
9. **Troubleshooting:** `checkout` should run 3 Pods but has none. Fix it without changing its name, image or replica
   count, and without creating any new object.

### Verify

```bash
bash labs/03-deployments/verify.sh
```

### Cleanup

Run this after your review:

```bash
bash labs/03-deployments/cleanup.sh
```
