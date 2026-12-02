# Web 发布

把已经导出的 Godot Web 目录发布到服务器的静态目录。脚本不导出，也不包含任何主机、账号或路径。

## 配置（一次性，不入库）

在 `tools/publish/.env`（`.gitignore` 已忽略 `.env`）写发布目标：

```ini
BM_PUBLISH_SSH=user@host
BM_PUBLISH_DIR=/var/www/<站点目录>
```

也可以用同名环境变量覆盖，`BM_PUBLISH_SSH` / `BM_PUBLISH_DIR`。缺任意一个时脚本直接报错退出。

## 用法

```powershell
# 先自己导出（编辑器 Project > Export，或命令行）
godot --headless --export-release Web export\web\battle-monster.html

# 再发布：默认取 export\web，也可以指定任意目录
python tools\publish\publish.py
python tools\publish\publish.py D:\build\web
```

发布目录里必须有 `battle-monster.html`（nginx 的入口页）。

## 做了什么

1. 整目录打成 tar.gz 流经 ssh 解到远端临时目录（本地不留中间包）；
2. 远端给 `*.js` / `*.wasm` / `*.pck` 生成 `.gz`（站点 nginx 开了 `gzip_static`，没有它
   pck 要以 56MB 原样下载），并把属主改成 `nginx`、目录 755 / 文件 644；
3. 原子换目录：旧目录改名成 `<目录>.previous`，临时目录改名成正式目录；换名失败自动换回去。

站点必须是 **HTTPS**：单线程包不读 `SharedArrayBuffer`，但引擎启动仍校验 secure context
（不是 HTTPS 会直接报「Secure Context」），PWA 的 service worker 也要求安全上下文。
COOP/COEP 隔离头不是启动必需项：预设开着 `progressive_web_app/ensure_cross_origin_isolation_headers`，
引擎启动后会无条件注册 service worker 并由它给缓存响应补这两个头，服务器照发即可，
`variant/thread_support` 重开时才重新变成硬性要求。这些都是服务器上的一次性配置，脚本不碰。

## 回滚

```powershell
ssh <user>@<host> "rm -rf <目录> && mv <目录>.previous <目录>"
```
