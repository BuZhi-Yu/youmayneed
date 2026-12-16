#!/usr/bin/env python3
"""把导出目录同步到 GitHub 仓库（Git Data API，不需要 git）。

为什么不用 git：这个仓库可能在没装 git 的机器上维护。本脚本只用 Python 标准库，
一次提交把所有文件写进去，比逐个文件走 Contents API 快得多；空仓库先写一个
bootstrap 提交，见下。

默认行为：远端没有多余文件时，把源目录写上去（内容完全等于源目录）。
远端有、源目录没有的文件会让脚本停下来，必须显式选一个策略：
    --prune        删掉它们（远端变成源目录的镜像）
    --keep-extra   保留它们（只新增/更新源目录里的文件）

这条防呆是为了避免「用公开版导出覆盖私有完整备份」这类误操作把远端文件删光。

token 从环境变量读，绝不写入文件、也不打印：
    PowerShell:  $env:GITHUB_TOKEN = 'ghp_...'
    bash:        export GITHUB_TOKEN=ghp_...

作者/提交者：每次 commit 都显式使用 token 用户的 GitHub noreply 身份
`<id>+<login>@users.noreply.github.com`，不使用账号主邮箱。

空仓库：Git Data API 在首个提交前会返回 409。脚本会先用 Contents API 把源目录里的
一个文件（优先 README.md）写成 bootstrap 提交，再上传包含全部文件的正式提交；
因此空仓库首次上传会有 2 个提交。

用法：
    python scripts/upload-github.py <导出目录> --repo owner/name                  # 预演，不写入
    python scripts/upload-github.py <导出目录> --repo owner/name --apply          # 真的写
    python scripts/upload-github.py <导出目录> --repo owner/name --apply --prune  # 远端删成镜像
    python scripts/upload-github.py <导出目录> --repo owner/name --apply --keep-extra

仓库必须指定：`--repo owner/name`，或环境变量 GITHUB_REPO（`--repo` 优先）。

退出码：0 成功；1 网络/权限错误；2 参数或环境错误。
"""

import base64
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.github.com"
UA = "you-may-need-upload"
MAX_ATTEMPTS = 4


def usage():
    print(__doc__.strip())
    return 2


def api(method, path, data=None, token=None):
    """调一次 GitHub API；网络抖动/5xx/429 自动重试，最多 MAX_ATTEMPTS 次。

    一次上传要发上百个请求，中间任何一次 TLS 抖动都会让整个提交失败——
    实测遇到 SSL: UNEXPECTED_EOF_WHILE_READING。这里退避重试，避免白跑一遍。
    """
    url = path if path.startswith("http") else API + path
    body = None if data is None else json.dumps(data).encode("utf-8")

    last_error = "unknown"
    for attempt in range(1, MAX_ATTEMPTS + 1):
        req = urllib.request.Request(url, data=body, method=method)
        req.add_header("User-Agent", UA)
        req.add_header("Accept", "application/vnd.github+json")
        req.add_header("X-GitHub-Api-Version", "2022-11-28")
        if token:
            req.add_header("Authorization", "Bearer " + token)
        if body is not None:
            req.add_header("Content-Type", "application/json")

        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                raw = resp.read()
                return resp.status, (json.loads(raw) if raw else {})
        except urllib.error.HTTPError as exc:
            raw = exc.read()
            try:
                payload = json.loads(raw) if raw else {}
            except Exception:
                payload = {"raw": raw[:300].decode("utf-8", "replace")}
            # 4xx 是请求本身的问题，重试没用
            if exc.code < 500 and exc.code != 429:
                return exc.code, payload
            last_error = "HTTP %s" % exc.code
        except (urllib.error.URLError, ssl.SSLError, OSError) as exc:
            last_error = "%s: %s" % (type(exc).__name__, exc)

        if attempt < MAX_ATTEMPTS:
            wait = 2 * attempt
            print("    网络/服务端错误（%s），%ds 后重试 %d/%d …" % (last_error, wait, attempt, MAX_ATTEMPTS - 1))
            time.sleep(wait)

    raise SystemExit("请求失败（重试 %d 次后放弃）：%s %s — %s" % (MAX_ATTEMPTS, method, path, last_error))


def list_files(root):
    out = []
    for base, _dirs, names in os.walk(root):
        for name in names:
            full = os.path.join(base, name)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            out.append((rel, full))
    out.sort(key=lambda item: item[0])
    return out


