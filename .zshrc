prepare_linux_config() (
  # Serialize initialization on the existing checkout file, including the
  # interval between unlinking the legacy .config and installing its replacement.
  zmodload zsh/system && zsystem flock "$HOME/dotfiles/.zshrc" || return 1
  if [[ ! -L ~/.config || "$(readlink ~/.config)" != "$HOME/dotfiles/.config" ]]; then
    mkdir -p ~/.config
    return
  fi

  local staged_config
  staged_config=$(mktemp -d "$HOME/.config-dotfiles.XXXXXXXX") || return 1
  # A world-readable source file can rely on its parent for confidentiality.
  umask 077
  if ! (
    mkdir "$staged_config/.config" || exit 1
    if [[ -f ~/.config/mise/config.toml ]]; then
      mkdir "$staged_config/.config/mise" &&
        cp -p ~/.config/mise/config.toml "$staged_config/.config/mise/"
    fi
  ); then
    rm -rf -- "$staged_config"
    return 1
  fi
  if ! (rm ~/.config && mv "$staged_config/.config" "$HOME/"); then
    [[ -e ~/.config || -L ~/.config ]] || ln -s "$HOME/dotfiles/.config" ~/.config
    rm -rf -- "$staged_config"
    return 1
  fi
  rmdir "$staged_config"
)

case $OSTYPE in
  darwin*)
    export XDG_CONFIG_HOME="$HOME/dotfiles/.config"
    if [[ -L ~/.config || ! -e ~/.config ]]; then
      ln -sfn "$XDG_CONFIG_HOME" ~/.config
    fi
    ;;
  linux*)
    export XDG_CONFIG_HOME="$HOME/.config"
    if [[ -L ~/.config || ! -d ~/.config ]]; then
      prepare_linux_config || return 1
    fi
    if [[ ! -e ~/.config/git ]]; then
      ln -sfn "$HOME/dotfiles/.config/git" ~/.config/git
    fi
    ;;
esac
unfunction prepare_linux_config

################################
### znap: Zsh plugin manager
################################

# Download Znap, if it's not there yet.
[[ -r ~/.znap/znap.zsh ]] ||
    git clone --depth 1 -- \
        https://github.com/marlonrichert/zsh-snap.git ~/.znap
# Make sure the repos directory exists
# -p: creates the parent directory if it doesn't exist(/aaa/bbb/ccc -> aaa, bbb, ccc ex)
mkdir -p ~/.znap/repos
source ~/.znap/znap.zsh

zstyle ':znap:*' repos-dir ~/.znap/repos
zstyle ':completion:*' list-colors 'di=34' 'ln=35' 'so=32' 'ex=31' 'bd=46;34' 'cd=43;34'

# Load plugins (To install and update plugins, run `znap pull` command)
znap source marlonrichert/zsh-autocomplete
znap source zsh-users/zsh-syntax-highlighting
znap source zsh-users/zsh-autosuggestions
znap source rupa/z
znap source mafredri/zsh-async

################################
### theme
################################
if [[ $OSTYPE == darwin* ]]; then
  dotfiles_homebrew_prefix=${HOMEBREW_PREFIX:-/opt/homebrew}

  # Enable Powerlevel10k instant prompt near the top of ~/.zshrc.
  # Initialization that may require console input must go above this block.
  if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
    source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
  fi
  if [[ -r "$dotfiles_homebrew_prefix/share/powerlevel10k/powerlevel10k.zsh-theme" ]]; then
    source "$dotfiles_homebrew_prefix/share/powerlevel10k/powerlevel10k.zsh-theme"
  fi

  path=(
    "$dotfiles_homebrew_prefix/bin"
    /usr/local/opt/{icu4c,openssl@1.1,krb5,libiconv,curl,bzip2,libxml2,bison}/bin
    "$path[@]"
  )
  export PKG_CONFIG_PATH="/usr/local/opt/icu4c/lib/pkgconfig:/usr/local/opt/openssl@1.1/lib/pkgconfig:/usr/local/opt/krb5/lib/pkgconfig:$PKG_CONFIG_PATH"
  export LDFLAGS="-L/usr/local/opt/zlib/lib"
  export CPPFLAGS="-I/usr/local/opt/zlib/include"

  export ANDROID_SDK_ROOT="$HOME/Library/Android/sdk"
  export ANDROID_HOME="$ANDROID_SDK_ROOT"
  export PATH="$PATH:$ANDROID_SDK_ROOT/platform-tools:$ANDROID_SDK_ROOT/cmdline-tools/latest/bin"

  if [[ -r "$dotfiles_homebrew_prefix/opt/zinit/zinit.zsh" ]]; then
    source "$dotfiles_homebrew_prefix/opt/zinit/zinit.zsh"
    autoload -Uz _zinit
    (( ${+_comps} )) && _comps[zinit]=_zinit
  fi
