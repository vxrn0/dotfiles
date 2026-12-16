#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '

[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

if [ -d /usr/lib/jvm/default ]; then
    export JAVA_HOME=/usr/lib/jvm/default
    export PATH="$JAVA_HOME/bin:$PATH"
fi

export PATH="$HOME/.local/bin:$HOME/.local/node/bin:$PATH"
