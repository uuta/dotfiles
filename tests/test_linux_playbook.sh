#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 - <<'PY'
import json
import os
import re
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
check_clis, install_clis, inspect_legacy, unlink_legacy, *_ = tools["block"]
assert check_clis["name"] == "Check development CLI versions"
assert install_clis["name"] == "Install missing development CLIs"
legacy_links = development["vars"]["legacy_config_links"]
assert inspect_legacy["loop"] == "{{ legacy_config_links }}"
assert inspect_legacy["ansible.builtin.stat"]["follow"] is False
assert unlink_legacy["when"] == "item.stat.lnk_target | default('') == item.item.target"
assert unlink_legacy["ansible.builtin.file"]["state"] == "absent"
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
reject_urls = tasks["Reject inline credentials in clone URLs"]
assert "Git credential helper" in reject_urls["ansible.builtin.fail"]["msg"]
assert reject_urls["when"].startswith("missing_workspace_checkouts | ")
url_pattern = reject_urls["when"].split("select('match', '")[1].split("')")[0]
clone = tasks["Clone missing application checkouts"]
fetch = tasks["Fetch existing application checkouts"]
for workspace_task in (tasks["Create application worktree directories"],
                       tasks["Check for existing application checkouts"], clone, fetch):
    assert workspace_task["no_log"] is True
assert link == {"src": "{{ dotfiles_dir }}/.zshrc", "path": "{{ dev_home }}/.zshrc",
                "state": "link", "force": True}
