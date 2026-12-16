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
        for utility in mkdir ln rm readlink mv awk sh; do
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
local_claude_settings=$FIXTURE_CLAUDE_SETTINGS
umask 022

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

if [[ $scenario == local ]]; then
    for file in .zshrc .tmux.conf .codex/AGENTS.md .claude/CLAUDE.md .gemini/GEMINI.md; do
        expect_file "$HOME/$file" "local $file"
    done
    for dir in .config/nvim .claude/agents .claude/skills .agents/skills .gemini/skills; do
        [[ -d $HOME/$dir && ! -L $HOME/$dir ]] || fail "expected local directory $dir"
        expect_file "$HOME/$dir/local" "local $dir"
    done
    expect_link ~/.claude/hooks "$HOME/local-hooks"
    [[ $(sh ~/.claude/hooks/local-policy.sh) == 'local policy hook' ]] ||
        fail 'the active Claude policy hook did not run'
else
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
fi

backups=(~/.(claude|codex|gemini)/*backup*(N) ~/.*backup*(N))
(( ${#backups} == 0 )) || fail 'startup created a persistent settings backup'

case $OSTYPE in
    linux*)
        [[ $XDG_CONFIG_HOME == "$HOME/.config" ]] || fail 'unexpected Linux XDG_CONFIG_HOME'
        [[ ! -e ~/Library && ! -L ~/.hammerspoon && -z ${galiases[PB]} ]] ||
            fail 'macOS configuration leaked onto Linux'
        [[ $PATH != */opt/homebrew* && $PATH != *"$HOMEBREW_PREFIX"* ]] ||
            fail 'Homebrew PATH leaked onto Linux'
        expect_alias ls 'ls --color=auto'

        case $scenario in
            legacy)
                expect_link ~/.config "$checkout/.config"
                expect_file ~/.config/mise/config.toml 'legacy mise'
                [[ $activation_mise_config == 'legacy mise' ]] || fail 'mise missed the legacy config'
                ;;
            linked)
                expect_link ~/.config "$HOME/server-config"
                expect_file ~/.config/mise/config.toml 'server mise'
                [[ $activation_mise_config == 'server mise' ]] || fail 'mise missed the linked config'
                [[ ! -e ~/.config/nvim && ! -L ~/.config/nvim &&
                   ! -e ~/.config/git && ! -L ~/.config/git ]] || fail 'startup wrote through the config link'
                ;;
            local)
                [[ -d ~/.config && ! -L ~/.config ]] || fail 'Linux replaced the local config directory'
                expect_file ~/.config/mise/config.toml 'local mise'
                [[ $activation_mise_config == 'local mise' ]] || fail 'mise missed the local config'
                expect_file ~/.config/git/local 'local .config/git'
                [[ ! -L ~/.config/git ]] || fail 'Linux replaced the local git directory'
                ;;
            mise)
                [[ -d ~/.config && ! -L ~/.config ]] || fail 'Linux replaced the local config directory'
                expect_file ~/.config/mise/config.toml 'local mise'
                [[ $activation_mise_config == 'local mise' ]] || fail 'mise missed the local config'
                expect_link ~/.config/nvim "$checkout/.config/nvim"
                expect_link ~/.config/git "$checkout/.config/git"
                ;;
            *)
                [[ -d ~/.config && ! -L ~/.config ]] || fail 'Linux must use a real .config directory'
                expect_link ~/.config/nvim "$checkout/.config/nvim"
                expect_link ~/.config/git "$checkout/.config/git"
                ;;
        esac

        if [[ $scenario == local ]]; then
            expect_file ~/.claude/settings.json "$local_claude_settings"
            expect_file ~/.codex/config.toml 'local codex'
            expect_file ~/.gemini/settings.json 'local gemini'
        else
            expect_link ~/.claude/settings.json "$checkout/linux/claude-settings.json"
            [[ ! -e ~/.codex/config.toml && ! -L ~/.codex/config.toml &&
               ! -e ~/.gemini/settings.json && ! -L ~/.gemini/settings.json ]] ||
                fail 'Linux inherited macOS CLI settings'
        fi
        if [[ $scenario == relink ]]; then
            expect_file ~/server-claude-policy.json "$local_claude_settings"
        fi
        ;;
    darwin*)
        [[ $(bin-precedence-test) == local ]] ||
            fail 'Cargo or Homebrew took precedence over the macOS user executable'
        expect_alias ls 'ls -GF'
        [[ ${galiases[PB]} == '| pbcopy' ]] || fail 'missing pbcopy global alias'
        if [[ $scenario == local ]]; then
            [[ -d ~/.config && ! -L ~/.config ]] || fail 'macOS replaced the local config directory'
            expect_file ~/.claude/settings.json "$local_claude_settings"
            expect_file ~/.codex/config.toml 'local codex'
            expect_file ~/.gemini/settings.json 'local gemini'
        else
            expect_link ~/.config "$checkout/.config"
            [[ -d ~/.config/nvim ]] || fail 'macOS .config link did not expose nvim'
            expect_link ~/.codex/config.toml "$checkout/codex/config.toml"
            expect_link ~/.gemini/settings.json "$checkout/gemini/settings.json"
            expect_link ~/.claude/settings.json "$checkout/macos/claude-settings.json"
        fi
        expect_link ~/.hammerspoon "$checkout/.hammerspoon"
        expect_link "$HOME/Library/Application Support/bottom/bottom.toml" "$checkout/.config/bottom/bottom.toml"
        expect_link ~/Library/LaunchAgents/local.herdr-hc-bridge.plist "$checkout/.config/herdr/local.herdr-hc-bridge.plist"
        ;;
