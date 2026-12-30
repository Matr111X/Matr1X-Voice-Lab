import Foundation

// 模型外置管理：检测 ~/Models 模型库下模型是否齐全，
// 缺失时下载并解压（复用系统 curl/tar/cat）。支持选择下载源：
// GitHub 官方 / 第三方镜像 / 自定义镜像前缀（前缀拼在官方 URL 前）。
// 下载分步执行并写进度日志，UI 轮询日志显示步骤 + 进度条。
final class ModelManager: ObservableObject {
    @Published var status = "未检测"
    @Published var downloading = false
    @Published var missingModels: [String] = []
    @Published var stepText = ""
    @Published var progress = 0.0
    @Published var selectedSource: Int {
        didSet { UserDefaults.standard.set(selectedSource, forKey: "mvl.source") }
    }
    @Published var customPrefix: String {
        didSet { UserDefaults.standard.set(customPrefix, forKey: "mvl.customPrefix") }
    }

    static let base = "https://github.com/Matr111X/Matr1X-Voice-Lab/releases/download/v2.1.0"
    static let sources: [(name: String, prefix: String)] = [
        ("GitHub（官方）", ""),
        ("ghfast.top 镜像", "https://ghfast.top/"),
        ("gh-proxy.com 镜像", "https://gh-proxy.com/"),
        ("自定义镜像前缀…", "__CUSTOM__"),
    ]
    // 模型清单（下载引导展示用）
    static let modelInfo: [(key: String, name: String, size: String, required: Bool, desc: String)] = [
        ("large-v3", "Whisper Large V3", "2.7 GB", true, "语音转写 · 必需"),
        ("qwen", "Qwen3 纠错", "0.9 GB", false, "本地语义纠错 · 可选"),
        ("punct", "标点模型", "0.3 GB", false, "智能标点 · 可选"),
    ]
    static let logPath = "/tmp/mvl-download.log"

    init() {
        let idx = UserDefaults.standard.integer(forKey: "mvl.source")
        selectedSource = (idx >= 0 && idx < Self.sources.count) ? idx : 0
        customPrefix = UserDefaults.standard.string(forKey: "mvl.customPrefix") ?? ""
    }

    func prefix() -> String {
        let p = Self.sources[selectedSource].prefix
        if p == "__CUSTOM__" {
            let c = customPrefix.trimmingCharacters(in: .whitespaces)
            if c.isEmpty { return "" }
            return c.hasSuffix("/") ? c : c + "/"
        }
        return p
    }

    func assetURL(_ name: String) -> String {
        prefix() + Self.base + "/" + name
    }

