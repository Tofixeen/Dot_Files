# ~/.config/zsh/.zshrc
# Optimized, fast, and correct Zsh config

######################################
# Basic Options
######################################
setopt AUTO_CD EXTENDED_GLOB NOMATCH 
setopt INTERACTIVE_COMMENTS
setopt PROMPT_SUBST

######################################
# History
######################################
#HISTFILE="$HOME/.histfile"
HISTFILE="$HOME/.histfile"
HISTSIZE=11000
SAVEHIST=10000
setopt APPEND_HISTORY INC_APPEND_HISTORY
setopt HIST_IGNORE_DUPS HIST_FIND_NO_DUPS
setopt HIST_REDUCE_BLANKS EXTENDED_HISTORY
setopt SHARE_HISTORY
setopt HIST_EXPIRE_DUPS_FIRST HIST_SAVE_NO_DUPS

######################################
# XDG Base Directories
######################################
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_STATE_HOME="$HOME/.local/state"
######################################
# Prompt
######################################
PS1='%B%F{blue}%~%f%b 
%(?.%F{green}.%F{red})❯%f '

######################################
# Vi Mode
######################################
bindkey -v

######################################
# Autoloads
######################################
autoload -Uz colors 
colors

######################################
# Completion (FAST)
######################################
autoload -Uz compinit

ZCOMPDUMP="${XDG_CACHE_HOME}/zcompdump"

if [[ ! -f $ZCOMPDUMP || $ZCOMPDUMP -ot ${ZDOTDIR:-$HOME}/.zshrc ]]; then
  compinit -d "$ZCOMPDUMP"
else
  compinit -C -d "$ZCOMPDUMP"
fi

setopt COMPLETE_IN_WORD ALWAYS_TO_END AUTO_MENU
unsetopt MENU_COMPLETE

######################################
# Completion Styling
######################################
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list \
  'm:{[:lower:]}={[:upper:]}' \
  'm:{[:lower:][:upper:]}={[:upper:][:lower:]}' \
  'l:|=* r:|=*'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' verbose true
zstyle ':completion:*' rehash true

######################################
# Aliases
######################################
[[ -f "$XDG_CONFIG_HOME/zsh/aliasrc" ]] && source "$XDG_CONFIG_HOME/zsh/aliasrc"

######################################
# Plugin Loader
######################################
PLUGIN_DIR="$XDG_CONFIG_HOME/zsh/pluginrc"

load_plugin() {
  local plugin="$1"
  [[ -f $plugin ]] && source "$plugin"
}

load_remaining_plugins() {
  # Autosuggestions
  load_plugin "$PLUGIN_DIR/zsh-autosuggestions/zsh-autosuggestions.zsh" ||
  load_plugin "$PLUGIN_DIR/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh"

  # History substring search
  load_plugin "$PLUGIN_DIR/zsh-history-substring-search/zsh-history-substring-search.zsh" ||
  load_plugin "$PLUGIN_DIR/zsh-history-substring-search/zsh-history-substring-search.plugin.zsh"

  # Vi mode enhancements
  load_plugin "$PLUGIN_DIR/zsh-vi-mode/zsh-vi-mode.plugin.zsh"

  # Keybindings (after widgets exist)
  if typeset -f history-substring-search-up >/dev/null; then
    bindkey '^[[A' history-substring-search-up
    bindkey '^[[B' history-substring-search-down
    bindkey -M vicmd 'k' history-substring-search-up
    bindkey -M vicmd 'j' history-substring-search-down
  fi

  # Syntax highlighting MUST be last
  load_plugin "$PLUGIN_DIR/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ||
  load_plugin "$PLUGIN_DIR/zsh-syntax-highlighting/F-Sy-H.plugin.zsh"
}

if command -v zsh-defer >/dev/null; then
  zsh-defer load_remaining_plugins
else
  load_remaining_plugins
fi

######################################
# Man Page Colors
######################################
export LESS_TERMCAP_mb=$'\e[01;32m'
export LESS_TERMCAP_md=$'\e[01;32m'
export LESS_TERMCAP_me=$'\e[0m'
export LESS_TERMCAP_se=$'\e[0m'
export LESS_TERMCAP_so=$'\e[01;47;34m'
export LESS_TERMCAP_ue=$'\e[0m'
export LESS_TERMCAP_us=$'\e[01;36m'
export LESS='-R'

######################################
# Utility Functions
######################################
######################################
# Lazy-load NVM
######################################
export NVM_DIR="$HOME/.nvm"
nvm() {
  unset -f nvm
  [[ -s "$NVM_DIR/nvm.sh" ]] && source "$NVM_DIR/nvm.sh"
  nvm "$@"
}

######################################
# Terminal / Editor
######################################
# Simpler prompt inside Neovim terminal
if [[ -n "$NVIM" ]]; then
  PS1='%~ > '
fi

export PATH="$HOME/.local/bin:$PATH"

export EDITOR="nvim"
export PATH="$HOME/src/mpv-launcher:$PATH"

# undo-* commands
export PATH="$HOME/.local/bin/undo:$PATH"

# fastfetch only in the terminal scratchpad (Alt+Y, "st -n spterm" in dwl's config.h)
if [[ "$(</proc/$PPID/cmdline)" == *spterm* ]]; then fastfetch; fi
