# Linux Setup

Ansible setup for Ubuntu/Linux servers.

## Files

- `playbook.yml`: committed server setup tasks
- `mise.toml`: global mise config for the dev user (`~/.config/mise/config.toml`)

## Layout

- apt: system packages and services (git, docker.io, build-essential, ...)
- mise: developer tools and runtimes (node, go, gh, jq, ripgrep, fd, rtk, codex)
- official installers: self-updating agent CLIs (Claude Code, Antigravity CLI) in `~/.local/bin`

User-level tools are installed for `dev_user` (default `agent`), not root. That user is added to the `docker` group. mise is activated in `~/.bashrc` for interactive shells, and its shims are put on PATH in `~/.profile` for login shells.

## Usage

SSH into the Linux server and run the playbook there:

```sh
ssh s
cd ~/dotfiles
apt update
apt install -y ansible
ansible-playbook -i 'localhost,' -c local linux/playbook.yml
```

The trailing comma in `localhost,` tells Ansible that this is an inline host list, not a file path. Override the user with `-e dev_user=<name>`.

After changing `mise.toml`, rerun the playbook or copy it to `~/.config/mise/config.toml` and run `mise install`.

Claude Code MCP servers are registered at user scope from `claude_mcp_servers` in `playbook.yml`; a server that is already registered is left alone, so remove it with `claude mcp remove <name>` before rerunning to change its definition. Log in to each one with `/mcp` on the server.

Claude Code, Codex and Antigravity authentication are intentionally manual/private. Put API keys in `~/.openai_key.zsh` or use each CLI's login flow on the server.