fi

export PATH="$HOME/.cache/.bun/bin:$PATH"
export WEZTERM_CONFIG_FILE="$HOME/dotfiles/.config/WezTerm/wezterm.lua"
export WEZTERM_CONFIG_DIR="$HOME/dotfiles/.config/WezTerm"

# User-installed tools must take precedence when mise activates.
export PATH="$HOME/.local/bin:$HOME/.local/share/u-agents/bin:$PATH"
if (( $+commands[mise] )); then
  eval "$(mise activate zsh)"
fi

### Color configuration
export CLICOLOR=1
export TERM=xterm-256color

#################################
## prompt
PROMPT='%F{red}%d%f$ '

#################################
## alias

# eza (highrighter)
if (( $+commands[eza] )); then
  alias ls='eza --icons --git'
  alias lt='eza -T -L 3 -a -I "node_modules|.git|.cache" --icons'
  alias ltl='eza -T -L 3 -a -I "node_modules|.git|.cache" -l --icons'
  alias ll='eza -l -aa -h -@ -m --icons --git --time-style=long-iso --color=auto --group-directories-first'
else
  case $OSTYPE in
    darwin*) alias ls='ls -GF' ;;
    linux*) alias ls='ls --color=auto' ;;
  esac
fi

# git diff function
g_diff() {
  if [[ $# -eq 0 ]]; then
    command git diff
    return
  fi

  if [[ $1 == <-> ]]; then
    local steps=$1
    shift
    case $steps in
      0) command git diff HEAD "$@" ;;
      1) command git diff HEAD^ HEAD "$@" ;;
      *) command git diff HEAD~"$steps" HEAD "$@" ;;
    esac
    return
  fi

  command git diff "$@"
}

## git
alias gs='git status'
alias gaa='git add .'
alias ga='git add'
alias gc='git checkout'
alias gm='git commit -m'
alias gps='git push'
alias gpl='git pull origin'
alias gpm='git pull origin master'
alias gmm='git merge'
alias gr-s='git reset --soft HEAD^'
alias gr-h='git reset --hard HEAD^'
alias gd=g_diff
alias gf='git fetch'
alias gl='git log'
alias grb='git rebase'
alias gb='git branch'

# claude code
alias c='claude'
alias c-d='claude --dangerously-skip-permissions'

# codex
alias co='codex'
alias co-d='codex --dangerously-bypass-approvals-and-sandbox'

# antigravity
alias ag='agy'
alias ag-d='agy --dangerously-skip-permissions'

# qwen
alias qw='qwen'

# opencode
alias oc='opencode'
# aicommits (settings)
alias aicd='aicommits config set generate=3 max-length=40 locale=en model=gpt-5-nano'

## shell
dirtouch() {
    mkdir -p "$(dirname $1)"
    touch "$1"
}
alias mkf=dirtouch

## zsh
alias sz='source ~/dotfiles/.zshrc'
alias vz='vi ~/dotfiles/.zshrc'

## vim
alias sv='source ~/.vimrc'
alias vv='vi ~/.vimrc'

