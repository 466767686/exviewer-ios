#!/usr/bin/env python3
"""用 Codemagic API 触发构建、盯到结束、把 IPA 和日志拉回来。

    CODEMAGIC_TOKEN=xxx python3 tools/codemagic_build.py            # 自动找 exviewer-ios 这个 app
    CODEMAGIC_TOKEN=xxx python3 tools/codemagic_build.py <appId>    # 指定 app

token 位置：codemagic.io → 右上角头像 → Teams → Personal Account → API tokens。
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

API = "https://api.codemagic.io"
TOKEN = os.environ.get("CODEMAGIC_TOKEN", "")
WORKFLOW = "ios-unsigned"
BRANCH = "main"


def call(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        API + path,
        data=data,
        method=method,
        headers={
            "x-auth-token": TOKEN,
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw = resp.read().decode("utf-8", "replace")
    return json.loads(raw) if raw.strip() else {}


def find_apps():
    for path in ("/apps", ):
        try:
            data = call(path)
        except urllib.error.HTTPError as exc:
            print(f"  {path} → HTTP {exc.code}")
            continue
        apps = data.get("applications") or data.get("apps") or data
        if isinstance(apps, dict):
            apps = list(apps.values())
        if isinstance(apps, list):
            return apps
    return []


def pick_app(apps, wanted=None):
    if wanted:
        return wanted
    for app in apps:
        blob = json.dumps(app)
        if "exviewer-ios" in blob:
            return app.get("_id") or app.get("id")
    return None


def status_line(build):
    status = build.get("status") or "?"
    steps = build.get("buildActions") or []
    tail = ""
    if steps:
        last = steps[-1]
        name = last.get("name") or last.get("id") or ""
        tail = f" · {name}: {last.get('status', '')}"
    return status + tail


def collect_artifacts(build):
    found = []

    def walk(node):
        if isinstance(node, dict):
            url = node.get("url")
            name = node.get("name") or node.get("path") or node.get("filename") or ""
            if isinstance(url, str) and url.startswith("http"):
                if name.endswith(".ipa") or ".ipa" in url or url.endswith(".log") or name.endswith(".log"):
                    found.append({"name": name or url.rsplit("/", 1)[-1], "url": url})
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for item in node:
                walk(item)

    walk(build)
    unique, names = [], set()
    for art in found:
        if art["url"] in names:
            continue
        names.add(art["url"])
        unique.append(art)
    return unique


def download(url, dest):
    os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
    req = urllib.request.Request(url, headers={"x-auth-token": TOKEN})
    try:
        with urllib.request.urlopen(req, timeout=300) as resp, open(dest, "wb") as fh:
            while True:
                chunk = resp.read(65536)
                if not chunk:
                    break
                fh.write(chunk)
    except urllib.error.HTTPError:
        # 有些签名链接不需要 token，去掉再试一次
        with urllib.request.urlopen(url, timeout=300) as resp, open(dest, "wb") as fh:
            fh.write(resp.read())
    return os.path.getsize(dest)


def main():
    if not TOKEN:
        print("需要 CODEMAGIC_TOKEN 环境变量")
        return 2

    # --watch <buildId>：不触发新构建，只盯一个已经在跑的
    watch_only = None
    if len(sys.argv) > 2 and sys.argv[1] == "--watch":
        watch_only = sys.argv[2]

    app_id = None if watch_only else (sys.argv[1] if len(sys.argv) > 1 else None)
    if not app_id:
        apps = find_apps()
        print(f"账号下 {len(apps)} 个应用")
        for app in apps:
            repo = (app.get("repository") or {}).get("htmlUrl") or (app.get("repository") or {}).get("url") or ""
            print(f"  - {app.get('appName') or app.get('name')}  {repo}  id={app.get('_id') or app.get('id')}")
        app_id = pick_app(apps)
    if not app_id:
        print("没找到 exviewer-ios，先手动传 appId：python3 tools/codemagic_build.py <appId>")
        return 2

    if watch_only:
        build_id = watch_only
        print(f"== 盯已有构建 {build_id}")
    else:
        print(f"== 触发构建 appId={app_id} workflow={WORKFLOW} branch={BRANCH}")
        res = call("/builds", "POST", {"appId": app_id, "workflowId": WORKFLOW, "branch": BRANCH})
        build_id = res.get("buildId") or res.get("id") or (res.get("build") or {}).get("_id")
        if not build_id:
            print("触发失败：", json.dumps(res, ensure_ascii=False)[:400])
            return 1
        print(f"== buildId={build_id}")
        print(f"   页面：https://codemagic.io/app/{app_id}/build/{build_id}")

    deadline = time.time() + 45 * 60
    last = ""
    while time.time() < deadline:
        time.sleep(15)
        build = call(f"/builds/{build_id}").get("build") or call(f"/builds/{build_id}")
        line = status_line(build)
        if line != last:
            print("   ", line, flush=True)
            last = line
        status = (build.get("status") or "").lower()
        if status in ("finished", "failed", "canceled", "cancelled", "timeout", "skipped"):
            break

    build = call(f"/builds/{build_id}").get("build") or call(f"/builds/{build_id}")
    status = (build.get("status") or "").lower()
    arts = collect_artifacts(build)
    print(f"== 状态：{status}，产物 {len(arts)} 个")

    os.makedirs("out", exist_ok=True)
    for art in arts:
        name = art["name"].replace("/", "_") or "artifact.bin"
        if not name.startswith("ExViewer") and not name.endswith((".ipa", ".log")):
            name = "artifact-" + name
        dest = os.path.join("out", name)
        try:
            size = download(art["url"], dest)
            print(f"   下载 {name}  {size / 1024 / 1024:.1f} MB")
        except Exception as exc:  # noqa: BLE001
            print(f"   下载失败 {name}: {exc}  → {art['url']}")

    if status == "finished":
        print("== 成功，产物在 out/")
        return 0
    print("== 构建未成功，看上面日志；也可以去页面看完整输出")
    return 1


if __name__ == "__main__":
    sys.exit(main())
