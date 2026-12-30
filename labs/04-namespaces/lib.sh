# Safety guard: these labs only ever run against a local kind cluster.
OUT="$HOME/cka/lab04"
LABEL="cka-lab=04"
SETUP_NS="research finance marketing dev staging billing analytics"
ALL_NS="$SETUP_NS qa"   # qa is the one you create in the tasks
ctx=$(kubectl config current-context 2>/dev/null)
case "$ctx" in
  kind-*) ;;
  *) echo "STOP: current context is '$ctx', not a kind cluster. Run: kubectl config use-context kind-cka"; exit 1 ;;
esac
