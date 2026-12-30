import Foundation

// 模型外置管理：检测 ~/Library/Application Support/Matr1X Voice Lab/ 下模型是否齐全，
// 缺失时从 GitHub release 下载并解压（复用系统 curl/tar/cat）。
final class ModelManager: ObservableObject {
    @Published var status = "未检测"
    @Published var downloading = false
    @Published var missingModels: [String] = []

    static let base = "https://github.com/Matr111X/Matr1X-Voice-Lab/releases/download/v2.1.0"

    func root() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Matr1X Voice Lab", isDirectory: true)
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
        var script = "set -e\nROOT=\"$HOME/Library/Application Support/Matr1X Voice Lab\"\nmkdir -p \"$ROOT\"\nTMP=$(mktemp -d)\nBASE=\"\(Self.base)\"\n"
        for m in models {
            switch m {
            case "large-v3":
                script += "curl -L --fail --retry 3 -o \"$TMP/lv3.aa\" \"$BASE/large-v3.tar.gz.part_aa\" && curl -L --fail --retry 3 -o \"$TMP/lv3.ab\" \"$BASE/large-v3.tar.gz.part_ab\" && cat \"$TMP/lv3.aa\" \"$TMP/lv3.ab\" > \"$TMP/lv3.tar.gz\" && tar -xzf \"$TMP/lv3.tar.gz\" -C \"$ROOT\"\n"
            case "turbo":
                script += "curl -L --fail --retry 3 -o \"$TMP/turbo.tar.gz\" \"$BASE/turbo.tar.gz\" && tar -xzf \"$TMP/turbo.tar.gz\" -C \"$ROOT\"\n"
            case "qwen":
                script += "curl -L --fail --retry 3 -o \"$TMP/qwen.tar.gz\" \"$BASE/qwen.tar.gz\" && tar -xzf \"$TMP/qwen.tar.gz\" -C \"$ROOT\"\n"
            case "punct":
                script += "curl -L --fail --retry 3 -o \"$TMP/punct.tar.gz\" \"$BASE/punct.tar.gz\" && tar -xzf \"$TMP/punct.tar.gz\" -C \"$ROOT\"\n"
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
                self?.status = "下载失败（退出码 \(p.terminationStatus)），请重试或手动从 GitHub release 下载模型包"
            }
            self?.check()
        }
    }
}
