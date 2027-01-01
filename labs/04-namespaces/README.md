# Lab 4: Namespaces

**Environment:** kind · **Target time:** 30 minutes · **Risk:** low. It only creates and deletes its own namespaces, and task 5 changes the default namespace of your current context (cleanup puts it back to `default`).

Jump to the [tasks](#lab).

## Lesson

### What it is and why it exists

A **namespace** is a folder for objects inside one cluster. One cluster can hold many.

- **Names don't clash.** `dev` and `staging` can each have a Deployment called `web`.
- **Rules go per folder.** You can set limits (quotas), permissions (RBAC, Lab 33) and traffic rules
  (NetworkPolicies, Lab 38) on one namespace.
- **Easy cleanup.** Delete the namespace and everything in it goes too.

In Azure terms it is more like a resource group than a subscription or a network. A namespace does **not** block
traffic or separate machines: a Pod in `dev` can still talk to a Pod in `prod`, and both can run on the same node.

### The namespaces you start with

| Namespace | What is in it |
|---|---|
| `default` | Your objects, if you don't name a namespace |
| `kube-system` | Kubernetes' own parts: API server, scheduler, CoreDNS, kube-proxy |
| `kube-public` | Things anyone may read, such as `cluster-info` on kubeadm clusters |
| `kube-node-lease` | Each node's "I'm still alive" signal (a Lease object) |

kind also adds `local-path-storage`. Don't create names starting with `kube-`.

### What lives in a namespace and what doesn't

Most things you create live in a namespace. Things that belong to the whole cluster don't.

```
 cluster
 ├── not in any namespace:  Node, Namespace, PersistentVolume, StorageClass, ClusterRole
 ├── namespace dev          Pod, Deployment, ReplicaSet, Service, ServiceAccount, ConfigMap,
 └── namespace qa           Secret, Role, ResourceQuota, LimitRange, ...
```

Don't memorise it. Ask the cluster:

```bash
kubectl api-resources --namespaced=true
kubectl api-resources --namespaced=false
```

### How it works

Nothing runs for a namespace. It is just a name written on each object. `dev/web` and `qa/web` are two separate
entries, like two files with the same name in different folders. That name shows up in three places:

```
namespace: dev                           in the object's YAML
/api/v1/namespaces/dev/pods/web          in the address kubectl calls
/registry/pods/dev/web                   in the database (etcd)
```

**What happens when you run `kubectl get pods` without `-n`**

1. kubectl checks your settings file (`~/.kube/config`). The current **context** in it says which cluster, which
   user and which namespace to use.
2. If no namespace is set there, it uses `default`.
3. It asks the API server for the Pods in that one namespace.
4. The API server checks you are allowed, and answers.

So "No resources found in default namespace" doesn't mean the cluster is empty. Your Pods may be in another
namespace.

**What happens when you create a namespace**

1. The API server saves it and labels it `kubernetes.io/metadata.name=<name>`.
2. Kubernetes adds a ServiceAccount `default` and a ConfigMap `kube-root-ca.crt` inside it.
3. It is ready to use.

**What happens when you delete one**

1. It shows `Terminating`, and you can't create anything new in it.
2. Kubernetes deletes everything inside.
3. Then the namespace itself disappears.

There is no "are you sure?" and no undo. If it stays in `Terminating`, something inside usually has a **finalizer**
(a "clean up before deleting me" marker) that nobody is handling. `kubectl describe ns <name>` shows what is left.

### Manifests

Creating a namespace:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: dev                # lowercase letters, digits and "-", at most 63 characters
  labels:
    team: payments         # optional
```

Putting an object into it:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web
  namespace: dev           # the namespace must already exist
  labels:
    app: web
spec:
  containers:
  - name: web
    image: nginx:1.27-alpine
```

If the YAML names one namespace and your `-n` names another, kubectl refuses. If the YAML names none, `-n` or your
context decides.

### Commands

```bash
kubectl create namespace dev                         # short: kubectl create ns dev
kubectl create namespace dev $do > dev.yaml          # write YAML, add labels, then apply
kubectl label ns dev team=payments
kubectl get ns --show-labels
kubectl get ns --no-headers | wc -l                  # count them
kubectl run web --image=nginx:1.27-alpine -n dev
kubectl get pods -n dev                              # one namespace
kubectl get pods -A                                  # all namespaces
kubectl get pods -A --field-selector metadata.name=web   # find an object by name
kubectl get all -n dev                               # common kinds only, not really "all"
kubectl delete ns dev
```

To stop typing `-n` every time, change your context's namespace, then check it:

```bash
kubectl config set-context --current --namespace=dev
kubectl config view --minify | grep namespace:
kubectl config set-context --current --namespace=default      # switch back
```

`$do` is the `--dry-run=client -o yaml` variable from the [exam shell setup](../../README.md#exam-shell-setup). It
works in bash, not zsh.

### Reaching another namespace: Services and DNS

Pods get new IP addresses whenever they are replaced. A **Service** gives a group of Pods one name and IP that don't
change. (Services are Lab 5. This is all you need for now.)

**The rule: a short name only looks in your own namespace. To reach another, add the namespace.**

| From a Pod in `marketing` | Reaches |
|---|---|
| `db-service` | the Service in `marketing` |
| `db-service.dev` | the Service in `dev` |
| `db-service.dev.svc.cluster.local` | the Service in `dev` (the full name) |

```
 db-service . dev . svc . cluster.local
 └ Service    └ namespace
```

**Why the short names work.** Every Pod has a small settings file, `/etc/resolv.conf`. In `marketing` it looks
roughly like this:

```
nameserver 10.96.0.10          # who to ask: the cluster DNS, CoreDNS
search marketing.svc.cluster.local svc.cluster.local cluster.local
options ndots:5                # fewer than 5 dots in a name: try the endings first
```

The Pod adds each `search` ending to the name you typed, one at a time, and stops at the first that exists.
For `db-service.dev`:

1. `db-service.dev.marketing.svc.cluster.local` doesn't exist.
2. `db-service.dev.svc.cluster.local` exists, so it uses that.

If you type just `db-service` when you meant the one in `dev`, you get no error. You silently reach the
`marketing` one.

To test from inside a Pod (`exec` runs a command in a running container):

```bash
kubectl -n marketing exec <pod> -- cat /etc/resolv.conf
kubectl -n marketing exec <pod> -- wget -qO- http://<name>
```

### Limiting a namespace: ResourceQuota

A **ResourceQuota** is a budget for one namespace. It can limit how many objects there are, or how much CPU and
memory they ask for in total.

A container can declare **requests** (the CPU and memory set aside for it) and **limits** (the most it may use).
`100m` is a tenth of a CPU and `64Mi` is about 64 MB. Lab 11 covers both properly.

```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: dev-quota
  namespace: dev              # the budget applies to this namespace only
spec:
  hard:
    pods: "10"
    count/deployments.apps: "3"   # count/<resource>.<group> for other objects
    requests.cpu: "2"             # all Pods' CPU requests added together
    requests.memory: 2Gi
```

```bash
kubectl create quota dev-quota -n dev --hard=pods=10,count/deployments.apps=3
kubectl get quota -n dev
kubectl describe quota dev-quota -n dev          # compare Used with Hard
kubectl edit quota dev-quota -n dev
kubectl set resources deploy/web -n dev --requests=cpu=100m,memory=64Mi
```

**Example: the budget is 2 Pods and a Deployment wants 4**

1. The Deployment and its ReplicaSet are created without complaint.
2. The ReplicaSet creates Pods, and the first two are allowed.
3. The third is refused: `403 Forbidden ... exceeded quota`.
4. You won't see a Pending Pod, because it was never created. Look for a `FailedCreate` event with
   `kubectl describe rs`.

Three things to know:

- If the quota limits `requests.cpu` or `requests.memory`, every **new** Pod must state that value, or it is refused
  with `must specify requests.cpu`. You met `FailedCreate` in Lab 3; this is another cause.
- A quota doesn't remove or change Pods that already exist.
- After you fix the cause (raise the quota, create the missing object), the ReplicaSet doesn't try again at once. It
  waits longer after each failure, up to about 16 minutes. To make it try now, delete one of its Pods. If it has no
  Pods, delete the ReplicaSet and the Deployment will create it again. Changing the Pod template (such as with
  `set resources`) also works, because that creates a new ReplicaSet.

A quota limits the namespace as a whole. A **LimitRange** sets defaults and maximums for each container (Lab 11).

### Common mistakes and exam traps

- Forgetting `-n`, so you create or check in `default`. Read the namespace in the task first.
- Changing your context's namespace and forgetting you did.
- Using `-A` to create something. `-A` is for reading; creating needs `-n`.
- Creating an object before its namespace exists.
- Using the short Service name across namespaces.
- Pointing a Pod at a ServiceAccount, ConfigMap or Secret in another namespace. It can only use its own.
- Assuming a namespace blocks traffic. It doesn't without a NetworkPolicy.
- Looking for a Pending Pod when a quota refused it.

### Where your notes differ

Your Namespaces page is still correct. Two additions: there are four starting namespaces, not three (you're missing
`kube-node-lease`), and a CPU or memory quota forces every new Pod to state those values. Your notes also mention
`kubectx`/`kubens`: practise with `kubectl config set-context`, and don't count on extra tools in the exam.

### Docs to find in the exam

| Search for | Page |
|---|---|
| `namespaces` | Concepts → Overview → Objects in Kubernetes → Namespaces (`set-context` command) |
| `resource quota` | Concepts → Policies → Resource Quotas (YAML, `count/` syntax) |
| `dns for services and pods` | Concepts → Services, Load Balancing, and Networking (name format) |

## Lab

Don't open `setup.sh` or `verify.sh` before you finish. Run everything from the repository root:

```bash
bash labs/04-namespaces/setup.sh
```

It takes about a minute, longer the first time while images download. It creates several namespaces and stops without
changing anything if one of those names is already taken.

### Tasks

Files go in `~/cka/lab04/`, which setup creates. Do the tasks in order.

1. **Before creating anything**, write two lines to `~/cka/lab04/count.txt`: the number of namespaces in the cluster,
   then the number of Pods in `research`.
2. A Pod called `blue` is somewhere in the cluster. Write its namespace to `~/cka/lab04/blue.txt`.
3. In namespace `finance`, create Pod `redis` with image `redis:7-alpine` and label `tier=db`.
4. Write a manifest for namespace `qa`, with labels `team=qa` and `env=test`, to `~/cka/lab04/qa.yaml` and create it
   from that file. Then create Deployment `qa-web` in `qa` with 2 replicas of `nginx:1.27-alpine`.
5. Make `research` the default namespace of your current context.
6. Pod `client` in `marketing` needs two databases, both behind a Service called `db-service`: one in `marketing`, one
   in `dev`. Write three lines to `~/cka/lab04/dns.txt`: the shortest name for the `marketing` one, the shortest name
   for the `dev` one, and the fully qualified name of the `dev` one. Then, from `client`, fetch the web page of the
   `dev` database and save the response to `~/cka/lab04/dev-db.txt`.
7. In `qa`, create ResourceQuota `qa-quota` allowing at most 4 Pods and 2 Deployments. Then scale `qa-web` to 6
   replicas, leave it there, and write its `READY` value to `~/cka/lab04/scale.txt`.
8. **Troubleshooting:** `payments` in `billing` should run 4 Pods. Fix it. The namespace must keep its quota, which
   should allow exactly that many Pods. Don't recreate the Deployment or the quota.
9. **Troubleshooting:** `report` in `analytics` has no Pods. Get all 3 running, with each container requesting
   `100m` CPU and `64Mi` memory. Don't change the quota or recreate the Deployment.
10. **Troubleshooting:** `release` in `staging` has no Pods. Fix it without changing or recreating the Deployment.

### Verify

```bash
bash labs/04-namespaces/verify.sh
```

### Cleanup

Run this after your review. It deletes the lab's namespaces and everything in them:

```bash
bash labs/04-namespaces/cleanup.sh
```

Paste your commands and output, or ask for a hint.
