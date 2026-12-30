import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
final class Session:ObservableObject {
 @AppStorage("model") var model="large"
 @AppStorage("stream") var stream=true
 @AppStorage("form") var form="t2s"
 @AppStorage("boost") var boost=true
 @AppStorage("guard") var guardOn=true
 @AppStorage("gate") var gate=true
 @AppStorage("vad") var vad="v2"
 @AppStorage("punct") var punct=true
 @AppStorage("mode") var mode="off"
 @AppStorage("enable") var enabled=true
 @Published var rules:[Rule]=(try? JSONDecoder().decode([Rule].self,from:UserDefaults.standard.data(forKey:"rules") ?? Data())) ?? [] {didSet{UserDefaults.standard.set(try? JSONEncoder().encode(rules),forKey:"rules")}}
@AppStorage("diag") var diag=false
 @Published var busy=false
 @Published var recording=false
 @Published var raw=""
 @Published var original=""
 @Published var processed=""
 @Published var note=""
 @Published var status="准备就绪"
 @Published var seconds=0.0
@Published var levels=[Double]()
 @Published var history=[String]()
 @Published var hermesDiag=[String]()
 @Published var usageStats=[String:[String:Any]]()
 @Published var lines=[String]()
 @Published var checks=[String]()
 var output:String {enabled ? replaceTerms(processed,rules):processed}
 var cloud:Bool {model=="deepseek"};var live:Bool {stream && !cloud}
 let audio=LabAudio(),pipe=Bridge()
 var clip=[Float](),split=Segmenter(),player:AVAudioPlayer?,parts=[(JSON,Bool)](),pending=0,failed=false,started=Date(),version=0,stats=[String]()
 func confirm(_ title:String,_ msg:String)->Bool {
  let a=NSAlert();a.messageText=title;a.informativeText=msg+"\n仅本次，可能产生费用。";a.addButton(withTitle:"取消");a.addButton(withTitle:"允许本次");return a.runModal() == .alertSecondButtonReturn
 }
 func reset(){version+=1;player?.stop();parts=[];raw="";original="";processed="";note="";checks=[];lines=[];stats=[];levels=[];failed=false;split=Segmenter();pending=0;seconds=Double(clip.count)/16000;started=Date()}
 func clear(){clip=[];reset();status="准备就绪"}
 func refreshUsage(){
  let url=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Matr1X Voice Lab/usage-stats.json")
  guard let data=try? Data(contentsOf:url),let stats=try? JSONSerialization.jsonObject(with:data) as? [String:[String:Any]] else{usageStats=[:];return}
  usageStats=stats
 }
 func refreshHermesDiag(){
  let url=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Matr1X Voice Lab/hermes-diagnostics.json")
  guard let data=try? Data(contentsOf:url),let entries=try? JSONSerialization.jsonObject(with:data) as? [JSON] else {hermesDiag=[];return}
  hermesDiag=entries.map{e in
   let modelName=["large":"Whisper Large V3","turbo":"Whisper Large V3 Turbo","deepseek":"DeepSeek ASR"][e["model"] as? String ?? "large"] ?? (e["model"] as? String ?? "large")
   var head=[e["ts"] as? String ?? "","Hermes 听写 · "+modelName]
   if let lang=e["language"] as? String{head.append(lang=="zh" ? "中文":"英文")}
   if let v=e["seconds"] as? NSNumber{head.append(String(format:"%.1f 秒",v.doubleValue))}
   if let v=e["elapsed"] as? NSNumber{head.append("耗时 "+String(format:"%.2f 秒",v.doubleValue))}
   if let vad=e["vad"] as? [String:Any],let pk=vad["peak"] as? NSNumber{head.append("VAD峰值 "+String(format:"%.0f%%",min(100,pk.doubleValue*100)))}
   var lines=[head.joined(separator:" · ")]
   lines.append("纠错: "+(e["correction"] as? String ?? "未触发"))
   if let raw=e["raw"] as? String, !raw.isEmpty {lines.append("识别: "+raw)}
   if let txt=e["text"] as? String, !txt.isEmpty {lines.append("转写: "+txt)}
   return lines.joined(separator:"\n")
  }
 }
 func start(){
  guard !busy else{return};clear();busy=true;recording=true;status="正在请求麦克风…"
  if live {pipe.send(["op":"warm","model":model]){_ in}}
  audio.start(onSamples:{[weak self] s in self?.receive(s)},onError:{[weak self] msg in
   guard let self,self.recording else{return};self.recording=false;self.audio.stop();self.failed=true;self.status=msg;self.finishIfReady()
  })
 }
 func receive(_ s:[Float]){
  guard recording else{return};let block=Array(s.prefix(1920000-clip.count));clip+=block;seconds=Double(clip.count)/16000;status="正在录音"
  let peak=block.reduce(Float(0)){max($0,abs($1))};levels=Array((levels+[min(1,sqrt(Double(peak))*4.5)]).suffix(96))
  if live {enqueue(split.feed(block,final:false))};if clip.count>=1920000 {stop()}
 }
 func stop(){guard recording else{return};audio.stop();guard recording else{return};recording=false;started=Date();status="正在完成转写…";if live {enqueue(split.feed([],final:true));finishIfReady()}else{whole()}}
 func load(){
  let p=NSOpenPanel();p.allowedContentTypes=[.audio,.movie];guard p.runModal() == .OK,let u=p.url else{return}
  busy=true;status="正在读取音频…";DispatchQueue.global(qos:.userInitiated).async {
   let result=Result{try LabAudio.load(u)};DispatchQueue.main.async {self.busy=false;do{let samples=try result.get();guard !samples.isEmpty,samples.count<=1920000 else{throw LabError("请选择不超过 120 秒的音频")};self.clip=samples;self.retry()}catch{self.status=error.localizedDescription}}
  }
 }
 func retry(){guard !busy,!clip.isEmpty else{return};reset();busy=true;status="正在识别…";if live{enqueue(split.feed(clip,final:true));finishIfReady()}else{whole()}}
 func whole(){
  guard !clip.isEmpty else{busy=false;status="没有录到音频";return}
  var key=""
  if cloud {
   guard confirm("上传这段音频到 DeepSeek ASR？",String(format:"整段 %.1f 秒音频将发给 DeepSeek。",seconds)) else{busy=false;status="未上传，可切回本地重试";return}
   do{key=try Keys.get()}catch{busy=false;status=error.localizedDescription;return}
  }
  enqueue([(clip,false)],key)
 }
 func enqueue(_ chunks:[([Float],Bool)],_ key:String=""){
  for (samples,overlap) in chunks where !samples.isEmpty {
   pending+=1
   let q:JSON=["op":"decode","model":model,"guard":guardOn,"boost":boost,"vad":vad,"gate":gate,"diag":diag,"overlap":overlap,"consent":cloud && !key.isEmpty,"key":key]
   pipe.send(q,LabAudio.wav(samples)){[self] j in
    pending-=1
    if let e=j["error"] as? String {failed=true;status=e}
    else {parts.append((j,overlap));render();if diag {var data=JSON();for k in ["vad","no_speech","language","seconds","elapsed","skipped"]{data[k]=j[k]};if let d=try? JSONSerialization.data(withJSONObject:data,options:.sortedKeys){stats.append(String(decoding:d,as:UTF8.self))}}}
    finishIfReady()
   }
  }
 }
 func render(){
  var text="";var orig="";lines=[]
  for (j,overlap) in parts {let s=(j[form] ?? j["text"]) as? String ?? "";let o=(j["text"] as? String) ?? "";text=joinText(text,s,overlap);orig=joinText(orig,o,overlap);lines.append(s.isEmpty ? "未检测到有效语音":s)}
  raw=text;processed=text;original=orig
 }
 func finishIfReady(){
  guard pending==0,!recording else{return};if failed {busy=false;return}
  if live && guardOn && parts.count>1 && !clip.isEmpty {
   pipe.send(["op":"whole","vad":vad,"boost":boost],LabAudio.wav(clip)){[self] j in
    guard let voice=j["voice"] as? Bool else{status="整段复核失败，请重试";busy=false;return}
    stats.append("整段人声：\(voice)");if !voice {parts=[];render()};complete()
   }
  }else{complete()}
 }
 func complete(){
  busy=false;status=raw.isEmpty ? "未检测到有效语音":String(format:"%d 段 · 等待 %.2f 秒",parts.count,Date().timeIntervalSince(started))
  if diag {
   let modelName=["large":"Whisper Large V3","turbo":"Whisper Large V3 Turbo","deepseek":"DeepSeek ASR"][model] ?? model
   let rec="模型 "+modelName+" · "+vad+" · 纠错: 未触发\n识别: "+original+"\n转写: "+processed+"\n"+stats.joined(separator:"\n")
   history=Array(([rec]+history).prefix(5))
  };process(requestCloud:true)
 }
 func setCorrection(_ label:String){
  guard !history.isEmpty else{return}
  history[0]=history[0].replacingOccurrences(of:"纠错: 未触发",with:"纠错: "+label)
 }
 func edit(_ s:String){parts=[];lines=[];raw=s;process(delay:0.4)}
 func process(delay:Double=0,requestCloud:Bool=false){
  version+=1;let id=version,t=raw;processed=t;note="";checks=[];guard !t.isEmpty else{return}
  DispatchQueue.main.asyncAfter(deadline:.now()+delay){[self] in
   guard id==version else{return}
   func mark(_ s:String){guard id==version else{return};processed=s;guard punct,s.count<=4000 else{return};pipe.send(["op":"punct","text":s]){[self] j in if id==version{processed=j["text"] as? String ?? s;if j["error"] != nil{note+=" 标点不可用"}}}}
   guard mode != "off",t.count<=160 else{if mode != "off"{note="超过 160 字，跳过纠错"};mark(t);return}
   func finish(_ j:JSON){guard id==version else{return};note=(j["note"] ?? j["error"]) as? String ?? "";checks=(j["checks"] as? [JSON] ?? []).map{r in let p=(r["phonetic"] as? [String])?.joined(separator:" → ") ?? "未通过";return "\(r["old"] ?? "") → \(r["new"] ?? "") · \(r["reason"] ?? "") · \(p)"};mark(j["text"] as? String ?? t)}
   if mode=="local"{
    setCorrection("已触发 · 本地 Qwen3")
    note="正在核对读音…";pipe.send(["op":"context","mode":"local","text":t,"key":"","consent":false]){[self] j in finish(j)}
    return
   }
   note="正在本地判断语义…"
   pipe.send(["op":"context","mode":"local","text":t,"key":"","consent":false]){[self] j in
    guard id==version else{return}
    let candidate=(j["text"] as? String) ?? t
    if candidate==t{note="语义通顺，未触发纠错";mark(t);return}
    let providerName = mode=="minimax" ? "MiniMax":"DeepSeek"
    guard requestCloud,self.confirm("发送本句给 "+providerName+" 纠错？",t) else{note="未发送，点击测试本句可授权";mark(t);return}
    do{let key=try Keys.get(mode=="minimax" ? "minimax":"deepseek");self.setCorrection(mode=="minimax" ? "已触发 · MiniMax":"已触发 · DeepSeek");self.note="正在核对读音…";self.pipe.send(["op":"context","mode":self.mode,"text":t,"key":key,"consent":true]){[self] j2 in finish(j2)}}catch{note=error.localizedDescription;mark(t)}
   }
  }
 }
 func play(){if player?.isPlaying==true{player?.stop();return};do{player=try AVAudioPlayer(data:LabAudio.wav(clip));player?.play()}catch{status=error.localizedDescription}}
 func transfer(_ save:Bool){do{
  if save {let p=NSSavePanel();p.nameFieldStringValue="Voice-Lab-rules.json";if p.runModal() == .OK,let url=p.url{try JSONEncoder().encode(rules).write(to:url,options:.atomic)}}
  else {let p=NSOpenPanel();p.allowedContentTypes=[.json];if p.runModal() == .OK,let url=p.url{let d=try Data(contentsOf:url);guard d.count<1000000 else{throw LabError("规则文件过大")};let list=try JSONDecoder().decode([Rule].self,from:d);guard list.count+rules.count<=300,list.allSatisfy({!$0.a.isEmpty && $0.a.count<=160 && $0.b.count<=160}) else{throw LabError("规则无效或超过 300 条")};rules+=list}}
 }catch{status=error.localizedDescription}}
}
