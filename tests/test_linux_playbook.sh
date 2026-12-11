#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 - <<'PY'
import json
import os
import shlex
import shutil
import subprocess
import tempfile
import tomllib
from pathlib import Path

playbook = Path("linux/playbook.yml")
try:
    import yaml
except ModuleNotFoundError:
    plays = json.loads(subprocess.check_output(
        ["ruby", "-ryaml", "-rjson", "-e", "puts JSON.generate(YAML.safe_load(File.read(ARGV[0])))",
         str(playbook)],
        text=True,
    ))
else:
    plays = yaml.safe_load(playbook.read_text())

play, = plays
apt, root, user, development = play["tasks"]
assert play["become"] is True
assert play["vars"]["dev_user"] == "agent"
assert play["vars"]["workspace_repos"] == [{"repo": "uuta/uuter", "name": "uuter", "branch": "main"}]
assert apt["ansible.builtin.apt"]["name"] == "{{ base_packages }}"
assert set(play["vars"]["base_packages"]) == {
    "build-essential", "curl", "docker.io", "fzf", "git", "neovim", "tmux", "unzip", "zsh",
}
assert root["ansible.builtin.user"] == {"name": "root", "shell": "/usr/bin/zsh"}
assert user["ansible.builtin.user"] == {
    "name": "{{ dev_user }}", "shell": "/usr/bin/zsh", "groups": "docker", "append": True,
}
assert development["become_user"] == "{{ dev_user }}"
assert development["environment"]["HOME"] == "{{ dev_home }}"
assert "{{ dev_home }}/.local/share/mise/shims" in development["environment"]["PATH"]
tools, *bootstrap = development["block"]
assert {cli["name"]: (cli["url"], cli["shell"]) for cli in tools["vars"]["dev_clis"]} == {
    "Claude Code": ("https://claude.ai/install.sh", "bash"),
    "Antigravity CLI": ("https://antigravity.google/cli/install.sh", "bash"),
    "mise": ("https://mise.run", "sh"),
}
tasks = {task["name"]: task for task in bootstrap}
link = tasks["Link the dotfiles zsh configuration"]["ansible.builtin.file"]
seed = tasks["Seed the portable Codex config"]["ansible.builtin.copy"]
prompts = tasks["Sync Claude and Codex prompts"]
auth = tasks["Check GitHub CLI authentication"]
hint = tasks["Explain how to enable GitHub workspace sync"]["ansible.builtin.debug"]["msg"]
clone = tasks["Clone missing application checkouts"]
fetch = tasks["Fetch existing application checkouts"]
assert link == {"src": "{{ dotfiles_dir }}/.zshrc", "path": "{{ dev_home }}/.zshrc",
                "state": "link", "force": True}
assert seed["force"] is False and seed["dest"] == "{{ dev_home }}/.codex/config.toml"
assert prompts["when"] == "prompts_script.stat.exists"
assert prompts["changed_when"] == "'Linked:' in prompts_sync.stdout"
assert auth["failed_when"] is False and "gh auth login && gh auth setup-git" in hint
assert clone["when"] == "not item.stat.exists" and fetch["when"] == "item.stat.exists"
assert fetch["ansible.builtin.command"]["argv"] == [
    "git", "-C", "{{ dev_home }}/{{ item.item.name }}/{{ item.item.branch }}", "fetch", "--prune", "origin",
]
assert tomllib.loads(Path("linux/mise.toml").read_text())["tools"] == {
    "node": "22", **dict.fromkeys(("go", "gh", "jq", "ripgrep", "fd", "rtk", "npm:@openai/codex"), "latest"),
}
config = Path("linux/codex-config.toml")
assert tomllib.loads(config.read_text())["sandbox_workspace_write"]["network_access"] is True
assert all(not any(fragment in path.read_text() for fragment in ("/Users/yutaaoki", "/Applications"))
           for path in Path("linux").glob("*") if path.is_file())
print("YAML, TOML, and provisioning task checks passed", flush=True)

