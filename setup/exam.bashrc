# Practice shell that behaves like the exam's bash. Start it with:
#   bash --rcfile setup/exam.bashrc
# It does not change your zsh setup or your ~/.vimrc.
[ -r /opt/homebrew/etc/profile.d/bash_completion.sh ] && . /opt/homebrew/etc/profile.d/bash_completion.sh
source <(kubectl completion bash)
alias k=kubectl
complete -o default -F __start_kubectl k
export do='--dry-run=client -o yaml'      # k run x --image=nginx $do > x.yaml
export now='--grace-period=0 --force'     # k delete pod x $now
export VIMINIT='set et ts=2 sw=2 sts=2 ai nu'
export EDITOR=vim
PS1='[cka] \w \$ '
