# CKA Labs

Text lessons and hands-on labs for the Certified Kubernetes Administrator exam (Kubernetes v1.37).
Each lab has a lesson, exam-style tasks, and scripts to set up, verify and clean up.

## Requirements

Docker, [kind](https://kind.sigs.k8s.io/) and kubectl.

## Quick start

```bash
kind create cluster --config setup/kind-cka.yaml   # skip if you already have the cluster
kubectl config use-context kind-cka
bash --rcfile setup/exam.bashrc                    # optional: exam-like shell
```

Then, for each lab:

1. Read the lab's `README.md`.
2. Run `setup.sh`.
3. Do the tasks.
4. Run `verify.sh`, which prints PASS or FAIL per task.
5. Run `cleanup.sh`.

> **Spoilers:** don't open `setup.sh` or `verify.sh` before finishing a lab. They show the faults and answers.

The scripts refuse to run unless the current kubectl context starts with `kind-`.

## Exam shell setup

```bash
export do='--dry-run=client -o yaml'
export now='--grace-period=0 --force'
echo 'set et ts=2 sw=2 sts=2 ai nu' >> ~/.vimrc
```

`$do` works in bash but not in zsh, which passes it as one argument. In vim, run `:set paste` before pasting YAML.

## Contents

| # | Topic | Status |
|---|---|---|
| – | [Cluster architecture](lessons/cluster-architecture.md) | Lesson |
| 1 | [Pods](labs/01-pods/README.md) | Ready |
| 2 | [ReplicaSets](labs/02-replicasets/README.md) | Ready |
| 3 | [Deployments](labs/03-deployments/README.md) | Ready |
| 4 | [Namespaces](labs/04-namespaces/README.md) | Ready |

59 labs are planned, across core concepts, scheduling, monitoring, application lifecycle, cluster maintenance,
security, storage, networking, installation, Helm and Kustomize, troubleshooting, and kubectl.

## Exam domains

Troubleshooting 30% · Cluster Architecture, Installation & Configuration 25% · Services & Networking 20% ·
Workloads & Scheduling 15% · Storage 10%

Check the [Linux Foundation CKA page](https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/) for the current exam version.
