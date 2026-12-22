# Lab 1: Pods

**Environment:** kind · **Target time:** 25 minutes · **Risk:** none, it only touches the `lab01` namespace

Read [Cluster architecture](../../lessons/cluster-architecture.md) first. Jump to the [tasks](#lab).

## Lesson

A Pod is the smallest thing Kubernetes schedules: one or more containers that always run together on one node. They share:

- **Network:** one IP, so they reach each other on `localhost` and can't use the same port.
- **Volumes:** any volume that both containers mount.

They don't share a filesystem by default. To scale, add more Pods, not more containers in a Pod.

### Full manifest

```yaml
apiVersion: v1              # Pods are in the core group, so just v1
kind: Pod
metadata:
  name: shop
  namespace: default
  labels:                   # how Services and controllers find it
    app: shop
spec:
  restartPolicy: Always     # Always (default) | OnFailure | Never
  containers:               # a list: each item starts with "-"
  - name: web
    image: nginx:1.27-alpine
    imagePullPolicy: IfNotPresent
    ports:
    - containerPort: 80     # documentation only; doesn't open anything
    env:
    - name: MODE
      value: "prod"         # env values must be strings
  - name: helper
    image: busybox:1.37
    command: ["sh", "-c", "sleep 3600"]
```

`imagePullPolicy` defaults to `Always` for `:latest` or no tag, and `IfNotPresent` for any other tag.

### Reading `kubectl get pods`

```
NAME   READY   STATUS             RESTARTS
shop   1/2     CrashLoopBackOff   4
```

`READY 1/2` means 1 of 2 containers is ready. `STATUS` is a summary, not the actual phase.

| Status | Meaning | Look at |
|---|---|---|
| `Pending` | Not scheduled, or still starting | `describe` → Events |
| `ErrImagePull` / `ImagePullBackOff` | Wrong name, tag, registry or credentials; back-off means it's waiting to retry | `describe` → Events |
| `CrashLoopBackOff` | Starts, exits, restarts with growing delays | `logs --previous` |
| `CreateContainerConfigError` | Missing ConfigMap or Secret | `describe` → Events |
| `Completed` | Exited with code 0 | Often normal for one-off work |

Debug order: `get pods -o wide` → `describe pod` → `logs` → `logs --previous` → `exec`.

### Imperative commands

`$do` is defined in the [exam shell setup](../../README.md#exam-shell-setup).

```bash
kubectl run shop --image=nginx:1.27-alpine --labels=app=shop,env=dev --port=80
kubectl run job1 --image=busybox:1.37 --restart=Never --command -- sleep 60
kubectl run shop --image=nginx $do > shop.yaml
kubectl get pod shop -o jsonpath='{.spec.nodeName}'
kubectl logs shop -c helper --previous
kubectl exec -it shop -c web -- sh
kubectl set image pod/shop web=nginx:1.28-alpine    # web = CONTAINER name
kubectl explain pod.spec.containers --recursive | less
```

Everything after `--` goes to the container. With `--command` it replaces the image's entrypoint. Without it, it's
passed as arguments.

### Changing a running Pod

A normal edit can change only a few `spec` fields, mainly container `image`, `activeDeadlineSeconds` and added
`tolerations`. You can't change `command`, `env`, ports or volumes that way. For those, recreate the Pod:

```bash
kubectl get pod shop -o yaml > shop.yaml
vim shop.yaml
kubectl replace --force -f shop.yaml     # deletes, then creates
```

If `kubectl edit` rejects your change, it saves your version to a temp file and prints the path. Use that file with
`replace --force`.

### Common mistakes and exam traps

- Forgetting `-n <namespace>`.
- Putting kubectl flags after `--`, where they go to the container instead.
- Using the Pod name instead of the container name in `set image`.
- Running plain `logs` on a crashing container and getting nothing. Add `--previous`.
- Recreating a Pod when the task says to modify it, or losing its labels and env when you do recreate it.
- Seeing `Running` and moving on. Check `READY` too.

### Docs to find in the exam

| Search for | Page |
|---|---|
| `pods` | Concepts → Workloads → Pods |
| `kubectl quick reference` | Reference → kubectl → Quick Reference |
| `debug pods` | Tasks → Monitoring, Logging, and Debugging → Debug Pods |
| `crictl` | Tasks → Debugging Kubernetes nodes with crictl |

## Lab

Don't open `setup.sh` or `verify.sh` before you finish. Run everything from the repository root:

```bash
bash labs/01-pods/setup.sh
```

### Tasks

Everything is in namespace `lab01`. Answer files go in `~/cka/lab01/`, which setup creates.

1. **Before creating anything**, write the number of Pods in `lab01` to `~/cka/lab01/count.txt`.
2. Create a Pod named `nginx` with image `nginx:1.27-alpine` and label `tier=web`.
3. Write the image used by the `newpods-*` Pods to `~/cka/lab01/image.txt`.
4. Write each `newpods-*` Pod and its node to `~/cka/lab01/nodes.txt`, one per line: `<pod-name> <node-name>`.
5. Inspect Pod `webapp`. Write exactly three lines to `~/cka/lab01/webapp.txt`:
   - the number of containers in its spec
   - its `READY` value, as shown by `kubectl get pods`
   - the reason container `agentx` is waiting
6. Delete Pod `webapp`.
7. Generate a manifest at `~/cka/lab01/redis.yaml` for a Pod named `redis` with image `redis123`, and create the Pod
   from it. Then fix the **live Pod** to use `redis:7-alpine` **without deleting or recreating it**. It must be Running.
8. Create a Pod named `toolbox` with image `busybox:1.37` that runs `sleep 3600` and is never restarted. From inside it,
   fetch the `nginx` Pod's web page by Pod IP and save the output to `~/cka/lab01/page.txt`.
9. Go to the node running the `nginx` Pod. Using `crictl`, find its container ID and save it to
   `~/cka/lab01/container-id.txt`. On kind, `docker exec -it <node> bash` replaces `ssh <node>`.
10. **Troubleshooting:** Pod `orders-api` isn't healthy. Save the log line showing the cause to `~/cka/lab01/error.txt`,
    then fix the Pod so it stays Running and Ready. Its name, container name, image, labels and environment variables
    must not change.

### Verify

```bash
bash labs/01-pods/verify.sh
```

Run it within an hour of task 7, because that check uses events, which expire.

### Cleanup

```bash
bash labs/01-pods/cleanup.sh
```
