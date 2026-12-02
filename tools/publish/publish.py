#!/usr/bin/env python3
"""把一个已经导出的 Web 目录发布到服务器静态目录（脚本不负责导出）。

用法（仓库根执行）：

    python tools\\publish\\publish.py                # 默认发布 export\\web
    python tools\\publish\\publish.py D:\\build\\web   # 或指定任意导出目录

发布目标（ssh 账号与远端目录）不写在脚本里，见同目录 `.env`（不入库）或同名环境变量：

    BM_PUBLISH_SSH=user@host
    BM_PUBLISH_DIR=/var/www/<站点目录>

做三件事：整目录打成 tar.gz 流经 ssh 解到远端临时目录 → 给 js/wasm/pck 生成 `.gz`
（站点 nginx 是 `gzip_static on`，没有它 pck 要以 56MB 原样传）并把属主改成 nginx →
换目录。旧版本留在 `<目录>.previous`，回滚：

    ssh <user>@<host> "rm -rf <目录> && mv <目录>.previous <目录>"

nginx 站点是一次性配置，脚本不碰：HTTPS 必须有（单线程包也校验 secure context），
COOP/COEP 隔离头对单线程包不是启动必需项，但服务器上照发。
"""

from __future__ import annotations

import argparse
import os
import shlex
import shutil
import subprocess
import sys
import tarfile
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
CONFIG_FILE = Path(__file__).resolve().parent / ".env"
ENTRY = "battle-monster.html"
DEFAULT_SOURCE = REPO_ROOT / "export" / "web"
OWNER = "nginx:nginx"

# 在服务器上执行：生成 gzip 副本、统一属主权限、原子换目录（换名失败则换回去）。
REMOTE_SCRIPT = r"""
set -euo pipefail
staging="$1"
target="$2"
owner="$3"
entry="$4"

[ -s "$staging/$entry" ] || { echo "缺少入口页：$staging/$entry" >&2; exit 1; }

find "$staging" -maxdepth 1 -type f \( -name '*.js' -o -name '*.wasm' -o -name '*.pck' \) -print0 |
  xargs -0 -r gzip -9 -k -n -f
for path in "$staging"/*.gz; do
  [ -e "$path" ] || continue
  touch -d "@$(( $(stat -c %Y "${path%.gz}") + 2 ))" "$path"
done

chown -R "$owner" "$staging"
find "$staging" -type d -exec chmod 755 {} +
find "$staging" -type f -exec chmod 644 {} +

previous="${target}.previous"
rm -rf "$previous"
if [ -d "$target" ]; then mv "$target" "$previous"; fi
trap '[ -e "$target" ] || mv "$previous" "$target"' EXIT
mv "$staging" "$target"
trap - EXIT

echo "已发布 $(du -sh "$target" | cut -f1) 到 $target"
"""


def load_target() -> tuple[str, str]:
    """读发布目标：环境变量优先，其次同目录 `.env`（避免把主机与路径写进仓库）。"""
    values: dict[str, str] = {}
    if CONFIG_FILE.is_file():
        for line in CONFIG_FILE.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip().strip('"').strip("'")
    ssh_target = os.environ.get("BM_PUBLISH_SSH") or values.get("BM_PUBLISH_SSH")
    remote_dir = os.environ.get("BM_PUBLISH_DIR") or values.get("BM_PUBLISH_DIR")
    if not ssh_target or not remote_dir:
        raise SystemExit(
            f"缺少发布目标：在 {CONFIG_FILE} 里写 BM_PUBLISH_SSH=user@host、"
            "BM_PUBLISH_DIR=/var/www/<目录>，或设置同名环境变量。"
        )
    return ssh_target, remote_dir


def ssh(ssh_target: str, command: str, input_bytes: bytes | None = None) -> subprocess.CompletedProcess:
    completed = subprocess.run(
        [shutil.which("ssh") or "ssh", "-o", "BatchMode=yes", ssh_target, command],
        input=input_bytes,
        capture_output=True,
    )
    if completed.returncode != 0:
        raise SystemExit(completed.stderr.decode("utf-8", "replace") or f"ssh 失败：{command}")
    return completed


def publish(source: Path, ssh_target: str, remote_dir: str) -> None:
    if not (source / ENTRY).is_file():
        raise SystemExit(f"{source} 里没有 {ENTRY}，不是一个 Web 导出目录。")
    files = sorted(path for path in source.rglob("*") if path.is_file() and path.suffix != ".import")
    total = sum(path.stat().st_size for path in files)
    print(f"发布 {source}：{len(files)} 个文件，{total / 1e6:.1f} MB → {ssh_target}:{remote_dir}")

    staging = f"{remote_dir}.staging"
    ssh(ssh_target, f"rm -rf {shlex.quote(staging)} && mkdir -p {shlex.quote(staging)}")

    started = time.monotonic()
    process = subprocess.Popen(
        [shutil.which("ssh") or "ssh", "-o", "BatchMode=yes", ssh_target, f"tar -xzf - -C {shlex.quote(staging)}"],
        stdin=subprocess.PIPE,
    )
    try:
        with tarfile.open(fileobj=process.stdin, mode="w|gz", compresslevel=6) as archive:
            for path in files:
                info = archive.gettarinfo(str(path), arcname=path.relative_to(source).as_posix())
                info.uid = info.gid = 0
                info.uname = info.gname = ""
                info.mode = 0o644
                with path.open("rb") as handle:
                    archive.addfile(info, handle)
    finally:
        process.stdin.close()
    if process.wait() != 0:
        raise SystemExit("上传失败：服务器解包退出码非 0。")
    print(f"上传完成 {time.monotonic() - started:.1f}s")

    command = "bash -s -- {} {} {} {}".format(
        shlex.quote(staging), shlex.quote(remote_dir), shlex.quote(OWNER), shlex.quote(ENTRY)
    )
    print(ssh(ssh_target, command, input_bytes=REMOTE_SCRIPT.encode("utf-8")).stdout.decode("utf-8", "replace").strip())


def main() -> None:
    parser = argparse.ArgumentParser(description="把已导出的 Web 目录发布到服务器。")
    parser.add_argument("source", nargs="?", default=str(DEFAULT_SOURCE), help=f"导出目录（默认 {DEFAULT_SOURCE}）")
    source = Path(parser.parse_args().source)
    ssh_target, remote_dir = load_target()
    started = time.monotonic()
    publish(source, ssh_target, remote_dir)
    print(f"完成 {time.monotonic() - started:.1f}s")


if __name__ == "__main__":
    sys.exit(main())