def get_identity(token):
    """显式提交身份，避免 GitHub 用账号主邮箱填 author/committer。"""
    status, user = api("GET", "/user", token=token)
    if status != 200:
        print("读取 token 用户失败：", status, user)
        return None
    login = user.get("login")
    user_id = user.get("id")
    if not login or user_id is None:
        print("token 用户缺少 login/id，无法生成 GitHub noreply 身份。")
        return None
    return {
        "name": user.get("name") or login,
        "email": "%s+%s@users.noreply.github.com" % (user_id, login),
    }


def identity_matches(commit, identity):
    return ((commit.get("author") or {}).get("email") == identity["email"]
            and (commit.get("committer") or {}).get("email") == identity["email"])


def pick_bootstrap_file(files):
    names = {rel for rel, _path in files}
    for candidate in ("README.md", "readme.md", "README"):
        if candidate in names:
            return candidate
    root_files = [item for item in files if "/" not in item[0]]
    pool = root_files or files
    return min(pool, key=lambda item: os.path.getsize(item[1]))[0]


def parse_args(argv):
    opts = {
        "source": None,
        "repo": os.environ.get("GITHUB_REPO", ""),
        "branch": None,
        "apply": False,
        "keep_extra": False,
        "prune": False,
        "message": None,
    }
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--apply":
            opts["apply"] = True
        elif arg == "--keep-extra":
            opts["keep_extra"] = True
        elif arg == "--prune":
            opts["prune"] = True
        elif arg == "--repo" and i + 1 < len(argv):
            i += 1
            opts["repo"] = argv[i]
        elif arg == "--branch" and i + 1 < len(argv):
            i += 1
            opts["branch"] = argv[i]
        elif arg == "--message" and i + 1 < len(argv):
            i += 1
            opts["message"] = argv[i]
        elif arg in ("-h", "--help"):
            return opts, True
        elif arg.startswith("-"):
            print("未知参数：" + arg)
            return opts, False
        elif opts["source"] is None:
            opts["source"] = arg
        else:
            print("多余参数：" + arg)
            return opts, False
        i += 1
    return opts, True