## nvim
alias cdnn='cd ~/dotfiles/.config/nvim'

## SocialDog
alias cds='cd ~/speakgain'
alias cdsw='cd ~/speakgain/.worktrees'
alias cdsd='cd ~/speakgain/.worktrees/develop'

## Trander
alias cdt='cd ~/trander'
alias cdf='cd ~/trander-flutter'
alias cdfm='cd ~/trander-flutter/master'
alias cdfw='cd ~/trander-flutter/.worktrees'
alias cdr='cd ~/trander-rust'
alias cdrm='cd ~/trander-rust/main'
alias cdrw='cd ~/trander-rust/.worktrees'

## trander-web
alias cdw='cd ~/trander-web'
alias cdwm='cd ~/trander-web/main'
alias cdww='cd ~/trander-web/.worktrees'

## dotfiles
alias cdd='cd ~/dotfiles'
## WezTerm
alias cddw='cd ~/dotfiles/.config/WezTerm'
## u_agents
alias cddu='cd ~/uuter/main/u_agents'

## Surfingkeys-conf
alias cdm='cd ~/surfingkeys-conf'

## LangUp
alias cdl='cd ~/LangUp'

## Hammerspoon
alias cdh='cd ~/dotfiles/.hammerspoon'

## astro-blog
alias cdb='cd ~/astro-blog'

## gg
alias cdn='cd ~/gg-ai-agent-family'
alias cdna='cd ~/gg-ai-agent-family/app'
alias cdn2='cd ~/gg-ai-agent-family-2'
alias cdna2='cd ~/gg-ai-agent-family-2/app'
alias cdn3='cd ~/gg-ai-agent-family-3'
alias cdna3='cd ~/gg-ai-agent-family-3/app'

# Enliminal
alias cde='cd ~/enliminal'

# zenn
alias cdz='cd ~/zenn'
# ./run-server.sh -f

# Obsidian
alias cdu='cd ~/uuta'

# u
alias cduu='cd ~/u'

## npc
alias cdp='cd ~/npc-qa-bot'
alias cdpn='cd ~/npc-qa-bot/iframe_next'

## .claude
alias cdc='cd ~/.claude'

## key-leap
alias cdk='cd ~/key-leap'

## To parent group-directoris
alias a='cd ../'
alias aa='cd ../../'
alias aaa='cd ../../../'

## gvimrc(vimの見た目)
alias sg='source ~/.gvimrc'
alias vg='vi ~/.gvimrc'

## neovim
alias nn='nvim'
alias nnz='nvim ~/dotfiles/.zshrc'
alias nni='nvim ~/dotfiles/.config/nvim/init.lua'
alias nnb='nvim ~/dotfiles/Brewfile'
alias nng='nvim ~/dotfiles/.config/ghostty/config'
alias nnh='nvim ~/dotfiles/.hammerspoon/init.lua'

# tmux
alias tm-s='tmux new -s'
alias tm-ls='tmux ls'
alias tm-a='tmux attach -t'

## silicon
alias sl='silicon --from-clipboard -l rs --to-clipboard'

# On macOS the whole .config link may already expose nvim.
if [[ ! -e ~/.config/nvim ]]; then
  ln -sfn "$HOME/dotfiles/.config/nvim" ~/.config/nvim
fi

# Keep a standalone tmux config if one already exists.
if [[ -L ~/.tmux.conf || ! -e ~/.tmux.conf ]]; then
  ln -sfn "$HOME/dotfiles/.tmux.conf" ~/.tmux.conf
fi

## peco
function peco-history-selection() {
    local -a reverse_history
    case $OSTYPE in
      darwin*) reverse_history=(tail -r) ;;
      linux*) reverse_history=(tac) ;;
      *) return ;;
    esac
    BUFFER=$(history -n 1 | "${reverse_history[@]}" | awk '!a[$0]++' | peco)
    CURSOR=$#BUFFER
    zle reset-prompt
}

