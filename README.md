# dotfiles

Personal development environment configuration for macOS and Linux.

## Getting Started

Clone this repository to `~/dotfiles` on either platform. In zsh, run
`source ~/dotfiles/.zshrc` to set up shared aliases, plugins, and symlinks.
Linux uses a real `~/.config` directory for tools such as mise and leaves any
existing `~/.config` symlink in place.

For macOS tools and initial setup:

```shell
# Initial setup (Homebrew, Rust toolchain, GitHub auth)
./bootstrap.sh

# Sync prompts to ~/.codex and ~/.claude
./prompts.sh

# Install GitHub CLI extensions
./gh/gh-bundle.sh
```

## Repository Structure

```
.config/          XDG configs (nvim, zsh, git, alacritty, ghostty, etc.)
.claude/          Local Claude project configuration
macos/            macOS-specific configuration
.hammerspoon/     macOS automation
agents/           Shared AGENTS.md for Codex, Claude, and Gemini
claude/agents/    Claude subagent definitions
codex/            Codex user configuration
gemini/           Gemini user configuration
skills/           Shared agent skills
prompts/          Prompt templates
gh/               GitHub CLI extensions
hooks/            Dev workflow hooks
docs/             Documentation
```

The `u_agents` runner is maintained in https://github.com/uuta/uuter.

## Managed Tools

**Shell**: Zsh + Znap + Powerlevel10k

**Editor**: Neovim with LSP

**Terminals**: Alacritty, Ghostty, WezTerm

**VCS**: Git, Jujutsu, GitHub CLI

**Languages**: Node.js (nvm), Python (pyenv), Go, PHP

**Dev Tools**: Docker, Terraform, pre-commit

## AI Tools Configuration

Shared configuration for Codex, Claude Code, and Gemini:

```mermaid
graph LR
    subgraph dotfiles
        P[prompts/]
        A[claude/agents/]
        S[skills/]
        H[hooks/]
        D[codex/config.toml]
        E[agents/AGENTS.md]
        C[macos/claude-settings.json]
        G[gemini/settings.json]
    end

    subgraph "~/.codex"
        CP[prompts/]
        CX[config.toml]
        CG[AGENTS.md]
    end

    subgraph "~/.claude"
        CC[commands/]
        CA[agents/]
        CS[skills/]
        CM[CLAUDE.md]
        CH[hooks/]
        CJ[settings.json]
    end

    subgraph "~/.gemini"
        GJ[settings.json]
        GM[GEMINI.md]
        GS[skills/]
    end

    P -->|prompts.sh| CP
    P -->|prompts.sh| CC
    A -->|symlink| CA
    S -->|symlink| CS
    S -->|symlink| GS
    H -->|symlink| CH
    D -->|symlink| CX
    E -->|symlink| CG
    E -->|symlink| CM
    E -->|symlink| GM
    C -->|symlink| CJ
    G -->|symlink| GJ
```

- `./prompts.sh` symlinks prompts to both `~/.codex` and `~/.claude/commands`
- On macOS, `.zshrc` links `macos/claude-settings.json` as the user Claude settings and creates or updates the Codex and Gemini settings links in the diagram. Existing regular settings files stay active.
- On Linux, `.zshrc` links `linux/claude-settings.json` when the destination is absent or already a symlink. Existing regular Claude settings files stay active, and Codex and Gemini settings stay local. Keeping macOS user settings under `macos/` prevents Claude Code from loading them as project hooks in the `~/dotfiles` checkout.
- `agents/AGENTS.md` is the global guidance shared by Codex, Claude, and Gemini (`~/.codex/AGENTS.md`, `~/.claude/CLAUDE.md`, and `~/.gemini/GEMINI.md` all link to it)
- `.zshrc` ensures the managed symlinks exist for shared config and agent tooling
