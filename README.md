# Matr1X Voice Lab 2.1.0 · 测试版

`./build.sh` 从 `base/Matr1X Voice Lab.app` 克隆独立 runtime、ffmpeg 和依赖（**不含模型与旧网页**；旧 1.x `build/` 已删），拷入 `assets/Lab.icns`、引擎模块并替换入口，本机签名。需要本机签名配置。构建前退出原生测试版。输出 `out/Matr1X Voice Lab.app`，不替换已安装应用。

- `Native.swift` SwiftUI 窗口；`Session.swift` 管理录音、整段复核、回放、纠错、标点与自定义规则。`Audio.swift` AVAudioEngine 采集，单声道 16 kHz、最长 120 秒，停顿或强制切分。
- `Core.swift` 通过 Pipe 写 JSON 行 + WAV 字节，按换行读取响应。`engine.py` 不监听端口，复用上一级 Lab 的识别与纠错模块。`--check` 仅用于开发者提供的合成测试文件，不在录音时运行。
- 新版设置独立，旧版规则通过 JSON 导出后导入；DeepSeek Key 需自行在原生版存入专用钥匙串项，不读取旧版密钥。仅本地模型限定中英文；云端整段音频和云端单句文字分别确认。诊断仅本次会话最近 5 次；清空转写与清空诊断独立。
- 「接入设置」→ DeepSeek API：用 `GET /user/balance` 验证后保存，失败不覆盖旧密钥；重新启动显示待验证，不自动联网。不能把账户可用等同于 ASR 成功。
- 「接入 Hermes 听写」默认关闭。用户开启后只改默认 Hermes 配置的 STT，注册 `matr1xvoicelab`，跟随应用当前模型并随切换自动同步；切本地模型立即重写命令，切 DeepSeek 需确认（整段上传云端、按量计费、要有效 Key）。DeepSeek 接入后每次 Hermes 听写都上传音频。不套用实验替换规则，VAD 2.0、简体、智能标点。关闭恢复之前的 provider；移动或卸载前先关闭。`bash verify-route.sh` 在临时 HERMES_HOME 跑合成音频测试。
- 后端测试：`../.venv/bin/python -I -B test_engine.py -v`。Swift 规则测试：`swiftc Core.swift Checks.swift -o "$TMPDIR/lab-check" && "$TMPDIR/lab-check"`。真人麦克风测试需用户自行授权。

## 模型外置（2.1.0 起）
- 语音模型不再打进应用包。应用本体约 1.4 GB，模型放在系统级共享目录 `/Library/Application Support/Matr1X/`（`models/`、`qwen/`、`punct/`），所有用户可读、跨 app 复用。
- 首次启动检测模型缺失，点「下载模型」自动下载并解压（约 5.3 GB）。逻辑在 `ModelManager.swift`（curl + tar + cat）。
- 下载源可选：GitHub 官方 / ghfast.top 镜像 / gh-proxy.com 镜像 / 自定义镜像前缀（国内 GitHub 被墙时切换），选择持久化到 UserDefaults。
- 模型路径解析：`stream_worker.py` / `context_lab.py` / `punctuation.py` 的 `_models_root()` 优先读 `/Library/Application Support/Matr1X`，回退应用内（兼容旧版）。
- 运行时状态文件（`engine.sock`、`usage-stats.json`、`hermes-diagnostics.json`）保留在用户级 `~/Library/Application Support/Matr1X Voice Lab/`，避免每用户写系统目录。

## 发布流程（自动）
- 自动发布：`git commit` 触发 `.git/hooks/post-commit` → 后台 `nohup` 跑 `release.sh`，检测到**代码变更**（非纯文档）即自动 build + 打 dmg + `gh release upload --clobber` 覆盖（幂等，`.published-commit` 标记已发布 commit；纯文档 commit 只推进标记不发布；失败 `set -eo pipefail` 退出，下次 commit 重试；互斥锁防并发）。
- 手动发布：`./release.sh` 强制发布当前 HEAD。日志 `/tmp/voice-lab-release.log`。
- `release.sh` 流程：`build.sh` 产出 app（不含模型，约 1.4 GB）→ `hdiutil create -format UDZO` 打 dmg → 上传 release → 标记。
- 模型包（large-v3 / turbo / qwen / punct）一次性打包上传：`tar -czf` 到 `../release/`；large-v3 压缩后超 2 GB，`split -b 1400m` 分卷（GitHub release 单文件上限 2 GB）。
- Repo：`Matr111X/Matr1X-Voice-Lab`（**public**，release assets 需匿名下载供 ModelManager 拉取）。源码含 `native/` 与 `app/`（引擎 Python 模块）。

<!-- 文档过滤测试 -->