zle -N peco-history-selection
bindkey ';e' peco-history-selection

# search git derectory
alias g='cd $(ghq root)/$(ghq list | peco)'

# find_cd
function find_cd() {
    cd "$(find . -type d | peco)"
}
alias fc="find_cd"

# medis
alias medis="source ~/bin/medis"

if [[ $OSTYPE == darwin* ]]; then
  alias -g PB='| pbcopy'
  alias gls='gls --color'
  # To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
  [[ -r ~/.p10k.zsh ]] && source ~/.p10k.zsh
fi

## lsのカラー
autoload -U compinit
compinit

export LSCOLORS=exfxcxdxbxegedabagacad
export LS_COLORS='di=34:ln=35:so=32:pi=33:ex=31:bd=46;34:cd=43;34:su=41;30:sg=46;30:tw=42;30:ow=43;30'

if [[ -L ~/.zshrc || ! -e ~/.zshrc ]]; then
  ln -sfn "$HOME/dotfiles/.zshrc" ~/.zshrc
fi

alias f="flutter"

# ChatGPT
[[ -r ~/.openai_key.zsh ]] && source ~/.openai_key.zsh

# eBay API keys (EBAY_CLIENT_ID / EBAY_CLIENT_SECRET) for the ebay MCP server
[[ -r "$HOME/.ebay_keys.zsh" ]] && source "$HOME/.ebay_keys.zsh"

# u-agents runner env (U_AGENTS_DATABASE_URL / RUNNER_ID / MACHINE_ID).
# Copy ~/uuter/main/.u_agents_env.zsh.template to ~/.u_agents_env.zsh and fill
# it in so the tmux PM pane and launcher/watchdog share the same runtime
# identity. Guarded so shells without the local file are unaffected. See
# https://github.com/uuta/uuter.
[[ -r "$HOME/.u_agents_env.zsh" ]] && source "$HOME/.u_agents_env.zsh"

# u-agents expects each workspace to expose a main checkout at
# ${workspace_root}/${default_branch}. Keep the existing resorn checkout in
# place and provide that shape through a managed symlink.
if [ -e "$HOME/resorn/.git" ]; then
    mkdir -p "$HOME/resorn-workspace/.worktrees"
    if [ -L "$HOME/resorn-workspace/main" ] || [ ! -e "$HOME/resorn-workspace/main" ]; then
        ln -sfn "$HOME/resorn" "$HOME/resorn-workspace/main"
    fi
fi

# Embulk
export PATH="$HOME/.embulk/bin:$PATH"

# cloud_sql
export PATH="$HOME/cloud_sql_proxy:$PATH"

export NVIM_LOG_FILE="$HOME/.config/nvim/logs.log"
export NVIM_LOG_LEVEL="DEBUG"

# Docker
# Buildツールを使うかどうか
# export DOCKER_BUILDKIT=1

if (( $+commands[yarn] )); then
  yarn_global_bin=$(yarn global bin) && [[ -n $yarn_global_bin ]] &&
    export PATH="$yarn_global_bin:$PATH"
  unset yarn_global_bin
fi

if (( $+commands[gh] )); then
  eval "$(gh completion -s zsh)"
fi

install_linux_claude_settings() {
  local source_settings="$HOME/dotfiles/linux/claude-settings.json"
  local settings="$HOME/.claude/settings.json"

  [[ -f $source_settings ]] || return 0
  if [[ -L $settings ]]; then
    # Replace only the old dotfiles link. Server-managed links can enforce policy.
    [[ $(readlink "$settings") == "$HOME/dotfiles/.claude/settings.json" ]] || return 0
  elif [[ -e $settings ]]; then
    # Regular files can also contain active local policy.
    return 0
  fi

  mkdir -p ~/.claude && ln -sfn "$source_settings" "$settings"
}