with tempfile.TemporaryDirectory(prefix="linux-playbook-") as directory:
    fixture = Path(directory).resolve()
    home = fixture / "home"
    dotfiles = home / "dotfiles"
    shim = home / ".local/share/mise/shims/gh"
    shim.parent.mkdir(parents=True)
    shim.write_text('#!/bin/sh\n[ "$*" = "auth status --hostname github.com" ] && test -f "$HOME/authenticated"\n')
    shim.chmod(0o755)
    (dotfiles / "prompts/nested").mkdir(parents=True)
    prompt = dotfiles / "prompts/nested/demo.md"
    prompt.write_text("Fixture prompt\n")
    (dotfiles / ".zshrc").touch()
    (home / ".zshrc").write_text("# old configuration\n")
    shutil.copy2("prompts.sh", dotfiles)
    shutil.copy2(config, fixture)

    env = {
        "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"),
        "PATH": f"{shim.parent}:{os.environ['PATH']}", "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_ALLOW_PROTOCOL": "file", "GIT_TERMINAL_PROMPT": "0",
    }

    def run(*args):
        result = subprocess.run(args, cwd=fixture, env=env, text=True, capture_output=True)
        if result.returncode:
            raise AssertionError(f"{args}: {result.stdout}{result.stderr}")
        return result.stdout

    def git(*args):
        return run("git", *args).strip()

    remote = fixture / "origin.git"
    git("init", "--bare", "--initial-branch=main", remote)
    git("init", "--initial-branch=release", "source")
    git("config", "--global", "user.name", "Fixture")
    git("config", "--global", "user.email", "fixture@example.invalid")
    git("config", "--global", f"url.{remote}.insteadOf", "https://github.com/uuta/uuter.git")
    source_file = fixture / "source/file.txt"
    source_file.write_text("initial\n")
    git("-C", "source", "add", "file.txt")
    git("-C", "source", "commit", "-m", "Initial")
    git("-C", "source", "push", remote, "release", "release:main", "release:stale")

    repos = [
        {"url": str(remote), "name": "application", "branch": "release"},
        *play["vars"]["workspace_repos"],
    ]
    checkout = home / "application/release"
    codex = home / ".codex/config.toml"
    ansible = shutil.which("ansible-playbook")
    if ansible:
        # Keep the real user bootstrap/workspace tasks. Remove the system and installer tasks.
        play["tasks"] = [development]
        play["become"] = False
        development["block"] = bootstrap
        play["vars"].update(dev_home=str(home), workspace_repos=repos)
        (fixture / "fixture.yml").write_text(json.dumps(plays))
        (fixture / "ansible.cfg").write_text("[defaults]\n")
        env["ANSIBLE_CONFIG"] = str(fixture / "ansible.cfg")

    def provision():
        if ansible:
            return run(ansible, "-i", "localhost,", "-c", "local", "fixture.yml")

        # Offline fallback with the real command arguments and force-false copy semantics.
        if not (home / ".zshrc").is_symlink():
            (home / ".zshrc").unlink()
            (home / ".zshrc").symlink_to(dotfiles / ".zshrc")
        codex.parent.mkdir(exist_ok=True)
        if seed["force"] or not codex.exists():
            shutil.copyfile(fixture / seed["src"], codex)
        prompt_argv = prompts["ansible.builtin.command"]["argv"]
        output = run(*(arg.replace("{{ dotfiles_dir }}", str(dotfiles)) for arg in prompt_argv))
        gh_status = subprocess.run(shlex.split(auth["ansible.builtin.command"]), cwd=fixture, env=env)
        for repo in repos:
            project = home / repo["name"]
            (project / ".worktrees").mkdir(parents=True, exist_ok=True)
            if "url" not in repo and gh_status.returncode:
                output += hint
                continue
            target = project / repo["branch"]
            task = fetch if (target / ".git").exists() else clone
            argv = [
                arg.replace("{{ dev_home }}/{{ item.item.name }}/{{ item.item.branch }}", str(target))
                .replace("{{ item.item.branch }}", repo["branch"])
                for arg in task["ansible.builtin.command"]["argv"]
            ]
            url_expression = "{{ item.item.url if item.item.url is defined else 'https://github.com/' ~ item.item.repo ~ '.git' }}"
            if url_expression in argv:
                argv[argv.index(url_expression)] = repo.get("url") or f"https://github.com/{repo['repo']}.git"
            run(*argv)
        return output

    first_run = provision()
    assert "gh auth login && gh auth setup-git" in first_run
    assert (home / "uuter/.worktrees").is_dir() and not (home / "uuter/main").exists()
    assert (home / "application/.worktrees").is_dir()
    assert git("-C", checkout, "branch", "--show-current") == "release"
    assert git("-C", checkout, "rev-parse", "origin/stale")
    assert (home / ".zshrc").readlink() == dotfiles / ".zshrc"
    assert (home / ".claude/commands/nested/demo.md").readlink() == prompt
    assert (home / ".codex/prompts/nested_demo.md").readlink() == prompt
    assert not codex.is_symlink() and codex.read_bytes() == config.read_bytes()
    if ansible:
        assert "TASK [Sync Claude and Codex prompts]" in first_run
        assert "changed: [localhost]" in first_run.split("TASK [Sync Claude and Codex prompts]")[1].split("TASK [")[0]

    original_head = git("-C", checkout, "rev-parse", "HEAD")
    (checkout / "file.txt").write_text("uncommitted edit\n")
    trust = codex.read_text() + f'\n[projects."{checkout}"]\ntrust_level = "trusted"\n'
    codex.write_text(trust)
    source_file.write_text("upstream change\n")
    git("-C", "source", "commit", "-am", "Update")
    git("-C", "source", "push", remote, "release", ":stale")
    (home / "authenticated").touch()

    second_run = provision()
    assert "gh auth login && gh auth setup-git" not in second_run
    assert git("-C", home / "uuter/main", "branch", "--show-current") == "main"
    assert git("-C", checkout, "rev-parse", "HEAD") == original_head
    assert git("-C", checkout, "rev-parse", "origin/release") == git("-C", "source", "rev-parse", "HEAD")
    assert not git("-C", checkout, "branch", "-r", "--list", "origin/stale")
    assert (checkout / "file.txt").read_text() == "uncommitted edit\n"
    assert not codex.is_symlink() and codex.read_text() == trust
    if ansible:
        assert "ok: [localhost]" in second_run.split("TASK [Sync Claude and Codex prompts]")[1].split("TASK [")[0]
    else:
        assert "Linked:" not in second_run
    print(f"Offline fixture passed ({'Ansible' if ansible else 'contract simulation'})")
PY
