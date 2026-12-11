# Ubuntu VPS setup

Run the playbook on the VPS. It expects the `agent` account, sudo access, and the
SSH alias `a` pointing to `agent@agents`. Use a dotfiles revision that includes
both #31 (Linux shell setup) and #32 (provisioning).

## Bootstrap

```sh
ssh a
sudo apt update
sudo apt install -y ansible git
git clone https://github.com/uuta/dotfiles.git ~/dotfiles
cd ~/dotfiles
sudo ansible-playbook -i 'localhost,' -c local linux/playbook.yml
```

If the checkout already exists, run `git -C ~/dotfiles pull --ff-only` instead of
cloning. The playbook sets zsh for root and agent, adds agent to the Docker group,
installs Claude Code and Antigravity CLI, and installs Codex and development tools
through mise. It links `~/.zshrc` to the checkout and syncs prompts with
`prompts.sh`. Keep server-local Codex settings and trust entries in
`~/.codex/config.toml`. The playbook seeds this file on first use and preserves it
on later runs. On upgrade, the playbook keeps the old dotfiles links in place
until the CLI installers finish. It then replaces the links for `~/.config`
and `~/.codex/config.toml` with local configuration.

For a different development account, pass `-e dev_user=<name>`. To apply
changes to `linux/mise.toml`, rerun the playbook. Bash activates mise from
`~/.bashrc`, and `~/.profile` adds the mise shims to the login PATH.

The playbook registers missing Claude Code MCP servers at user scope from
`claude_mcp_servers`. Log in with `/mcp` on the server. To update an existing
registration, run `claude mcp remove <name>` and rerun the playbook.

## Authenticate and sync applications

Reconnect so the new login shell and Docker group take effect. Run GitHub
authentication as agent so it uses agent's credentials and Git config.

```sh
exit
ssh a
gh auth login && gh auth setup-git
cd ~/dotfiles
sudo ansible-playbook -i 'localhost,' -c local linux/playbook.yml
```

Before GitHub authentication, the playbook creates `~/uuter/.worktrees` and skips
the GitHub clone. After authentication it clones the default branch into
`~/uuter/main`. Later runs use `git fetch --prune origin`, preserving the checked-out
branch, local commits, and working tree edits. Use each agent CLI's login flow or
configure any required keys locally, such as in `~/.openai_key.zsh`.

Check the login shell and tools after reconnecting.

```sh
echo "$SHELL"
command -v claude agy codex mise gh
alias c-d co-d ag-d cddu
git -C ~/uuter/main status --short --branch
```

## Additional workspaces

To retain uuter and add other projects, pass an extra-vars file containing the
full list. Set `branch` to the branch to check out and `name` to the project
directory name.

```yaml
workspace_repos:
  - repo: uuta/uuter
    name: uuter
    branch: main
  - repo: your-org/your-app
    name: your-app
    branch: main
```

Run `sudo ansible-playbook -i 'localhost,' -c local linux/playbook.yml -e @workspaces.yml`
with the path to that file. An entry can use an explicit `url` instead of `repo`
for a custom Git remote or local repository. Explicit URLs bypass the GitHub CLI
authentication check.

For a private HTTPS remote, use a plain URL such as
`https://git.example.com/team/app.git`. Configure your provider's Git credential
helper as `agent`, then run `git ls-remote https://git.example.com/team/app.git`
interactively to authenticate and verify access before provisioning. For new
clones, the playbook rejects HTTP(S) and FTP(S) URLs with user information, query
strings, or fragments. Existing checkouts fetch from their configured `origin`.