case $OSTYPE in
  darwin*)
    if [[ -f ~/dotfiles/.claude/settings.json ]]; then
      mkdir -p ~/.claude
      ln -sf "$HOME/dotfiles/.claude/settings.json" ~/.claude/settings.json
    fi
    if [[ -f ~/dotfiles/codex/config.toml ]]; then
      mkdir -p ~/.codex
      ln -sf "$HOME/dotfiles/codex/config.toml" ~/.codex/config.toml
    fi
    if [[ -f ~/dotfiles/gemini/settings.json ]]; then
      mkdir -p ~/.gemini
      ln -sf "$HOME/dotfiles/gemini/settings.json" ~/.gemini/settings.json
    fi
    ;;
  linux*)
    install_linux_claude_settings || return 1
    # Unlink only the managed macOS configs left by older versions.
    if [[ -L ~/.codex/config.toml && "$(readlink ~/.codex/config.toml)" == "$HOME/dotfiles/codex/config.toml" ]]; then
      rm -f ~/.codex/config.toml
    fi
    if [[ -L ~/.gemini/settings.json && "$(readlink ~/.gemini/settings.json)" == "$HOME/dotfiles/gemini/settings.json" ]]; then
      rm -f ~/.gemini/settings.json
    fi
    ;;
esac
unfunction install_linux_claude_settings

# shared agent instructions: Codex, Claude, and Gemini read the same file
if [ -f "$HOME/dotfiles/agents/AGENTS.md" ]; then
    mkdir -p "$HOME/.codex" "$HOME/.claude" "$HOME/.gemini"
    ln -sf "$HOME/dotfiles/agents/AGENTS.md" "$HOME/.codex/AGENTS.md"
    ln -sf "$HOME/dotfiles/agents/AGENTS.md" "$HOME/.claude/CLAUDE.md"
    ln -sf "$HOME/dotfiles/agents/AGENTS.md" "$HOME/.gemini/GEMINI.md"
fi

# symbolic link for Claude agents and skills
if [ ! -e "$HOME/.claude/agents" ] || { [ -L "$HOME/.claude/agents" ] && [ "$(readlink "$HOME/.claude/agents")" != "$HOME/dotfiles/claude/agents" ]; }; then
    ln -sfn "$HOME/dotfiles/claude/agents" "$HOME/.claude/agents"
fi

if [ ! -e "$HOME/.claude/skills" ]; then
    ln -sfn "$HOME/dotfiles/skills" "$HOME/.claude/skills"
fi

if [ ! -e "$HOME/.claude/hooks" ]; then
    ln -sfn "$HOME/dotfiles/hooks" "$HOME/.claude/hooks"
fi

# symbolic link for Codex/ChatGPT skills
mkdir -p "$HOME/.agents"
# Keep correct links intact; concurrent shells must not follow the destination
# symlink and accidentally create dotfiles/skills/skills.
if [ ! -e "$HOME/.agents/skills" ] || { [ -L "$HOME/.agents/skills" ] && [ "$(readlink "$HOME/.agents/skills")" != "$HOME/dotfiles/skills" ]; }; then
    ln -sfn "$HOME/dotfiles/skills" "$HOME/.agents/skills"
fi

# symbolic link for Gemini skills
mkdir -p "$HOME/.gemini"
if [ ! -e "$HOME/.gemini/skills" ] || { [ -L "$HOME/.gemini/skills" ] && [ "$(readlink "$HOME/.gemini/skills")" != "$HOME/dotfiles/skills" ]; }; then
    ln -sfn "$HOME/dotfiles/skills" "$HOME/.gemini/skills"
fi

if [ -d "$HOME/.gemini/antigravity" ]; then
    if [ ! -e "$HOME/.gemini/antigravity/skills" ] || { [ -L "$HOME/.gemini/antigravity/skills" ] && [ "$(readlink "$HOME/.gemini/antigravity/skills")" != "$HOME/dotfiles/skills" ]; }; then
        ln -sfn "$HOME/dotfiles/skills" "$HOME/.gemini/antigravity/skills"
    fi
