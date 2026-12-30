import Foundation
// Synthetic fixture only; run with a temporary preferences domain.
func smoke(_ path:String) {
 UserDefaults.standard.setVolatileDomain(["model":"turbo","stream":true,"mode":"off","punct":true,"form":"t2s"],forName:UserDefaults.argumentDomain)
 let lab=Session();lab.diag=true
 do {lab.clip=try LabAudio.load(URL(fileURLWithPath:path))}catch{print(error);exit(2)}
 lab.retry()
 var count=0
 _ = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true){timer in
  count+=1
  if count>480 {print("timeout");exit(3)}
  if !lab.busy && (lab.output.hasSuffix("。") || count>360 || lab.failed) {
   print(lab.status,lab.raw,lab.output,lab.history.count)
   guard lab.output.contains("测试"),!lab.failed,lab.history.count==1,lab.lines.count>=2 else{exit(4)}
   lab.pipe.send(["op":"context","text":"今天我们测试语音识别。","mode":"local","consent":false]){j in
    print(j["note"] ?? j["error"] ?? "");let ok=j["text"] != nil && j["sent"] as? Bool==false && !(j["note"] as? String ?? "不可用").contains("不可用");exit(ok ? 0:5)
   };timer.invalidate()
  }
 }
}
