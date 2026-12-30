# Lab 4: Namespaces

**Environment:** kind · **Target time:** 30 minutes · **Risk:** low. It only creates and deletes its own namespaces, and task 5 changes the default namespace of your current context (cleanup puts it back to `default`).

Jump to the [tasks](#lab).

## Lesson

### What it is and why it exists

A **namespace** is a named partition of one cluster. It gives you:

- **A scope for names.** `dev` and `staging` can each have a Deployment called `web`.
- **A target for policy.** Quotas, permissions (RBAC, Lab 33) and NetworkPolicies (Lab 38) are applied per namespace.
- **A unit of cleanup.** Deleting a namespace deletes everything in it.

It is closer to an Azure resource group than to a subscription or a VPC. By itself it does **not** isolate the
network or the nodes: a Pod in `dev` can reach a Pod in `prod`, and both can run on the same node.

### The namespaces you start with

| Namespace | Holds |
|---|---|
| `default` | Objects you create without naming a namespace |
| `kube-system` | Control plane and add-ons: API server, scheduler, CoreDNS, kube-proxy |
| `kube-public` | Readable by everyone, by convention. Holds `cluster-info` on kubeadm clusters |
| `kube-node-lease` | One Lease object per node, its heartbeat |

kind also adds `local-path-storage`. Don't create names starting with `kube-`.

### What is and isn't namespaced

```
 cluster
 ├── cluster-scoped:  Node, Namespace, PersistentVolume, StorageClass, ClusterRole
 ├── namespace dev    Pod, Deployment, ReplicaSet, Service, ServiceAccount, ConfigMap,
 ├── namespace qa     Secret, Role, ResourceQuota, LimitRange, ...
```

Don't memorise it. Ask the cluster:

```bash
kubectl api-resources --namespaced=true
kubectl api-resources --namespaced=false
```

### How it works

A namespace isn't a process or a network. It is an object, plus a field (`metadata.namespace`) on other objects, plus
a part of the API path and of the etcd key:

```
/api/v1/namespaces/dev/pods/web          API path
/registry/pods/dev/web                   etcd key
```

**Trace: `kubectl get pods` with no `-n`**

1. kubectl reads the current context in your kubeconfig: cluster, user and **namespace**.
2. If the context has no namespace, it uses `default`.
3. It requests `/api/v1/namespaces/<namespace>/pods`.
4. The API server checks your permissions in that namespace and returns only those Pods.

So "No resources found in default namespace" often means you are looking in the wrong place.

**Trace: you create a namespace**

1. The API server stores the Namespace object and adds the label `kubernetes.io/metadata.name=<name>`.
2. Controllers create a ServiceAccount `default` and a ConfigMap `kube-root-ca.crt` inside it.
3. It is ready to use.

**Trace: you delete a namespace**

1. The status becomes `Terminating`, and nothing new can be created in it.
2. The namespace controller deletes every object inside.
3. When none are left, the Namespace itself is removed.

There is no confirmation and no undo. A namespace stuck in `Terminating` usually has an object with a **finalizer**
(a "do this before deleting me" marker) that nothing is handling. `kubectl describe ns <name>` shows what is left.

### Manifests

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: dev                # lowercase letters, digits and "-", at most 63 characters
  labels:
    team: payments         # optional
```

A namespaced object says where it lives in its metadata:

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

If the manifest has a `namespace` and you pass a different `-n`, kubectl refuses. If the manifest has none, `-n`
or the context decides.

### Imperative commands

```bash
kubectl create namespace dev                         # short: kubectl create ns dev
kubectl create namespace dev $do > dev.yaml          # then add labels and apply
kubectl label ns dev team=payments
kubectl get ns --show-labels
kubectl get ns --no-headers | wc -l                  # count them
kubectl run web --image=nginx:1.27-alpine -n dev
kubectl get pods -n dev
kubectl get pods -A                                  # every namespace
kubectl get pods -A --field-selector metadata.name=web   # find an object by name
kubectl get all -n dev                               # common workload kinds only, not everything
kubectl delete ns dev
```

Change the default namespace of your current context, then check it:

```bash
kubectl config set-context --current --namespace=dev
kubectl config view --minify | grep namespace:
kubectl config set-context --current --namespace=default      # switch back
```

`$do` is the `--dry-run=client -o yaml` variable from the [exam shell setup](../../README.md#exam-shell-setup). It
works in bash, not zsh.

### Reaching another namespace: Services and DNS

Services are Lab 5. This is what you need here. A **Service** is a stable name and IP in front of a set of Pods,
chosen by label. The cluster DNS (CoreDNS) gives each Service a name that includes its namespace:

```
 db-service . dev . svc . cluster.local
 └ Service    └ namespace
```

| From a Pod in `marketing` | Reaches |
|---|---|
| `db-service` | the Service in `marketing` |
| `db-service.dev` | the Service in `dev` |
| `db-service.dev.svc.cluster.local` | the Service in `dev` (fully qualified) |

**Trace: a Pod in `marketing` looks up `db-service.dev`**

1. The kubelet wrote the Pod's `/etc/resolv.conf` with
   `search marketing.svc.cluster.local svc.cluster.local cluster.local`.
2. The resolver tries `db-service.dev.marketing.svc.cluster.local`, which doesn't exist.
3. It tries `db-service.dev.svc.cluster.local`, which does. CoreDNS returns the Service's IP.

To test from inside a Pod (`exec` runs a command in a running container):

```bash
kubectl -n marketing exec <pod> -- cat /etc/resolv.conf
kubectl -n marketing exec <pod> -- wget -qO- http://<name>
```

### Limiting a namespace: ResourceQuota

A **ResourceQuota** caps the total a namespace may use. It can count objects or add up resources.

A container can declare **requests**: the CPU and memory reserved for it (`100m` is a tenth of a CPU, `64Mi` is
64 mebibytes). **Limits** are the maximum it may use. Lab 11 covers both properly.

```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: dev-quota
  namespace: dev              # a quota applies to its own namespace only
spec:
  hard:
    pods: "10"
    count/deployments.apps: "3"   # count/<resource>.<group> for other objects
    requests.cpu: "2"             # sum of all Pods' CPU requests
    requests.memory: 2Gi
```

```bash
kubectl create quota dev-quota -n dev --hard=pods=10,count/deployments.apps=3
kubectl get quota -n dev
kubectl describe quota dev-quota -n dev          # Used against Hard
kubectl edit quota dev-quota -n dev
kubectl set resources deploy/web -n dev --requests=cpu=100m,memory=64Mi
```

**Trace: a Deployment meets a quota of `pods: 2`, wanting 4**

1. The Deployment is accepted, and so is its ReplicaSet. The quota counts Pods, not intentions.
2. The ReplicaSet creates Pods. The API server's quota check allows two.
3. The third is refused with `403 Forbidden ... exceeded quota`.
4. There is no Pending Pod. The reason is in `kubectl describe rs` as a `FailedCreate` event.

Three things to know:

- If a quota covers `requests.cpu` or `requests.memory`, every **new** Pod must declare that value, or it is refused
  with `must specify requests.cpu`. You met `FailedCreate` in Lab 3; this is another cause.
- A quota doesn't touch Pods that already exist.
- After you remove the cause (raise a quota, create a missing object), the ReplicaSet retries on a growing delay of
  up to about 16 minutes, so nothing may happen at first. To make it try now, delete one of its Pods. If it has no
  Pods, delete the ReplicaSet: the Deployment creates it again. Changing the Pod template (such as `set resources`)
  also tries at once, because it creates a new ReplicaSet.

A quota limits the namespace total. A **LimitRange** sets defaults and maximums for each container; that is Lab 11.

### Common mistakes and exam traps

- Forgetting `-n`, and creating or checking in `default`. Read the namespace in the task first.
- Changing the context's namespace and forgetting it. Use `-n` or switch back.
- `-A` with `create` or `run`. It is for reading; creating needs `-n`.
- Creating an object before its namespace exists.
- Using the short Service name across namespaces.
- Referencing a ServiceAccount, ConfigMap or Secret from another namespace. A Pod can only use its own namespace's.
- Assuming a namespace blocks traffic. It doesn't without a NetworkPolicy.
- Looking for a Pending Pod when a quota refused it.

### Where your notes differ

Your Namespaces page matches current behaviour. It lists three initial namespaces; there are four, including
`kube-node-lease`. It doesn't say that a quota on CPU or memory forces every new Pod to declare them. It mentions
`kubectx`/`kubens` elsewhere: practise with `kubectl config set-context`, and don't count on extra tools in the exam.

### Docs to find in the exam

| Search for | Page |
|---|---|
| `namespaces` | Concepts → Overview → Objects in Kubernetes → Namespaces (`set-context` command) |
| `resource quota` | Concepts → Policies → Resource Quotas (manifest, `count/` syntax) |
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
