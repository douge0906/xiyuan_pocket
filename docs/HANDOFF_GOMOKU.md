# 五子棋功能交接单

> 生成时间：2026-12-11 · 交接对象：任意编码助手（GPT / Codex / Claude Code 等）
> 先读完这一页再动代码。

## 一句话现状

掌上锡院 App 里的五子棋已经完成：**单人 AI** + **多人联机**（服务器检测 → 大厅 → 开房/房间码加入 → 密码 → 准备/开始 → 对局 → 重开）。
多人同步走控制端 REST 接口，客户端每 1.5 秒轮询；没有 WebSocket。

## 仓库与分支

| 用途 | 路径 | 分支 |
| --- | --- | --- |
| App（Flutter） | `C:/build_ws/xiyuan_pocket` | `feat/1.1.1-weather-widget` |
| 控制端（FastAPI） | `C:/build_ws/xiyuan_control` | `main` |
| 运维脚本 | `C:/build_ws/xiyuan_ops` | — |

> ⚠️ **两个仓库都有大量与本任务无关的未提交改动。**
> 只处理下面列出的文件。不要 `git checkout .`、`git clean`、`git reset --hard`，也不要把整个工作区一次性提交。

## 本任务涉及的文件

**App 修改**
- `lib/services/control_api.dart`：新增 `ControlReply`，`getJson/postJson/_send` 增加可选 `reply` 参数（不传时行为不变）
- `lib/services/service_catalog.dart`：`mainServices` 注册 `gomoku`
- `lib/services/tool_navigator.dart`：`case 'gomoku'` 打开 `GomokuPage`
- `lib/services/l10n/l10n_tools.dart`：五子棋中英文案

**App 新增**
- `lib/models/gomoku.dart`（棋盘、落子、房间模型）
- `lib/services/gomoku_ai.dart`（AI：能赢先赢 → 必堵四连 → 形状评分）
- `lib/services/gomoku_service.dart`（REST 封装 + 中文错误提示）
- `lib/widgets/gomoku_board_view.dart`（棋盘绘制与点击）
- `lib/pages/tools/gomoku_page.dart`（模式入口）
- `lib/pages/tools/gomoku_game_page.dart`（单人）
- `lib/pages/tools/gomoku_online_page.dart`（服务器检测 + 大厅）
- `lib/pages/tools/gomoku_room_page.dart`（等待/对局/终局）
- `test/gomoku_test.dart`（11 条：规则、AI、棋盘点击）

**控制端新增**
- `app/gomoku.py`
- `tests/test_gomoku.py`

**控制端修改**
- `app/db.py`：`SCHEMA` 末尾追加 `gomoku_rooms` / `gomoku_players` / `gomoku_moves`
- `app/main.py`：`include_router(gomoku.router)`

## 服务端接口

前缀 `/api/v1/gomoku`，全部要求 `Authorization: Device <token>`（App 用设备身份，不需要用户密码）。

```
GET  /status                     服务器检测
GET  /rooms                      大厅（最多 50 间等待中的房间）
POST /rooms                      {nickname, name, password}
POST /rooms/{code}/join          {nickname, password}
GET  /rooms/{code}               状态轮询
POST /rooms/{code}/ready         {ready}
POST /rooms/{code}/start         房主，2 人且都准备
POST /rooms/{code}/move          {x, y}
POST /rooms/{code}/restart       房主，终局后
POST /rooms/{code}/leave
```

坐标：`x` = 列，`y` = 行，15×15。错误码：
`room_not_found` / `room_full` / `password_required` / `wrong_password` / `room_started` / `need_players` / `not_ready` / `not_host` / `not_in_room` / `not_playing` / `not_your_turn` / `cell_taken` / `invalid_move`。

## 本地验证

Flutter SDK（本机）：
```bash
"/c/Users/20616/WorkBuddy/tools/flutter_3293/bin/flutter.bat" analyze
"/c/Users/20616/WorkBuddy/tools/flutter_3293/bin/flutter.bat" test
```

控制端测试（系统 python 没有 fastapi，必须用项目 venv）：
```bash
cd C:/build_ws/xiyuan_control
.venv/Scripts/python.exe tests/test_gomoku.py
```

## 部署控制端（关键）

脚本：`C:/build_ws/xiyuan_control/deploy_control.py`

```bash
cd C:/build_ws/xiyuan_control
python deploy_control.py --dry-run          # 先看会传哪些文件，不改服务器
set XIYUAN_SSH_PASSWORD=...                 # 密码只走环境变量
python deploy_control.py                   # 备份 → 上传 → 校验 → 原子覆盖 → 重启 → 健康检查
```

它会自动回滚失败版本。服务器信息：

- 代码目录 `/opt/xiyuan-control`
- systemd 服务 `xiyuan-control`，监听 `127.0.0.1:8100`
- Nginx 终止 TLS，公网域名 `con.wxxydouge.icu`
- 健康检查 `https://con.wxxydouge.icu/healthz`
- **绝不碰** `data/`（SQLite 数据库与 `.env` 里的 `ADMIN_KEY` / `TOKEN_SECRET`）、`venv/`、`content/`

部署后用 App 实际登录一次，打开「五子棋 → 多人联机」，确认服务器检测通过、能开房和加入。

## 打包 App

```bash
cd C:/build_ws/xiyuan_pocket
"/c/Users/20616/WorkBuddy/tools/flutter_3293/bin/flutter.bat" build apk --release --target-platform android-arm64
```

产物：`build/app/outputs/flutter-apk/app-release.apk`。
当前版本 `1.1.0+74`（本次没有升版本号；要发版再按 `xiyuan-release` 流程 bump）。

## 让 GPT 接入你的服务器（怎么给权限）

GPT 本身**不能**直接连你的服务器或控制台，除非你给它一个执行通道：

1. **终端型编码 agent（推荐）**：Codex CLI / Cursor / Claude Code 这类直接跑在你的电脑上，它能读写仓库、跑测试；部署时你在同一终端里设好 `XIYUAN_SSH_PASSWORD` 并执行脚本。
2. **网页版 ChatGPT**：把本文件和相关源码/补丁贴给它，让它产出代码与命令，由你执行。
3. **给它 SSH/MCP 工具**：用一个受限账号，只授权 `/opt/xiyuan-control` 的部署权限。**不要给 root 密码。**

不要做的事：把服务器 root 密码、`ADMIN_KEY`、`TOKEN_SECRET`、`.env` 内容贴进对话或提交进仓库。

## 可直接粘给 GPT 的开场提示

> 你在接手掌上锡院（Flutter App + FastAPI 控制端）的五子棋功能。先读
> `C:/build_ws/xiyuan_pocket/docs/HANDOFF_GOMOKU.md`。两个仓库都有大量与本任务无关的
> 未提交改动，只改交接单里列出的文件，禁止整仓 reset/clean/提交。改完跑
> `flutter analyze`、`flutter test test/gomoku_test.dart` 和控制端
> `.venv/Scripts/python.exe tests/test_gomoku.py`。部署前先
> `python deploy_control.py --dry-run`，密码只从环境变量读。
