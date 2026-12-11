#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
zsh=$(command -v zsh)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

# Use a minimal PATH if optional tools are installed in the system directories.
system_path=/usr/bin
system_dirs=/usr/bin:/bin
for tool in brew gh direnv yarn eza mise; do
    if [[ -x /usr/bin/$tool || -x /bin/$tool ]]; then
        system_path=$scratch/system-bin
        system_dirs=$system_path
        mkdir -p "$system_path"
        for utility in mkdir rmdir ln rm readlink mv cp mktemp awk; do
            ln -s "$(command -v "$utility")" "$system_path/$utility"
        done
        break
    fi
done

cat > "$scratch/check.zsh" <<'ZSH'
OSTYPE=$1
scenario=$2
system_path=$3
checkout=$HOME/dotfiles

fail() {
    print -ru2 -- "$OSTYPE/$scenario: $*"
    exit 1
}

expect_link() {
    [[ -L $1 && $(readlink "$1") == "$2" ]] || fail "expected $1 -> $2"
}

expect_file() {
    [[ -f $1 && ! -L $1 && $(<$1) == "$2" ]] || fail "expected local file $1"
}

expect_alias() {
    [[ ${aliases[$1]} == "$2" ]] || fail "unexpected alias $1"
}

check_path() {
    local -a entries
    entries=(${(s.:.)1})
    local local_bin=${entries[(ie)$HOME/.local/bin]}
    local agent_bin=${entries[(ie)$HOME/.local/share/u-agents/bin]}
    local system_bin=${entries[(ie)$system_path]}
    (( local_bin < agent_bin && agent_bin < system_bin && system_bin <= ${#entries} )) ||
        fail "unexpected PATH order in $1"
}

source "$checkout/.zshrc" || fail '.zshrc returned a failure'
for tool in brew gh direnv yarn eza; do
    (( ! $+commands[$tool] )) || fail "optional tool leaked into PATH: $tool"
done
[[ -f ~/mise-activation ]] || fail 'mise did not activate'
{
    read -r activation_path
    read -r activation_config
    read -r activation_mise_config
} < ~/mise-activation
check_path "$activation_path"
check_path "$PATH"
[[ $activation_config == "$XDG_CONFIG_HOME" ]] || fail 'mise saw a different XDG_CONFIG_HOME'

expect_alias c 'claude'
expect_alias c-d 'claude --dangerously-skip-permissions'
expect_alias co 'codex'
expect_alias co-d 'codex --dangerously-bypass-approvals-and-sandbox'
expect_alias ag 'agy'
expect_alias ag-d 'agy --dangerously-skip-permissions'
expect_alias qw 'qwen'
expect_alias oc 'opencode'
expect_alias cdd 'cd ~/dotfiles'
expect_alias cddu 'cd ~/uuter/main/u_agents'
expect_alias gs 'git status'
expect_alias gd 'g_diff'
expect_alias tm-a 'tmux attach -t'

# Exercise the history widget without requiring peco or an active terminal.
history() { print -l oldest newest }
tail() {
    [[ $OSTYPE == darwin* && $* == '-r' ]] || return 1
    reverse_history_fixture
}
tac() {
    [[ $OSTYPE == linux* && $# == 0 ]] || return 1
    reverse_history_fixture
}
reverse_history_fixture() {
    local oldest newest
    read -r oldest && read -r newest && print -l "$newest" "$oldest"
}
peco() { local choice; read -r choice && print -r -- "$choice" }
zle() { [[ $* == 'reset-prompt' ]]; }
peco-history-selection
[[ $BUFFER == newest ]] || fail 'history widget did not select the newest entry'

expect_link ~/.zshrc "$checkout/.zshrc"
expect_link ~/.tmux.conf "$checkout/.tmux.conf"
expect_link ~/.codex/AGENTS.md "$checkout/agents/AGENTS.md"
expect_link ~/.claude/CLAUDE.md "$checkout/agents/AGENTS.md"
expect_link ~/.gemini/GEMINI.md "$checkout/agents/AGENTS.md"
expect_link ~/.claude/agents "$checkout/claude/agents"
expect_link ~/.claude/hooks "$checkout/hooks"
for tool in claude agents gemini; do
    expect_link "$HOME/.$tool/skills" "$checkout/skills"
done

case $OSTYPE in
    linux*)
        [[ -d ~/.config && ! -L ~/.config && $XDG_CONFIG_HOME == "$HOME/.config" ]] ||
            fail 'Linux must keep a real .config directory'
        [[ ! -e ~/Library && ! -L ~/.hammerspoon && -z ${galiases[PB]} ]] ||
            fail 'macOS configuration leaked onto Linux'
        [[ $PATH != */opt/homebrew* && $PATH != *"$HOMEBREW_PREFIX"* ]] ||
            fail 'Homebrew PATH leaked onto Linux'
        expect_alias ls 'ls --color=auto'
        expect_link ~/.config/nvim "$checkout/.config/nvim"
        expect_link ~/.config/git "$checkout/.config/git"

        if [[ $scenario == managed ]]; then
            expect_link ~/.claude/settings.json "$HOME/server-claude-policy.json"
            expect_file ~/server-claude-policy.json '{"permissions":{"deny":["Bash(*)"]},"sandbox":{"enabled":true}}'
        else
            expect_link ~/.claude/settings.json "$checkout/linux/claude-settings.json"
        fi

        if [[ $scenario == local ]]; then
            expect_file ~/.config/mise/config.toml 'local mise'
            [[ $activation_mise_config == 'local mise' ]] || fail 'mise missed the local config'
            expect_file ~/.codex/config.toml 'local codex'
            expect_file ~/.gemini/settings.json 'local gemini'
            backups=(~/.claude/settings.json.backup.*(N))
            (( ${#backups} == 1 )) || fail 'expected one backup of the local Claude settings'
            expect_file "$backups[1]" '{"model":"sonnet"}'
        else
            [[ ! -e ~/.codex/config.toml && ! -L ~/.codex/config.toml &&
               ! -e ~/.gemini/settings.json && ! -L ~/.gemini/settings.json ]] ||
                fail 'Linux inherited macOS CLI settings'
        fi
        if [[ $scenario == legacy ]]; then
            expect_file ~/.config/mise/config.toml 'legacy mise'
            expect_file "$checkout/.config/mise/config.toml" 'legacy mise'
            [[ $activation_mise_config == 'legacy mise' ]] || fail 'mise missed the migrated config'
        fi
        ;;
    darwin*)
        [[ $(bin-precedence-test) == local ]] ||
            fail 'Cargo or Homebrew took precedence over the macOS user executable'
        expect_alias ls 'ls -GF'
        [[ ${galiases[PB]} == '| pbcopy' ]] || fail 'missing pbcopy global alias'
        expect_link ~/.config "$checkout/.config"
        [[ -d ~/.config/nvim ]] || fail 'macOS .config link did not expose nvim'
        expect_link ~/.codex/config.toml "$checkout/codex/config.toml"
        expect_link ~/.gemini/settings.json "$checkout/gemini/settings.json"
        expect_link ~/.claude/settings.json "$checkout/.claude/settings.json"
        expect_link ~/.hammerspoon "$checkout/.hammerspoon"
        expect_link "$HOME/Library/Application Support/bottom/bottom.toml" "$checkout/.config/bottom/bottom.toml"
        expect_link ~/Library/LaunchAgents/local.herdr-hc-bridge.plist "$checkout/.config/herdr/local.herdr-hc-bridge.plist"
        ;;
esac
ZSH

run_case() {
    local os=$1 scenario=$2 home=$scratch/$1-$2
    local checkout=$home/dotfiles stderr=$home/stderr

    mkdir -p "$home/.znap" "$home/.local/bin" "$home/.local/share/u-agents/bin" \
        "$home/.codex" "$home/.claude" "$home/.gemini" "$home/homebrew" \
        "$checkout"/{.config/{nvim,git,bottom,herdr},.hammerspoon,.claude,agents,claude/agents,codex,gemini,hooks,linux,skills}
    cp "$repo/.zshrc" "$repo/.tmux.conf" "$checkout/"
    cp "$repo/linux/claude-settings.json" "$checkout/linux/"
    touch "$checkout"/{.claude/settings.json,.config/bottom/bottom.toml,.config/herdr/local.herdr-hc-bridge.plist,agents/AGENTS.md,codex/config.toml,gemini/settings.json}

    # Prevent plugin downloads and bridge builds. The mise stub records the
    # environment it saw before printing any activation code.
    printf 'znap() { :; }\n' > "$home/.znap/znap.zsh"
    printf '#!/bin/sh\nexit 0\n' > "$home/.local/bin/herdr-hc-bridge"
    cat > "$home/.local/bin/mise" <<'MISE'
#!/bin/sh
[ "$*" = 'activate zsh' ] || exit 1
printf '%s\n%s\n' "$PATH" "$XDG_CONFIG_HOME" > "$HOME/mise-activation"
if [ -f "$XDG_CONFIG_HOME/mise/config.toml" ]; then
    read -r mise_config < "$XDG_CONFIG_HOME/mise/config.toml"
    printf '%s\n' "$mise_config" >> "$HOME/mise-activation"
fi
MISE
    chmod +x "$home/.local/bin/"{herdr-hc-bridge,mise}

    case "$scenario" in
        local)
            mkdir -p "$home/.config/mise"
            printf 'local mise\n' > "$home/.config/mise/config.toml"
            printf 'local codex\n' > "$home/.codex/config.toml"
            printf 'local gemini\n' > "$home/.gemini/settings.json"
            printf '{"model":"sonnet"}\n' > "$home/.claude/settings.json"
            ;;
        legacy)
            mkdir -p "$checkout/.config/mise"
            printf 'legacy mise\n' > "$checkout/.config/mise/config.toml"
            ln -s "$checkout/.config" "$home/.config"
            ln -s "$checkout/.claude/settings.json" "$home/.claude/settings.json"
            ln -s "$checkout/codex/config.toml" "$home/.codex/config.toml"
            ln -s "$checkout/gemini/settings.json" "$home/.gemini/settings.json"
            ;;
        managed)
            printf '{"permissions":{"deny":["Bash(*)"]},"sandbox":{"enabled":true}}\n' > "$home/server-claude-policy.json"
            ln -s "$home/server-claude-policy.json" "$home/.claude/settings.json"
            ;;
    esac

    if [[ $os == darwin ]]; then
        mkdir -p "$home/.cargo/bin" "$home/homebrew/bin"
        printf '#!/bin/sh\nprintf "local\\n"\n' > "$home/.local/bin/bin-precedence-test"
        for bin_dir in "$home/.cargo/bin" "$home/homebrew/bin"; do
            printf '#!/bin/sh\nprintf "competing\\n"\n' > "$bin_dir/bin-precedence-test"
        done
        chmod +x "$home"/{.local,.cargo,homebrew}/bin/bin-precedence-test
    fi

    if ! (
        cd "$home"
        env -i HOME="$home" ZDOTDIR="$home" PATH="$system_dirs" HOMEBREW_PREFIX="$home/homebrew" \
            "$zsh" -dfi "$scratch/check.zsh" "$os" "$scenario" "$system_path"
    ) 2>"$stderr"; then
        cat "$stderr" >&2
        return 1
    fi
    if [[ -s $stderr ]]; then
        cat "$stderr" >&2
        return 1
    fi
    printf 'PASS %s (%s, exit 0, empty stderr)\n' "$os" "$scenario"
}

run_case linux-gnu fresh
run_case linux-gnu local
run_case linux-gnu legacy
run_case linux-gnu managed
run_case darwin fresh