assert seed["force"] is False and seed["dest"] == "{{ dev_home }}/.codex/config.toml"
assert prompts["when"] == "prompts_script.stat.exists"
assert prompts["changed_when"] == "'Linked:' in prompts_sync.stdout"
assert auth["failed_when"] is False and "gh auth login && gh auth setup-git" in hint
assert bootstrap.index(tasks["Create application worktree directories"]) < bootstrap.index(reject_urls)
assert bootstrap.index(fetch) < bootstrap.index(reject_urls) < bootstrap.index(clone)
assert development["vars"]["missing_workspace_checkouts"] == (
    "{{ workspace_checkouts.results | rejectattr('stat.exists') | list }}"
)
assert clone["loop"] == "{{ missing_workspace_checkouts }}" and fetch["when"] == "item.stat.exists"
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
    local_bin = home / ".local/bin"
    local_bin.mkdir(parents=True)
    shim = home / ".local/share/mise/shims/gh"
    shim.parent.mkdir(parents=True)

    def executable(path, body):
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    executable(shim, '[ "$*" = "auth status --hostname github.com" ] && test -f "$HOME/authenticated"')
    executable(local_bin / "agy", 'test "$1" = --version')
    executable(local_bin / "mise", 'test "$1" = --version || { test "$1" = install && test -f "$HOME/.config/mise/config.toml"; }')
    executable(local_bin / "curl", 'echo "fixture installer download failed" >&2\nexit 42')
    real_git = shlex.quote(shutil.which("git"))
    git_argv = home / "git-argv"
    executable(local_bin / "git", f'printf "%s\\n" "$@" >> "$HOME/git-argv"\nexec {real_git} "$@"')
    (dotfiles / "prompts/nested").mkdir(parents=True)
    prompt = dotfiles / "prompts/nested/demo.md"
    prompt.write_text("Fixture prompt\n")
    (dotfiles / ".zshrc").touch()
    (home / ".zshrc").write_text("# old configuration\n")
    legacy_mise = dotfiles / ".config/mise/config.toml"
    legacy_codex = dotfiles / "codex/config.toml"
    legacy_mise.parent.mkdir(parents=True)
    legacy_codex.parent.mkdir()
    legacy_mise.write_text("# legacy mise config\n")
    legacy_codex.write_text("# legacy Codex config\n")
    (home / ".config").symlink_to(dotfiles / ".config")
    codex = home / ".codex/config.toml"
    codex.parent.mkdir()
    codex.symlink_to(legacy_codex)
    local_mise = home / ".config/mise/config.toml"
    shutil.copy2("prompts.sh", dotfiles)
    shutil.copy2(config, fixture)
    shutil.copy2("linux/mise.toml", fixture)

    env = {
        "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"),
        "PATH": f"{local_bin}:{shim.parent}:{os.environ['PATH']}", "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_ALLOW_PROTOCOL": "file", "GIT_TERMINAL_PROMPT": "0",
    }

    def capture(*args):
        return subprocess.run(args, cwd=fixture, env=env, text=True, capture_output=True)

    def run(*args):
        result = capture(*args)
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
    dummy_credential = "fixture-credential-never-log"
    custom_url = "https://example.invalid/repository.git"
    credential_url = f"https://fixture:{dummy_credential}@example.invalid/repository.git"
    ftps_credential_url = f"ftps://fixture:{dummy_credential}@example.invalid/repository.git"
    for invalid_url in (credential_url, ftps_credential_url,
                        f"https://{dummy_credential}@example.invalid/repository.git",
                        f"ftps::{ftps_credential_url}",
                        f"https::{credential_url}", f"{custom_url}?token={dummy_credential}"):
        assert re.match(url_pattern, invalid_url)
    assert not re.match(url_pattern, custom_url)
    assert not re.match(url_pattern, "git@example.invalid:repository.git")
    for url in ("https://github.com/uuta/uuter.git", custom_url):
        git("config", "--global", "--add", f"url.{remote}.insteadOf", url)
    source_file = fixture / "source/file.txt"
    source_file.write_text("initial\n")
    git("-C", "source", "add", "file.txt")
    git("-C", "source", "commit", "-m", "Initial")
    git("-C", "source", "push", remote, "release", "release:main", "release:stale")

    repos = [
        {"url": custom_url, "name": "application", "branch": "release"},
        *play["vars"]["workspace_repos"],
    ]
    checkout = home / "application/release"
    ansible = shutil.which("ansible-playbook")
    if ansible:
        # Keep every user task and exercise installer failure without making a network request.
        play["tasks"] = [development]
        play["become"] = False
        play["vars"]["dev_home"] = str(home)
        (fixture / "ansible.cfg").write_text("[defaults]\n")
        env["ANSIBLE_CONFIG"] = str(fixture / "ansible.cfg")

    def run_playbook(workspaces):
        play["vars"]["workspace_repos"] = workspaces
        (fixture / "fixture.yml").write_text(json.dumps(plays))
        result = capture(ansible, "-i", "localhost,", "-c", "local", "-v", "fixture.yml")
        output = result.stdout + result.stderr
        assert dummy_credential not in output, "Ansible exposed the dummy URL credential"
        return result.returncode, output

    def provision():
        if ansible:
            status, output = run_playbook(repos)
            assert status == 0, output
            return output

        # Offline fallback with the real command arguments and force-false copy semantics.
        for link_spec in legacy_links:
            path = Path(link_spec["path"].replace("{{ dev_home }}", str(home)))
            target = link_spec["target"].replace("{{ dotfiles_dir }}", str(dotfiles))
            if path.is_symlink() and str(path.readlink()) == target:
                path.unlink()
        local_mise.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(fixture / "mise.toml", local_mise)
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

    if ansible:
        status, output = run_playbook(repos)
        assert status != 0 and "fixture installer download failed" in output
        assert (home / ".config").readlink() == dotfiles / ".config"
        assert local_mise.read_text() == "# legacy mise config\n"
        assert codex.readlink() == legacy_codex
        mcp_log = home / "claude-mcp"
        mcp_commands = ["mcp add --scope user " + " ".join(server["add_args"])
                        for server in play["vars"]["claude_mcp_servers"]]
        mcp_log.write_text(mcp_commands[0] + "\n")
        executable(local_bin / "claude", r"""
case "$1 $2" in
    '--version ') exit 0 ;;
    'mcp get') grep -Fq " $3 " "$HOME/claude-mcp" ;;
    'mcp add') printf '%s\n' "$*" >> "$HOME/claude-mcp" ;;
    *) exit 1 ;;
esac
""".strip())

    first_run = provision()
    assert "gh auth login && gh auth setup-git" in first_run
    assert (home / "uuter/.worktrees").is_dir() and not (home / "uuter/main").exists()
    assert (home / "application/.worktrees").is_dir()
    assert git("-C", checkout, "branch", "--show-current") == "release"
    assert git("-C", checkout, "config", "--local", "--get", "remote.origin.url") == custom_url
    assert git("-C", checkout, "rev-parse", "origin/stale")
    assert (home / ".zshrc").readlink() == dotfiles / ".zshrc"
    assert (home / ".claude/commands/nested/demo.md").readlink() == prompt
    assert (home / ".codex/prompts/nested_demo.md").readlink() == prompt
    assert not codex.is_symlink() and codex.read_bytes() == config.read_bytes()
    assert not (home / ".config").is_symlink() and local_mise.read_bytes() == Path("linux/mise.toml").read_bytes()
    assert legacy_mise.read_text() == "# legacy mise config\n"
    assert legacy_codex.read_text() == "# legacy Codex config\n"
    if ansible:
        assert "TASK [Sync Claude and Codex prompts]" in first_run
        assert "changed: [localhost]" in first_run.split("TASK [Sync Claude and Codex prompts]")[1].split("TASK [")[0]
        assert mcp_log.read_text().splitlines() == mcp_commands

    original_head = git("-C", checkout, "rev-parse", "HEAD")
    (checkout / "file.txt").write_text("uncommitted edit\n")
    trust = codex.read_text() + f'\n[projects."{checkout}"]\ntrust_level = "trusted"\n'
    codex.write_text(trust)
    source_file.write_text("upstream change\n")
    git("-C", "source", "commit", "-am", "Update")
    git("-C", "source", "push", remote, "release", ":stale")
    (home / "authenticated").touch()
    application_worktrees = home / "application/.worktrees"
    application_worktrees.rmdir()
    unused_url = custom_url + "?unused=1#fragment"
    assert re.match(url_pattern, unused_url)
    repos[0]["url"] = unused_url

    second_run = provision()
    assert "gh auth login && gh auth setup-git" not in second_run
    assert application_worktrees.is_dir()
    assert unused_url not in git_argv.read_text()
    assert git("-C", checkout, "config", "--local", "--get", "remote.origin.url") == custom_url
    assert git("-C", home / "uuter/main", "branch", "--show-current") == "main"
    assert git("-C", checkout, "rev-parse", "HEAD") == original_head
    assert git("-C", checkout, "rev-parse", "origin/release") == git("-C", "source", "rev-parse", "HEAD")
    assert not git("-C", checkout, "branch", "-r", "--list", "origin/stale")
    assert (checkout / "file.txt").read_text() == "uncommitted edit\n"
    assert not codex.is_symlink() and codex.read_text() == trust
    if ansible:
        assert "ok: [localhost]" in second_run.split("TASK [Sync Claude and Codex prompts]")[1].split("TASK [")[0]
        assert mcp_log.read_text().splitlines() == mcp_commands
        for scheme, url in (("https", credential_url), ("ftps", ftps_credential_url)):
            before_rejection = git_argv.read_text()
            name = f"rejected-{scheme}"
            status, output = run_playbook([{"url": url, "name": name, "branch": "main"}])
            assert status != 0 and "Configure a Git credential helper" in output
            assert git_argv.read_text() == before_rejection
            assert (home / name / ".worktrees").is_dir()
            assert not (home / name / "main").exists()
        invalid_remote = {"url": custom_url + "/missing", "name": "broken", "branch": "main"}
        status, output = run_playbook([invalid_remote])
        assert status != 0 and "failed:" in output.split("TASK [Clone missing application checkouts]")[1]

        git("-C", checkout, "remote", "set-url", "origin", fixture / "missing.git")
        new_workspace = {"url": str(remote), "name": "new-application", "branch": "release"}
        status, output = run_playbook([repos[0], new_workspace])
        assert status != 0 and "Failed to fetch origin for application." in output, output
        new_checkout = home / "new-application/release"
        assert (new_checkout / ".git").is_dir()
        assert git("-C", new_checkout, "rev-parse", "HEAD") == git("-C", "source", "rev-parse", "HEAD")
    else:
        assert "Linked:" not in second_run
    assert dummy_credential not in git_argv.read_text()
    print(f"Offline fixture passed ({'Ansible' if ansible else 'contract simulation'})")
PY