esac

ZSH

run_case() {
    local os=$1 scenario=$2 home=$scratch/$1-$2
    local checkout=$home/dotfiles stderr=$home/stderr
    local local_claude_settings='{"model":"sonnet","permissions":{"deny":["Bash(*)"]},"sandbox":{"enabled":true},"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"sh ~/.claude/hooks/local-policy.sh"}]}]}}'

    mkdir -p "$home/.znap" "$home/.local/bin" "$home/.local/share/u-agents/bin" \
        "$home/.codex" "$home/.claude" "$home/.gemini" "$home/homebrew" \
        "$checkout"/{.config/{nvim,git,bottom,herdr},.hammerspoon,.claude,agents,claude/agents,codex,gemini,hooks,linux,macos,skills}
    cp "$repo/.zshrc" "$repo/.tmux.conf" "$checkout/"
    cp "$repo/linux/claude-settings.json" "$checkout/linux/"
    cp "$repo/macos/claude-settings.json" "$checkout/macos/"
    touch "$checkout"/{.config/bottom/bottom.toml,.config/herdr/local.herdr-hc-bridge.plist,agents/AGENTS.md,codex/config.toml,gemini/settings.json}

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
            printf '%s\n' "$local_claude_settings" > "$home/.claude/settings.json"
            for file in .zshrc .tmux.conf .codex/AGENTS.md .claude/CLAUDE.md .gemini/GEMINI.md; do
                printf 'local %s\n' "$file" > "$home/$file"
            done
            for dir in .config/nvim .config/git .claude/agents .claude/skills .agents/skills .gemini/skills; do
                mkdir -p "$home/$dir"
                printf 'local %s\n' "$dir" > "$home/$dir/local"
            done
            mkdir "$home/local-hooks"
            printf '#!/bin/sh\nprintf "local policy hook\\n"\n' > "$home/local-hooks/local-policy.sh"
            ln -s "$home/local-hooks" "$home/.claude/hooks"
            ;;
        mise)
            mkdir -p "$home/.config/mise"
            printf 'local mise\n' > "$home/.config/mise/config.toml"
            ;;
        legacy)
            mkdir -p "$checkout/.config/mise"
            printf 'legacy mise\n' > "$checkout/.config/mise/config.toml"
            ln -s "$checkout/.config" "$home/.config"
            ln -s "$checkout/.claude/settings.json" "$home/.claude/settings.json"
            ln -s "$checkout/codex/config.toml" "$home/.codex/config.toml"
            ln -s "$checkout/gemini/settings.json" "$home/.gemini/settings.json"
            ;;
        linked)
            mkdir -p "$home/server-config/mise"
            printf 'server mise\n' > "$home/server-config/mise/config.toml"
            ln -s "$home/server-config" "$home/.config"
            ;;
        relink)
            mkdir -p "$home/stale-dir" "$home/.agents"
            for link in .zshrc .tmux.conf .codex/AGENTS.md .claude/CLAUDE.md .gemini/GEMINI.md \
                .claude/agents .claude/skills .agents/skills .gemini/skills; do
                ln -s "$home/stale-dir" "$home/$link"
            done
            ln -s "$home/missing-hooks" "$home/.claude/hooks"
            if [[ $os == linux* ]]; then
                mkdir "$home/.config"
                ln -s "$home/stale-dir" "$home/.config/git"
                ln -s "$home/stale-dir" "$home/.config/nvim"
                printf '%s\n' "$local_claude_settings" > "$home/server-claude-policy.json"
                ln -s "$home/server-claude-policy.json" "$home/.claude/settings.json"
            else
                ln -s "$home/stale-dir" "$home/.config"
                for link in .claude/settings.json .codex/config.toml .gemini/settings.json; do
                    ln -s "$home/stale-settings" "$home/$link"
                done
            fi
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
            FIXTURE_CLAUDE_SETTINGS="$local_claude_settings" \
            "$zsh" -dfi "$scratch/check.zsh" "$os" "$scenario" "$system_path"
    ) 2>"$stderr" || [[ -s $stderr ]]; then
        cat "$stderr" >&2
        return 1
    fi
    printf 'PASS %s (%s, exit 0, empty stderr)\n' "$os" "$scenario"
}

run_case linux-gnu fresh
run_case linux-gnu local
run_case linux-gnu mise
run_case linux-gnu legacy
run_case linux-gnu linked
run_case linux-gnu relink
run_case darwin fresh
run_case darwin local
run_case darwin relink