fi

### End of Zinit's installer chunk

# pyenv
# export PATH="$HOME/.pyenv/bin:$PATH"
# eval "$(pyenv init --path)"

# python
# Changed path for rye
export PATH="$HOME/.local/share/uv/bin:$PATH"
export PATH="$HOME/.rye/shims:$PATH"

# pyenv
# export PYENV_ROOT="$HOME/.pyenv"
# export PATH="$PYENV_ROOT/bin:$PATH"

export PATH="$HOME/.cargo/bin:$PATH"

if (( $+commands[direnv] )); then
  eval "$(direnv hook zsh)"
fi

# go
if [[ -n $GOPATH ]]; then
  export PATH="$PATH:$GOPATH/bin"
fi

# surfingkeys gulp
export PATH=$PATH:$HOME/surfingkeys-conf/node_modules/.bin

# LangUp
export PYTHONPATH="$HOME/LangUp/project"

if [[ $OSTYPE == darwin* ]]; then
  typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet

  export PATH="$dotfiles_homebrew_prefix/opt/rustup/bin:/usr/local/opt/node@14/bin:$PATH:$dotfiles_homebrew_prefix/share/git-core/contrib/diff-highlight"
  # export PATH="/opt/homebrew/opt/python@3.8/libexec/bin:$PATH"
  # export PATH="/opt/homebrew/Cellar/python@3.10/3.10.11/bin:$PATH"
  # export PATH="/opt/homebrew/bin/conda:$PATH"

  export NVM_DIR="$HOME/.nvm"
  [[ -s "$dotfiles_homebrew_prefix/opt/nvm/nvm.sh" ]] && source "$dotfiles_homebrew_prefix/opt/nvm/nvm.sh"
  [[ -s "$dotfiles_homebrew_prefix/opt/nvm/etc/bash_completion.d/nvm" ]] &&
    source "$dotfiles_homebrew_prefix/opt/nvm/etc/bash_completion.d/nvm"

  if (( $+commands[brew] )); then
    if brew_prefix=$(brew --prefix) && [[ -n $brew_prefix ]]; then
      export JAVA_HOME="$brew_prefix/opt/openjdk"
      export PATH="$JAVA_HOME/bin:$PATH"
    fi
    unset brew_prefix
  fi

  export NEO4J_HOME=/usr/local/neo4j-community-5.26.0
  export PATH="$dotfiles_homebrew_prefix/opt/php@8.2/sbin:$dotfiles_homebrew_prefix/opt/php@8.2/bin:$NEO4J_HOME/bin:$PATH"

  if [[ -L "$XDG_CONFIG_HOME/settings" || ! -e "$XDG_CONFIG_HOME/settings" ]]; then
    ln -sfn "$XDG_CONFIG_HOME/flutter/settings" "$XDG_CONFIG_HOME/settings"
  fi

  if [[ ! -e ~/.hammerspoon ]]; then
    ln -sfn "$HOME/dotfiles/.hammerspoon" ~/.hammerspoon
  fi

  bottom_config="$HOME/Library/Application Support/bottom/bottom.toml"
  if [[ ! -e $bottom_config ]]; then
    mkdir -p "${bottom_config:h}"
    ln -sfn "$XDG_CONFIG_HOME/bottom/bottom.toml" "$bottom_config"
  fi
  unset bottom_config

  # symbolic link for cmux automations (cmux only reads ~/.cmuxterm)
  if [ -d "$HOME/.cmuxterm" ]; then
      ln -sf "$HOME/dotfiles/.config/cmux/automations.json" "$HOME/.cmuxterm/automations.json"
  fi
fi

# WezTerm
export WEZTERM_CONFIG_FILE="$HOME/dotfiles/.config/WezTerm/wezterm.lua"
export WEZTERM_CONFIG_DIR="$HOME/dotfiles/.config/WezTerm"

