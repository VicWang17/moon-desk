#!/usr/bin/env python3
"""Run real Moon Desk UI against two deterministic offline stdio peers. No real CLI is used."""
from pathlib import Path
import json
import shutil
import subprocess
import sys
import tempfile


def mouse(nvim,checks,root,project,env):
    import fcntl
    import os
    import pty
    import select
    import struct
    import termios
    import time

    shutil.copy2(checks/"relay_mouse.lua",root/"mouse.lua")
    args=[nvim, "-n", "-i", "NONE", "--cmd",
          'autocmd VimEnter * ++once lua vim.schedule(function() dofile(vim.env.RELAY_ROOT.."/mouse.lua") end)']
    master,slave=pty.openpty()
    fcntl.ioctl(slave,termios.TIOCSWINSZ,struct.pack("HHHH",52,170,0,0))
    p=subprocess.Popen(args,cwd=project,env=env,stdin=slave,stdout=slave,stderr=slave,start_new_session=True)
    os.close(slave)
    sent=set()
    debug=b""
    try:
        deadline=time.monotonic()+12
        while p.poll() is None and time.monotonic()<deadline:
            if select.select([master],[],[],.03)[0]:
                try:
                    debug=(debug+os.read(master,8192))[-2600:]
                except OSError:
                    break
            for key in ("click-cancel","click-confirm"):
                if key in sent or not (root/key).is_file():
                    continue
                where=(root/key).read_text().split()
                if len(where)!=2:
                    continue
                x,y=where
                os.write(master, f"\033[<0;{x};{y}M\033[<0;{x};{y}m".encode())
                sent.add(key)
        try:
            p.wait(timeout=1)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait(timeout=2)
    finally:
        os.close(master)
        if p.poll() is None:
            p.kill()
            p.wait()
    path=root/"mouse-result"
    msg=path.read_text().strip() if path.exists() else repr(debug[-1100:])
    assert p.returncode==0 and msg=="PASS mouse" and len(sent)==2,(p.returncode,sent,msg)
    wire=[json.loads(l) for l in (root/"wire.jsonl").read_text().splitlines()]
    assert [r["engine"] for r in wire if r["event"]=="prompt"]==["codex","agy"],wire
    print("PASS mouse · real Neovim PTY · cancel, confirm")


def run(end):
    checks = Path(__file__).resolve().parent
    source = checks.parent / "config"
    nvim = shutil.which("nvim")
    assert nvim, "Neovim required"
    with tempfile.TemporaryDirectory(prefix="moon-relay-ui-") as tmp:
        root = Path(tmp).resolve()
        home, bins, project = root / "home", root / "bin", root / "项目 Moon"
        for directory in [home, bins, project, root / "sessions"]:
            directory.mkdir(mode=0o700)
        # No user configuration, model credentials, network providers or bundled binaries.
        env = dict(HOME=str(home), PATH=str(bins), SHELL="/bin/sh", RELAY_ROOT=str(root),
                   TMPDIR=str(root), LC_ALL="en_US.UTF-8", TERM="xterm-256color",
                   NVIM_APPNAME="moon-desk", MOON_QUIET="1", NO_PULSE="1", RELAY_END=end)
        for key in ("CONFIG_HOME", "CACHE_HOME", "DATA_HOME", "STATE_HOME", "RUNTIME_DIR",
                    "CONFIG_DIRS", "DATA_DIRS"):
            target = home / key.lower()
            target.mkdir(mode=0o700)
            env["XDG_" + key]=str(target)
        config=Path(env["XDG_CONFIG_HOME"]) / env["NVIM_APPNAME"]
        config.mkdir()
        shutil.copy2(source/"init.lua",config)
        shutil.copytree(source/"lua",config/"lua")
        shutil.copy2(checks/"relay_ui.lua",root/"drive.lua")
        for name in ("agy", "codex"):
            path=bins/name
            path.write_text(f"#!{sys.executable}\n"+(checks/"relay_mock.py").read_text())
            path.chmod(0o700)
        (root/"wire.jsonl").touch()
        if end=="mouse":
            return mouse(nvim,checks,root,project,env)
        args=[nvim, "--headless", "-n", "-i", "NONE", "--cmd", "set columns=170 lines=52",
              "--cmd", 'autocmd VimEnter * ++once lua vim.schedule(function() '
                       'local ok,err=xpcall(function() dofile(vim.env.RELAY_ROOT.."/drive.lua") '
                       'end,debug.traceback); if not ok then print(err); vim.cmd("cq") '
                       'else vim.cmd("qa!") end end)']
        for phase in ("send","reload","verify"):
            p=subprocess.run(args,cwd=project,env=dict(env,RELAY_PHASE=phase),
                             stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                             text=True,timeout=22)
            events=[json.loads(l) for l in (root/"wire.jsonl").read_text().splitlines()]
            if p.returncode or "PASS "+phase not in p.stdout or "Error detected" in p.stdout:
                raise RuntimeError(f"Moon relay {phase} failed: {p.returncode}\n{p.stdout}\n{events[-8:]!r}")
            assert not list(project.iterdir()),"Unexpected project writes"
            assert not [r for r in events if r["event"] in ("unknown","error")],events
            prompts=[r for r in events if r["event"]=="prompt"]
            order=["codex","agy"] if end=="agy" else ["codex","agy","agy","codex"]
            if phase!="send":
                order.append("codex" if end=="agy" else "agy")
            assert [r["engine"] for r in prompts]==order,prompts
            a,b=prompts[:2]
            assert "CODEX_STARTED" in b["text"] and "帮我review" in b["text"] and "PREVIEW_EDIT_ONLY" in b["text"],b
            if end=="codex":
                c,d=prompts[2:4]
                assert c["text"]=="继续追问-Q3",c
                assert "GEMINI_FOLLOWUP" in d["text"] and "实现方案" in d["text"] and "PREVIEW_EDIT_ONLY" not in d["text"],d
                assert a["sid"]==d["sid"] and b["sid"]==c["sid"] and a["sid"]!=b["sid"]
                assert "CODEX_STARTED" not in d["text"] and "原始问题-Q1" not in d["text"]
                if phase!="send":
                    e=prompts[4]
                    assert e["sid"]==b["sid"] and "CODEX_RETURNED" in e["text"]
                    assert "GEMINI_FOLLOWUP" not in e["text"] and "原始问题-Q1" not in e["text"]
            elif phase!="send":
                e=prompts[2]
                assert e["sid"]!=a["sid"] and "CODEX_STARTED" in e["text"] and "新对话-Q5" in e["text"]
            print("PASS",phase,"·"," → ".join(order),"· real UI, offline mock peers")


if __name__=="__main__":
    if "--mouse" in sys.argv:
        run("mouse")
    else:
        run("agy")
        run("codex")
