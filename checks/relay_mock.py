"""Offline JSON lines peer. Copied as 'codex' and 'agy' only in the test's isolated PATH."""
import json
import os
from pathlib import Path
import sys
import uuid

root = Path(os.environ["RELAY_ROOT"]).resolve()
engine = Path(sys.argv[0]).name
assert engine in ("codex", "agy")
assert Path(sys.argv[0]).resolve().parent == root / "bin"
assert Path.home() == root / "home"


def write(**obj):
    if engine == "agy":
        obj["jsonrpc"] = "2.0"
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def record(name, **fields):
    with (root / "wire.jsonl").open("a") as out:
        print(json.dumps(dict(engine=engine, event=name, **fields), ensure_ascii=False), file=out)


def path(sid):
    assert str(uuid.UUID(sid)) == sid
    return root / "sessions" / (engine + "-" + sid + ".json")


def read(sid):
    return json.loads(path(sid).read_text())


def save(t):
    path(t["id"]).write_text(json.dumps(t, ensure_ascii=False))


def fresh(cwd):
    sid = str(uuid.uuid4())
    t = dict(id=sid, cwd=cwd, turns=[])
    save(t)
    return t


def update(sid, speaker, text):
    for chunk in (text[:len(text)//2], text[len(text)//2:]):
        if chunk:
            write(method="session/update", params=dict(sessionId=sid,
                  update=dict(sessionUpdate=speaker + "_message_chunk", content=dict(type="text", text=chunk))))


def chat(t, blocks):
    sid = t["id"]
    text = "".join(b["text"] for b in blocks if b["type"] == "text")
    record("prompt", sid=sid, text=text)
    if engine == "agy":
        answer = "GEMINI_RETURNED" if "再审-Q5" in text else "GEMINI_FOLLOWUP" if t["turns"] else "GEMINI_REVIEW"
    else:
        answer = "CODEX_STARTED" if text == "原始问题-Q1" else "CODEX_RETURNED"
    turn = dict(id=str(uuid.uuid4()), status="completed", items=[
        dict(type="userMessage", id=str(uuid.uuid4()), content=blocks),
        dict(type="agentMessage", id=str(uuid.uuid4()), text=answer)])
    t["turns"].append(turn)
    save(t)
    return turn, answer


def handle(m):
    reqid, method = m.get("id"), m.get("method")
    p = m.get("params") or {}
    if reqid is None:
        return
    record("request", method=method)
    result = {}
    flag = root / "fail"
    fault = flag.read_text().strip() if flag.is_file() else ""
    if method in ("turn/start", "session/prompt") and fault == "send":
        record("rejected", method=method)
        write(id=reqid, error=dict(code=-32602, message="Offline refusal"))
        return
    if method == "initialize":
        result = dict(protocolVersion=1, agentCapabilities=dict(loadSession=True))
    elif method == "account/read":
        assert p["refreshToken"] is False
        email = ("switched" if fault == "account" else "regular") + "@example.invalid"
        result = dict(account=dict(type="chatgpt", email=email, workspaceName="Mock"))
    elif method == "account/rateLimits/read":
        result = dict(rateLimits=dict(limitId="codex", primary=dict(usedPercent=6, windowDurationMins=300)))
    elif method == "model/list":
        result = dict(data=[dict(model="codex-test", id="codex-test", isDefault=True,
                                 defaultReasoningEffort="medium",
                                 supportedReasoningEfforts=[dict(reasoningEffort="medium")])])
    elif method in ("thread/start", "thread/resume", "thread/read"):
        t = fresh(p["cwd"]) if method == "thread/start" else read(p["threadId"])
        if method == "thread/resume":
            if fault == "user":
                t["turns"][-1]["items"][0]["content"][0]["text"] = "unrelated thread"
            elif fault == "cwd":
                t["cwd"] = str(root)
            elif fault == "id":
                t["id"] = str(uuid.uuid4())
        assert p.get("sandbox", "workspace-write") == "workspace-write", p
        result = dict(thread=t, model="codex-test", reasoningEffort="medium", approvalPolicy="on-request",
                      sandbox=dict(type="workspaceWrite", networkAccess=False), approvalsReviewer="user")
    elif method == "turn/start":
        sid=p["threadId"]
        t=read(sid)
        turn, answer = chat(t, p["input"])
        started=dict(id=turn["id"],status="inProgress")
        write(id=reqid,result=dict(turn=started))
        write(method="turn/started",params=dict(threadId=sid,turn=started))
        msg=turn["items"][1]
        write(method="item/agentMessage/delta",params=dict(threadId=sid,itemId=msg["id"],delta=answer[:6]))
        write(method="item/completed",params=dict(threadId=sid,item=msg))
        write(method="turn/completed",params=dict(threadId=sid,turn=turn))
        return
    elif method in ("session/new", "session/load", "session/resume"):
        t = fresh(p["cwd"]) if method == "session/new" else read(p["sessionId"])
        if method == "session/load":
            if fault == "user":
                t["turns"][-1]["items"][0]["content"][0]["text"] = "unrelated thread"
            for turn in t["turns"]:
                update(t["id"], "user", turn["items"][0]["content"][0]["text"])
                update(t["id"], "agent", turn["items"][1]["text"])
        result = dict(sessionId=t["id"], modes=dict(currentModeId="default"),
                      configOptions=[dict(id="model", currentValue="gemini-test",
                                          options=[dict(name="Gemini Test", value="gemini-test")])])
    elif method == "session/prompt":
        sid = p["sessionId"]
        turn, answer = chat(read(sid), p["prompt"])
        update(sid, "agent", answer)
        result = dict(stopReason="end_turn")
    elif method in ("session/close","thread/unsubscribe", "session/set_mode"):
        result = {}
    elif method in ("session/list","thread/list"):
        result = dict(data=[], sessions=[])
    else:
        record("unknown", method=method)
        write(id=reqid,error=dict(code=-32601,message=method))
        return
    write(id=reqid, result=result)


if engine == "agy" and sys.argv[1:] == ["usage", "--json"]:
    print(json.dumps(dict(command=dict(name="usage",data=dict(groups=[
        dict(name="Gemini Models",buckets=[dict(window="5h", remaining_fraction=.48)])])))))
    sys.exit()
if engine == "agy":
    assert sys.argv[1]=="acp" and "--sandbox" in sys.argv and "--dangerously-skip-permissions" not in sys.argv
else:
    assert sys.argv[1:]==["app-server","--stdio"]
for line in sys.stdin:
    try:
        handle(json.loads(line))
    except Exception as exc:
        record("error",detail=str(exc))
        raise