# INFO: Commented out conda initialization block due to potential conflicts with another Python environment manager (like pyenv or rye).
# >>> conda initialize >>>
# !! Contents within this block are managed by 'conda init' !!
# __conda_setup="$('/opt/homebrew/Caskroom/miniforge/base/bin/conda' 'shell.zsh' 'hook' 2> /dev/null)"
# if [ $? -eq 0 ]; then
#     eval "$__conda_setup"
# else
#     if [ -f "/opt/homebrew/Caskroom/miniforge/base/etc/profile.d/conda.sh" ]; then
#         . "/opt/homebrew/Caskroom/miniforge/base/etc/profile.d/conda.sh"
#     else
#         export PATH="/opt/homebrew/Caskroom/miniforge/base/bin:$PATH"
#     fi
# fi
# unset __conda_setup
# <<< conda initialize <<<



# function() link() {
#   [ -f $HOME/$1 ] && { 
#     echo "relinking $HOME/$1" && rm $HOME/$1
#   } || {
#     echo "linking $HOME/$1"
#   }
#   ln -sf $SCRIPT_DIR/$1 $HOME/$1
# }
#
# link dotfiles/.config/wezterm/.wezterm.lua

# export PATH="$HOME/.jenv/bin:$PATH"
# eval "$(jenv init -)"

#THIS MUST BE AT THE END OF THE FILE FOR SDKMAN TO WORK!!!
export SDKMAN_DIR="$HOME/.sdkman"
[[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"

# Added by Windsurf
export PATH="$HOME/.codeium/windsurf/bin:$PATH"

if [[ $OSTYPE == darwin* ]]; then
  # Restore user bin precedence after language tools have prepended their paths.
  path=(
    "$HOME/.local/bin" "$HOME/.local/share/u-agents/bin"
    "${(@)path:#("$HOME/.local/bin"|"$HOME/.local/share/u-agents/bin")}"
  )
fi

# tmux window cleanup command
if [ -f "$HOME/dotfiles/tmux-prune-windows.sh" ]; then
    mkdir -p "$HOME/.local/bin"
    if [ -L "$HOME/.local/bin/tmux-prune-windows" ] || [ ! -e "$HOME/.local/bin/tmux-prune-windows" ]; then
        ln -sfn "$HOME/dotfiles/tmux-prune-windows.sh" "$HOME/.local/bin/tmux-prune-windows"
    fi
fi

# OpenRouter Grok image generation command
if [ -f "$HOME/dotfiles/grok-image.sh" ]; then
    mkdir -p "$HOME/.local/bin"
    if [ -L "$HOME/.local/bin/grok-image" ] || [ ! -e "$HOME/.local/bin/grok-image" ]; then
        ln -sfn "$HOME/dotfiles/grok-image.sh" "$HOME/.local/bin/grok-image"
    fi
fi

if [[ $OSTYPE == darwin* ]]; then
  # Herdr desktop session agents use launchd.
  if [[ -f ~/dotfiles/.config/herdr/local.herdr-hc-bridge.plist ]]; then
    mkdir -p ~/.local/bin ~/Library/LaunchAgents
    if [[ ! -x ~/.local/bin/herdr-hc-bridge ]] && (( $+commands[go] )); then
      (cd ~/dotfiles/herdr-hc-bridge && go build -o ~/.local/bin/herdr-hc-bridge .)
    fi
    ln -sfn "$HOME/dotfiles/.config/herdr/local.herdr-hc-bridge.plist" "$HOME/Library/LaunchAgents/local.herdr-hc-bridge.plist"
  fi
  export PATH="$dotfiles_homebrew_prefix/opt/mysql-client/bin:$PATH"
fi
unset dotfiles_homebrew_prefix

# Added by Antigravity
export PATH="$HOME/.antigravity/antigravity/bin:$PATH"

# sentry
fpath=("$HOME/.local/share/zsh/site-functions" $fpath)

if [[ -r ~/.zshrc.local ]]; then
  source ~/.zshrc.local
fi