    func root() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Models", isDirectory: true)
    }

    func check() {
        let r = root()
        let fm = FileManager.default
        let whisper = fm.fileExists(atPath: r.appendingPathComponent("whisper-large-v3/weights.npz").path)
                   || fm.fileExists(atPath: r.appendingPathComponent("whisper-turbo-mlx/weights.safetensors").path)
        var miss: [String] = []
        if !whisper { miss.append("large-v3") }
        if !fm.fileExists(atPath: r.appendingPathComponent("qwen-2.5-1.5b/model.safetensors").path) { miss.append("qwen") }
        if !fm.fileExists(atPath: r.appendingPathComponent("punct/model.onnx").path) { miss.append("punct") }
        missingModels = miss
        status = miss.isEmpty ? "模型已就绪" : "缺少模型：\(miss.joined(separator: "、"))"
    }

    func download() {
        guard !missingModels.isEmpty, !downloading else { return }
        downloading = true
        progress = 0.0
        stepText = "准备下载…"
        status = "开始下载（约 5.3 GB，视网速可能需数分钟）…"
        let models = missingModels
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.run(models)
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.pollProgress()
        }
    }

    // 轮询进度日志，更新 stepText / progress
    private func pollProgress() {
        while downloading {
            let txt = (try? String(contentsOfFile: Self.logPath, encoding: .utf8)) ?? ""
            var step = 0, total = 0, desc = ""
            for line in txt.split(separator: "\n").reversed() {
                let s = String(line)
                if s.hasPrefix("STEP ") {
                    let body = s.dropFirst(5)
                    let seg = body.split(separator: " ", maxSplits: 1)
                    if !seg.isEmpty {
                        let nums = seg[0].split(separator: "/")
                        step = Int(nums[0]) ?? 0
                        total = nums.count > 1 ? (Int(nums[1]) ?? 0) : 0
                        desc = seg.count > 1 ? String(seg[1]) : ""
                    }
                    break
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.stepText = desc
                if total > 0 { self.progress = Double(step) / Double(total) }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private func run(_ models: [String]) {
        // 按固定顺序生成命令序列（下载引导展示顺序）
        var cmds: [(desc: String, cmd: String)] = []
        for m in ["large-v3", "qwen", "punct"] {
            guard models.contains(m) else { continue }
            switch m {
            case "large-v3":
                cmds.append(("下载 large-v3 分卷 1", "curl -sL --fail --retry 3 -o \"$TMP/lv3.aa\" \"\(assetURL("large-v3.tar.gz.part_aa"))\""))
                cmds.append(("下载 large-v3 分卷 2", "curl -sL --fail --retry 3 -o \"$TMP/lv3.ab\" \"\(assetURL("large-v3.tar.gz.part_ab"))\""))
                cmds.append(("合并 large-v3", "cat \"$TMP/lv3.aa\" \"$TMP/lv3.ab\" > \"$TMP/lv3.tar.gz\""))
                cmds.append(("解压 large-v3", "tar -xzf \"$TMP/lv3.tar.gz\" -C \"$TMP\" && rm -rf \"$ROOT/whisper-large-v3\" && mv \"$TMP/models/large-v3\" \"$ROOT/whisper-large-v3\""))
            case "qwen":
                cmds.append(("下载 Qwen3 纠错模型", "curl -sL --fail --retry 3 -o \"$TMP/qwen.tar.gz\" \"\(assetURL("qwen.tar.gz"))\""))
                cmds.append(("解压 Qwen3 纠错模型", "tar -xzf \"$TMP/qwen.tar.gz\" -C \"$TMP\" && rm -rf \"$ROOT/qwen-2.5-1.5b\" && mv \"$TMP/qwen\" \"$ROOT/qwen-2.5-1.5b\""))
            case "punct":
                cmds.append(("下载标点模型", "curl -sL --fail --retry 3 -o \"$TMP/punct.tar.gz\" \"\(assetURL("punct.tar.gz"))\""))
                cmds.append(("解压标点模型", "tar -xzf \"$TMP/punct.tar.gz\" -C \"$TMP\" && rm -rf \"$ROOT/punct\" && mv \"$TMP/punct\" \"$ROOT/punct\""))
            default: break
            }
        }
        let total = cmds.count
        var script = "set -e\nROOT=\"$HOME/Models\"\nmkdir -p \"$ROOT\"\nTMP=$(mktemp -d)\nLOG=\"\(Self.logPath)\"\n"
        for (i, c) in cmds.enumerated() {
            script += "echo \"STEP \(i + 1)/\(total) \(c.desc)\" > \"$LOG\"\n"
            script += c.cmd + "\n"
        }
        script += "echo \"STEP \(total)/\(total) 完成\" > \"$LOG\"\nrm -rf \"$TMP\"\n"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", script]
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch {
            DispatchQueue.main.async { [weak self] in self?.downloading = false; self?.status = "下载启动失败：\(error.localizedDescription)" }
            return
        }
        p.waitUntilExit()
        DispatchQueue.main.async { [weak self] in
            self?.downloading = false
            if p.terminationStatus == 0 {
                self?.status = "模型下载完成"
                self?.progress = 1.0
                self?.stepText = "完成"
            } else {
                self?.status = "下载失败（退出码 \(p.terminationStatus)），请换个下载源重试，或手动从 GitHub release 下载模型包"
            }
            self?.check()
        }
    }
}