def main(argv):
    opts, ok = parse_args(argv)
    if not ok or opts["source"] is None:
        return usage()

    source = os.path.abspath(opts["source"])
    if not os.path.isdir(source):
        print("源目录不存在：" + source)
        return 2
    if not opts["repo"] or "/" not in opts["repo"]:
        print("没有仓库：用 --repo owner/name，或设置环境变量 GITHUB_REPO。")
        return 2

    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or ""
    if opts["apply"] and not token:
        print("没有 token：请先设置环境变量 GITHUB_TOKEN。")
        return 2

    files = list_files(source)
    if not files:
        print("源目录是空的：" + source)
        return 2
    total = sum(os.path.getsize(path) for _rel, path in files)
    print("源目录：%d 个文件，%d 字节" % (len(files), total))
    bootstrap_rel = pick_bootstrap_file(files)

    repo = opts["repo"]
    status, info = api("GET", "/repos/" + repo, token=token)
    if status == 404:
        print("仓库不可见（不存在，或 token 无权访问私有仓库）：" + repo)
        return 1
    if status == 403:
        print("被 GitHub 拒绝（403）：多半是 token 权限不足或限流。")
        return 1
    if status != 200:
        print("读取仓库失败：", status, info)
        return 1
    print("仓库：%s（%s）" % (info.get("full_name"), "私有" if info.get("private") else "公开"))

    branch = opts["branch"] or info.get("default_branch") or "main"
    head = None
    status, ref = api("GET", "/repos/%s/git/ref/heads/%s" % (repo, branch), token=token)
    if status == 200:
        head = ref["object"]["sha"]
        print("当前分支 %s 指向 %s" % (branch, head[:12]))
    else:
        print("当前分支 %s 还没有提交（空仓库）" % branch)

    remote_paths = set()
    base_tree = None
    if head:
        status, commit = api("GET", "/repos/%s/git/commits/%s" % (repo, head), token=token)
        if status == 200:
            base_tree = commit["tree"]["sha"]
            status, tree = api("GET", "/repos/%s/git/trees/%s?recursive=1" % (repo, base_tree), token=token)
            if status == 200:
                remote_paths = {e["path"] for e in tree.get("tree", []) if e.get("type") == "blob"}

    local_paths = {rel for rel, _p in files}
    only_remote = sorted(remote_paths - local_paths)
    if only_remote:
        print("远端有、源目录没有：%d 个" % len(only_remote))
        for path in only_remote[:20]:
            print("  - " + path)
        if len(only_remote) > 20:
            print("  ...")
        if opts["keep_extra"]:
            print("策略：保留（--keep-extra）")
        elif opts["prune"]:
            print("策略：删除（--prune，远端将完全等于源目录）")
        else:
            print("策略未定，已中止（什么都没写）：")
            print("  --prune        删掉这些，让远端等于源目录")
            print("  --keep-extra   保留它们，只新增/更新源目录里的文件")
            return 2
    else:
        print("远端没有多余文件")

    if head is None:
        print("空仓库：正式上传会先用 Contents API 建 %s 的 bootstrap 提交，再提交全部文件。" % bootstrap_rel)

    if not opts["apply"]:
        print("预演结束：加 --apply 才会写入 GitHub。")
        return 0

    identity = get_identity(token)
    if identity is None:
        return 1

    if head is None:
        default_branch = info.get("default_branch") or "main"
        if opts["branch"] and opts["branch"] != default_branch:
            print("空仓库只能在默认分支 %s 上创建首个提交；请去掉 --branch 或先用 GitHub 建分支。" % default_branch)
            return 2
        bootstrap_full = next(full for rel, full in files if rel == bootstrap_rel)
        with open(bootstrap_full, "rb") as handle:
            bootstrap_content = base64.b64encode(handle.read()).decode("ascii")
        status, boot = api(
            "PUT",
            "/repos/%s/contents/%s" % (repo, urllib.parse.quote(bootstrap_rel, safe="/")),
            {"message": "Initial commit", "content": bootstrap_content,
             "branch": branch, "author": identity, "committer": identity},
            token=token)
        if status not in (200, 201):
            print("创建 bootstrap 提交失败：", status, boot)
            return 1
        head = boot["commit"]["sha"]
        status, boot_commit = api("GET", "/repos/%s/git/commits/%s" % (repo, head), token=token)
        if status != 200:
            print("读取 bootstrap 提交失败：", status, boot_commit)
            return 1
        if not identity_matches(boot_commit, identity):
            print("bootstrap 提交的 author/committer 不是 GitHub noreply 身份；已停止。")
            return 1
        base_tree = boot_commit["tree"]["sha"]
        print("bootstrap 提交 %s（%s）" % (head[:12], bootstrap_rel))

    entries = []
    for index, (rel, full) in enumerate(files, 1):
        with open(full, "rb") as handle:
            content = base64.b64encode(handle.read()).decode("ascii")
        status, blob = api("POST", "/repos/%s/git/blobs" % repo,
                           {"content": content, "encoding": "base64"}, token=token)
        if status not in (200, 201):
            print("创建 blob 失败：%s %s %s" % (rel, status, blob))
            return 1
        entries.append({"path": rel, "mode": "100644", "type": "blob", "sha": blob["sha"]})
        if index % 20 == 0:
            print("  已上传 %d/%d" % (index, len(files)))

    tree_body = {"tree": entries}
    if opts["keep_extra"] and base_tree:
        tree_body["base_tree"] = base_tree
    status, new_tree = api("POST", "/repos/%s/git/trees" % repo, tree_body, token=token)
    if status not in (200, 201):
        print("创建 tree 失败：", status, new_tree)
        return 1

    message = opts["message"] or ("sync %d files from %s" % (len(files), os.path.basename(source)))
    commit_body = {"message": message, "tree": new_tree["sha"],
                   "author": identity, "committer": identity}
    if head:
        commit_body["parents"] = [head]
    status, new_commit = api("POST", "/repos/%s/git/commits" % repo, commit_body, token=token)
    if status not in (200, 201):
        print("创建 commit 失败：", status, new_commit)
        return 1
    if not identity_matches(new_commit, identity):
        print("新 commit 的 author/committer 不是 GitHub noreply 身份；没有更新分支。")
        return 1

    if head:
        status, result = api("PATCH", "/repos/%s/git/refs/heads/%s" % (repo, branch),
                             {"sha": new_commit["sha"], "force": False}, token=token)
    else:
        status, result = api("POST", "/repos/%s/git/refs" % repo,
                             {"ref": "refs/heads/" + branch, "sha": new_commit["sha"]}, token=token)
    if status not in (200, 201):
        print("更新分支失败：", status, result)
        return 1

    print("完成：commit %s，分支 %s" % (new_commit["sha"], branch))
    print("https://github.com/%s/tree/%s" % (repo, branch))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        print("已中断")
        sys.exit(130)
