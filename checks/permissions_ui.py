#!/usr/bin/env python3
"""Exercise the real Moon permission UI across restarts without either model CLI."""
from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    nvim = shutil.which("nvim")
    if not nvim:
        raise SystemExit("Requires nvim on PATH")
    source = Path(__file__).resolve().parents[1] / "config"
    with tempfile.TemporaryDirectory(prefix="moon-permission-") as tmp:
        root = Path(tmp).resolve()
        home = root / "home"
        home.mkdir()
        # Start from a clean environment. Do not inherit API keys, user plugins,
        # socket addresses or tool directories. No bundled executables are copied.
        env = dict(HOME=str(home), PATH=str(root / "empty-bin"), SHELL="/bin/sh",
                   TMPDIR=str(root), LC_ALL="en_US.UTF-8", TERM="xterm-256color",
                   NVIM_APPNAME="moon-desk", MOON_QUIET="1", NO_PULSE="1",
                   MOON_TEST_ROOT=str(root))
        (root / "empty-bin").mkdir()
        for key in ("CONFIG_HOME", "CACHE_HOME", "DATA_HOME", "STATE_HOME",
                    "RUNTIME_DIR", "CONFIG_DIRS", "DATA_DIRS"):
            directory = home / key.lower()
            directory.mkdir(mode=0o700)
            env["XDG_" + key] = str(directory)
        config = Path(env["XDG_CONFIG_HOME"]) / env["NVIM_APPNAME"]
        config.mkdir()
        shutil.copy2(source / "init.lua", config)
        shutil.copytree(source / "lua", config / "lua")
        shutil.copy2(Path(__file__).with_suffix(".lua"), root / "check.lua")
        a, b = root / "alpha" / "Moon UI", root / "beta" / "Moon UI"
        for project in (a, b):
            project.mkdir(parents=True)

        args = [nvim, "--headless", "-n", "-i", "NONE", "--cmd", "set columns=164 lines=43",
                "--cmd", 'autocmd VimEnter * ++once lua vim.schedule(function() '
                         'local ok,err=xpcall(function() dofile(vim.env.MOON_TEST_ROOT.."/check.lua") '
                         'end,debug.traceback); if not ok then print(err); vim.cmd("cq") '
                         'else vim.cmd("qa!") end end)']
        for phase, project in (("set", a), ("restore", b), ("verify", a), ("replace", b)):
            if phase == "replace":
                b.rename(b.with_name("previous"))
                b.mkdir()
            result = subprocess.run(args, cwd=project, env=dict(env, MOON_TEST_PHASE=phase),
                                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True, timeout=15)
            if (result.returncode or f"PASS {phase}" not in result.stdout
                    or "Error detected" in result.stdout):
                raise RuntimeError(f"permissions {phase} failed ({result.returncode})\n{result.stdout}")
            for path in (a, b):
                assert not list(path.iterdir()), f"unexpected write in project {path}"
            permissions = Path(env["XDG_STATE_HOME"]) / env["NVIM_APPNAME"] / "permissions"
            records = list(permissions.glob("*.json"))
            assert len(records) == 2, "expected one permissions record per project"
            assert all(item.stat().st_mode & 0o077 == 0 for item in [permissions, *records])
            print("PASS " + result.stdout.split("PASS ")[-1].strip())


if __name__ == "__main__":
    main()
