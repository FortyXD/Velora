setopt auto_cd
setopt auto_pushd pushd_ignore_dups pushd_silent
setopt auto_list auto_menu auto_param_slash complete_in_word
typeset -U path PATH

# --- History ---------------------------------------------------------------
# Keep durable history shared by kitty/tmux/tty shells, not just this session.
HISTFILE="$HOME/.zsh_history"
HISTSIZE=100000                # entries kept in memory
SAVEHIST=100000                # entries written to HISTFILE

setopt EXTENDED_HISTORY        # timestamped format; shared durations may be zero
setopt SHARE_HISTORY           # append commands and import other shells' history
setopt HIST_EXPIRE_DUPS_FIRST  # expire duplicates before unique entries
setopt HIST_IGNORE_DUPS        # omit consecutive duplicate commands
setopt HIST_IGNORE_SPACE       # omit commands starting with a space
setopt HIST_REDUCE_BLANKS      # strip redundant whitespace before storing
setopt HIST_VERIFY             # review history expansion before executing it
# --- End history -----------------------------------------------------------

if [[ -d /opt/anaconda ]]; then
  export OPENSSL_MODULES=/opt/anaconda/lib/ossl-modules
  export CONDA_EXE=/opt/anaconda/bin/conda
  export _CONDA_EXE=/opt/anaconda/bin/conda
  export CONDA_PYTHON_EXE=/opt/anaconda/bin/python
  export _CONDA_ROOT=/opt/anaconda
  export CONDA_PREFIX=/opt/anaconda
  export CONDA_DEFAULT_ENV=base
  export CONDA_PROMPT_MODIFIER='(base) '
  export CONDA_SHLVL=1
  path=(/opt/anaconda/bin /opt/anaconda/condabin $path)
  # Let Conda's ncurses find Kitty and tmux in the system terminfo database.
  export TERMINFO_DIRS="${TERMINFO_DIRS:-/usr/share/terminfo:/opt/anaconda/share/terminfo}"

  __conda_lazy_load() {
    unfunction conda 2>/dev/null || true
    source /opt/anaconda/etc/profile.d/conda.sh
  }

  conda() {
    __conda_lazy_load
    conda "$@"
  }
fi

if command -v dircolors >/dev/null 2>&1; then
  eval "$(dircolors -b)"
fi

autoload -Uz compinit
zmodload zsh/complist

zstyle ':completion:*' menu select=1
zstyle ':completion:*' group-name ''
zstyle ':completion:*' verbose yes
zstyle ':completion:*:descriptions' format '%F{cyan}%d%f'
zstyle ':completion:*:warnings' format '%F{red}No matches for: %d%f'
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' special-dirs true
zstyle ':completion:*' squeeze-slashes true

compinit

bindkey -M menuselect '^[[Z' reverse-menu-complete

source /usr/share/fzf/completion.zsh 2>/dev/null
source /usr/share/fzf/key-bindings.zsh 2>/dev/null

ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#6c7086'
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh

alias ls='eza --icons --group-directories-first'
alias ll='eza -la --icons --group-directories-first'
alias cat='bat'
alias grep='rg'

eval "$(zoxide init zsh)"
eval "$(starship init zsh)"
source "$HOME/.config/quickshell/ii/scripts/supergfxctl.zsh"
# Lens records directories only. It does not start the service or inspect commands.
function _velora_lens_directory() {
  [[ -S "${XDG_RUNTIME_DIR:-/nonexistent}/velora-lens/search.sock" ]] || return 0
  [[ -x "$HOME/.local/bin/velora-searchd" ]] || return 0
  "$HOME/.local/bin/velora-searchd" record zsh </dev/null >/dev/null 2>&1 &!
}
autoload -Uz add-zsh-hook
add-zsh-hook chpwd _velora_lens_directory
export PATH="/usr/local/racket/bin:$PATH"
