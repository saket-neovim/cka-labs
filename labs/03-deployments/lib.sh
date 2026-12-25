# Safety guard: these labs only ever run against a local kind cluster.
NS=lab03
OUT="$HOME/cka/lab03"
ctx=$(kubectl config current-context 2>/dev/null)
case "$ctx" in
  kind-*) ;;
  *) echo "STOP: current context is '$ctx', not a kind cluster. Run: kubectl config use-context kind-cka"; exit 1 ;;
esac
