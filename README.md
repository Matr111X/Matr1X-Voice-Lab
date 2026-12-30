# Matr1X Voice Lab

macOS 本地中英文语音听写 —— 快、准，中英混合不翻译。

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%20(Apple%20Silicon)-black" alt="platform">
  <img src="https://img.shields.io/github/stars/Matr111X/Matr1X-Voice-Lab" alt="stars">
  <img src="https://img.shields.io/github/last-commit/Matr111X/Matr1X-Voice-Lab" alt="last commit">
</p>

## ✨ Features

- **本地转写**：Whisper Large V3 / Turbo（MLX 加速），全程离线，不上传音频
- **中英混合不翻译**：先判整段单一语言，混合时取开头 0.3 秒反向选定解码语言，中英夹句逐字保留原文
- **语义纠错**：本地 Qwen3 / 云端 DeepSeek / MiniMax 三选一，按拼音、音素与重音核验，最多两处、不润色
- **智能标点**：本地 CT-Transformer 补标点，保留中英混排标识符边界
- **自定义替换规则**：词库精确替换，导入导出 JSON
- **接入 Hermes 听写**：注册 `matr1xvoicelab` 为 Hermes 的 STT，随应用模型自动同步
- **计费预估**：DeepSeek 纠错 token 用量累计 + 余额查询 + 预估费用
- **检查更新**：侧栏底部显示版本号，一键检查 GitHub 最新 release
- **模型外置**：语音模型放 `~/Models` 模型库，跨 app 复用；首次启动自动下载，支持国内镜像源

## 🖼️ 预览

<!-- TODO: 补充演示 GIF（录音 → 波形 → 识别原文 → 最终输出 的完整流程） -->

## 📦 安装

从 [Releases](https://github.com/Matr111X/Matr1X-Voice-Lab/releases) 下载 `Matr1X.Voice.Lab.2.1.0.dmg`，拖入「应用程序」。

首次启动会检测语音模型（约 5.3 GB），点「下载模型」自动下载解压到 `~/Models/` 模型库。国内网络可在下载界面的「下载源」切换到镜像源（ghfast.top / gh-proxy.com / 自定义前缀）。

## 🚀 快速开始（从源码构建）

**环境**：macOS（Apple Silicon）+ Xcode Command Line Tools。

```bash
cd native
./build.sh
open "out/Matr1X Voice Lab.app"
```

`build.sh` 从 `base/` 克隆独立 runtime 与 ffmpeg，`swiftc` 编译 Swift 入口，拷入引擎模块并本机签名。构建需要本机签名配置（`signer.sha1` 存证书指纹）。

**测试**：

```bash
# 后端引擎测试
../.venv/bin/python -I -B test_engine.py -v
# Swift 规则测试
swiftc Core.swift Checks.swift -o "$TMPDIR/lab-check" && "$TMPDIR/lab-check"
# Hermes 接入测试（临时 HERMES_HOME）
bash verify-route.sh
```

## 🛠️ 技术栈与架构

| 层 | 技术 |
|---|---|
| UI | SwiftUI（`Native.swift` / `Session.swift`） |
| 采集 | AVFoundation，单声道 16 kHz，最长 120 秒 |
| 转写 | Python + MLX（`mlx_whisper`），本地 Whisper |
| 纠错 | 本地 Qwen3（`mlx_lm`）或云端 DeepSeek / MiniMax |
| 标点 | CT-Transformer（`onnxruntime`） |

数据流：

```
麦克风 → AVAudioEngine(16kHz) → Core.swift(JSON 行 + WAV)
      → engine.py → stream_worker(Whisper / VAD / 标点)
      → context_lab(纠错) → SwiftUI 显示
```

- 源码：`native/`（Swift + 构建脚本）与 `app/`（引擎 Python 模块）
- 模型：`~/Models/` 模型库（`whisper-large-v3/`、`whisper-turbo-mlx/`、`qwen-2.5-1.5b/`、`punct/`），运行时状态在 `~/Library/Application Support/Matr1X Voice Lab/`

## 📄 发布（自动）

`git commit` 触发 `post-commit` hook → 后台 `release.sh` 检测到代码变更即自动 build + 打 dmg + 上传 release（纯文档改动不触发）。手动发布：`./release.sh`。

## 🗺️ Roadmap

- [x] 中英混合三段判断（纯单一语言 → 开头 0.3s 反向解码）
- [x] 模型外置 + 首次启动下载 + 国内镜像源
- [x] 首次启动下载引导（模型清单 + 分步进度条 + 下载源选择）
- [x] DeepSeek 计费预估与余额
- [ ] 真实长音频（>30s）混合边界复测

## 📄 License

<!-- TODO: 补充 LICENSE 文件。当前仓库未附加开源许可证，默认保留所有权利。 -->
