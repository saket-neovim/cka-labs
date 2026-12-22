# Cluster architecture

Kubernetes stores the state you want, and independent loops keep pushing reality towards it.
No component gives direct orders to another. Each one watches the API server and does its own part.

```
             kubectl
                │ HTTPS :6443
┌───────────────▼────────────── CONTROL PLANE ─┐
│          kube-apiserver ◄────► etcd :2379    │
│            ▲         ▲                       │
│   scheduler│         │controller-manager     │
└────────────┼─────────┼───────────────────────┘
             │ watch / update status
┌────────────▼──────── EVERY NODE ─────────────┐
│ kubelet ──CRI──► containerd ──► runc ──► Pod │
│ kube-proxy ──► iptables rules for Services   │
│ CNI plugin ──► Pod IPs and Pod-to-Pod routes │
└──────────────────────────────────────────────┘
```

## Components

| Component | Job | If it stops |
|---|---|---|
| **etcd** | Stores all cluster state under `/registry/...` | The API can't read or write state |
| **kube-apiserver** | Authenticates, authorizes, validates; the only one that talks to etcd | `kubectl` fails; running containers keep running |
| **kube-scheduler** | Picks a node and records it in `spec.nodeName` | New Pods stay `Pending` with no events |
| **controller-manager** | Runs the Deployment, ReplicaSet, Node and other controllers | Pods aren't replaced, scaling does nothing |
| **kubelet** | Starts Pods on its node, runs probes, reports status | Node goes `NotReady` |
| **kube-proxy** | Turns Services into iptables rules | Service changes stop reaching that node |
| **containerd** | Pulls images and runs containers | No new containers on that node |

Where each one runs in a kubeadm or kind cluster:

- **Static Pods:** etcd, API server, scheduler and controller manager. The kubelet starts them from files in
  `/etc/kubernetes/manifests/`, which is how the API server can start before any API exists.
- **DaemonSet:** kube-proxy.
- **systemd services:** kubelet and containerd. Debug them with `systemctl` and `journalctl -u kubelet`, not `kubectl`.

## Trace: `kubectl run nginx --image=nginx`

1. kubectl builds a Pod object and POSTs it to the API server.
2. The API server runs authentication → authorization → mutating admission → schema validation → validating admission,
   then writes to etcd. The Pod is now `Pending` with no node.
3. The scheduler sees a Pod without `nodeName`. It filters out unsuitable nodes, scores the rest, and binds the Pod to the winner.
4. That node's kubelet sees a Pod assigned to it and calls containerd over the CRI.
5. containerd creates the Pod sandbox (the `pause` container, which holds the network namespace), and the CNI plugin gives it an IP.
6. containerd pulls the image and starts the container through runc.
7. The kubelet reports status to the API server, and you see `Running`.

The events show the same story:

```
Scheduled  default-scheduler  Successfully assigned lab01/nginx to cka-worker
Pulling    kubelet            Pulling image "nginx:1.27-alpine"
Pulled     kubelet            Successfully pulled image "nginx:1.27-alpine" in 7.168s
Created    kubelet            Container created
Started    kubelet            Container started
```

To troubleshoot, find the last step that worked. No `Scheduled` event means a scheduling problem. `Scheduled` but no
`Pulled` means an image problem. `Started` followed by restarts means the app itself is failing.

## Trace: a node dies

1. The kubelet stops sending heartbeats.
2. The node controller checks every 5s. After 50s without a heartbeat it marks the node `Unknown`, shown as `NotReady`.
3. After about 5 more minutes, Pods on it are evicted.
4. Controllers such as ReplicaSets create replacements elsewhere. A bare Pod is never replaced.

## containerd and crictl

Use `crictl` when `kubectl` can't help, for example when the API server is down. Run it on the node:

```bash
crictl pods                 # Pod sandboxes
crictl ps -a                # containers, including exited ones
crictl logs <container-id>
crictl inspect <container-id>
```

`ctr` is containerd's own debug tool, and `nerdctl` is a Docker-style CLI. Don't create containers with `crictl`,
because the kubelet doesn't know about them and may remove them.

## Look at it yourself

```bash
kubectl -n kube-system get pods -o wide
docker exec cka-control-plane ls /etc/kubernetes/manifests
docker exec cka-worker systemctl status kubelet --no-pager
```

List the Pod keys stored in etcd. The etcd image has no shell, so call `etcdctl` directly:

```bash
kubectl -n kube-system exec etcd-cka-control-plane -- etcdctl \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  get /registry/pods --prefix --keys-only
```

## Outdated advice to ignore

| Older material | Current |
|---|---|
| Node grace period 40s | 50s, then eviction after 5 minutes |
| `kubectl exec etcd-... -- sh -c "etcdctl ..."` | Fails: the etcd image has no shell |
| `ETCDCTL_API=3` | No longer needed; v3 is the default |
| kube-proxy connects Pods across nodes | The CNI plugin does that; kube-proxy handles Services |
