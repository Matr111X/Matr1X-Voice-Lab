import Foundation

// 模型外置管理：检测 /Library/Application Support/Matr1X/ 下模型是否齐全，
// 缺失时下载并解压（复用系统 curl/tar/cat）。支持选择下载源：
// GitHub 官方 / 第三方镜像 / 自定义镜像前缀（前缀拼在官方 URL 前）。
final class ModelManager: ObservableObject {
    @Published var status = "未检测"
    @Published var downloading = false
    @Published var missingModels: [String] = []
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
        URL(fileURLWithPath: "/Library/Application Support/Matr1X", isDirectory: true)
    }

    func check() {
        let r = root()
        let fm = FileManager.default
        let whisper = fm.fileExists(atPath: r.appendingPathComponent("models/large-v3/weights.npz").path)
                   || fm.fileExists(atPath: r.appendingPathComponent("models/model/weights.safetensors").path)
        var miss: [String] = []
        if !whisper { miss.append("large-v3") }
        if !fm.fileExists(atPath: r.appendingPathComponent("qwen/model.safetensors").path) { miss.append("qwen") }
        if !fm.fileExists(atPath: r.appendingPathComponent("punct/model.onnx").path) { miss.append("punct") }
        missingModels = miss
        status = miss.isEmpty ? "模型已就绪" : "缺少模型：\(miss.joined(separator: "、"))"
    }

    func download() {
        guard !missingModels.isEmpty, !downloading else { return }
        downloading = true
        status = "开始下载（约 5.3 GB，视网速可能需数分钟）…"
        let models = missingModels
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.run(models)
        }
    }

    private func run(_ models: [String]) {
        var script = "set -e\nROOT=\"/Library/Application Support/Matr1X\"\nmkdir -p \"$ROOT\"\nTMP=$(mktemp -d)\n"
        for m in models {
            switch m {
            case "large-v3":
                script += "curl -L --fail --retry 3 -o \"$TMP/lv3.aa\" \"\(assetURL("large-v3.tar.gz.part_aa"))\" && curl -L --fail --retry 3 -o \"$TMP/lv3.ab\" \"\(assetURL("large-v3.tar.gz.part_ab"))\" && cat \"$TMP/lv3.aa\" \"$TMP/lv3.ab\" > \"$TMP/lv3.tar.gz\" && tar -xzf \"$TMP/lv3.tar.gz\" -C \"$ROOT\"\n"
            case "turbo":
                script += "curl -L --fail --retry 3 -o \"$TMP/turbo.tar.gz\" \"\(assetURL("turbo.tar.gz"))\" && tar -xzf \"$TMP/turbo.tar.gz\" -C \"$ROOT\"\n"
            case "qwen":
                script += "curl -L --fail --retry 3 -o \"$TMP/qwen.tar.gz\" \"\(assetURL("qwen.tar.gz"))\" && tar -xzf \"$TMP/qwen.tar.gz\" -C \"$ROOT\"\n"
            case "punct":
                script += "curl -L --fail --retry 3 -o \"$TMP/punct.tar.gz\" \"\(assetURL("punct.tar.gz"))\" && tar -xzf \"$TMP/punct.tar.gz\" -C \"$ROOT\"\n"
            default: break
            }
        }
        script += "rm -rf \"$TMP\"\n"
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
            } else {
                self?.status = "下载失败（退出码 \(p.terminationStatus)），请换个下载源重试，或手动从 GitHub release 下载模型包"
            }
            self?.check()
        }
    }
}
