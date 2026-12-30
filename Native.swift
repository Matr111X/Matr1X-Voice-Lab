import SwiftUI
import Darwin
typealias LocalState<T> = SwiftUI.State<T>
let gold=Color(red:0.894,green:0.776,blue:0.525)   // #E4C686
let bgMain=Color(red:0.075,green:0.075,blue:0.075)  // #131313
let panelL=Color(red:0.106,green:0.106,blue:0.106)  // #1B1B1B
let panelR=Color(red:0.165,green:0.153,blue:0.129)  // #2A2721
let goldEdge=Color(red:0.612,green:0.541,blue:0.392)// #9C8A64
let ctrlBg=Color(red:0.14,green:0.14,blue:0.14)     // #242424
func copyText(_ t:String){NSPasteboard.general.clearContents();NSPasteboard.general.setString(t,forType:.string)}
func menubarIcon()->NSImage {
 if let u=Bundle.main.url(forResource:"menubar-icon",withExtension:"png"),let img=NSImage(contentsOf:u){img.isTemplate=true;return img}
 return NSImage(systemSymbolName:"waveform",accessibilityDescription:"Matr1X Voice Lab") ?? NSImage()
}
func logoWhite()->NSImage {
 if let u=Bundle.main.url(forResource:"logo-white",withExtension:"png"),let img=NSImage(contentsOf:u){return img}
 return NSImage(systemSymbolName:"waveform",accessibilityDescription:"Matr1X Voice Lab") ?? NSImage()
}
func appVersion()->String {
 Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1.0"
}
extension Notification.Name { static let resetWave=Notification.Name("lab.resetWave") }
@main struct VoiceNative:App {
 @NSApplicationDelegateAdaptor(Delegate.self) var delegate
 var body:some Scene {
  Window("Matr1X Voice Lab",id:"lab"){
   Desk().focusEffectDisabled().preferredColorScheme(.dark)
  }
  .defaultSize(width:880,height:620)
  .windowStyle(.hiddenTitleBar)
  MenuBarExtra { LabMenu() } label: {
   Image(nsImage:menubarIcon())
  }
 }
}
class Delegate:NSObject,NSApplicationDelegate {
 func applicationDidFinishLaunching(_ n:Notification){signal(SIGPIPE,SIG_IGN);if CommandLine.arguments.count==3 && CommandLine.arguments[1]=="--check" {smoke(CommandLine.arguments[2]);return};LabAudio.prewarm();NSApp.activate(ignoringOtherApps:true); DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }}
 func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
}
struct LabMenu:View {
 @Environment(\.openWindow) private var openWindow
 var body:some View {
  Button{openWindow(id:"lab");NotificationCenter.default.post(name:.resetWave,object:nil);NSApp.activate(ignoringOtherApps:true)}label:{Label("打开 Matr1X Voice Lab",systemImage:"waveform")}
  Divider()
  Button{NSApp.terminate(nil)}label:{Label("退出 Matr1X Voice Lab",systemImage:"power")}
 }
}
struct Desk:View {
 @StateObject var s=Session()
 @StateObject var links=Links()
 @StateObject var mm=ModelManager()
 @LocalState var tab=0
 @LocalState var from=""
 @LocalState var to=""
 @LocalState var apiPage=false
 @LocalState var hoverMic=false
 @LocalState var hoverTest=false
 @LocalState var hoverCopy=false
 @LocalState var hoverIcon:Int = -1
 @LocalState var updateStatus=""
 var title:String {["转写","替换规则","诊断","设置"][tab]}
 var body:some View {
  HStack(spacing:0){
   sidebar.frame(width:220)
   Divider().overlay(Color.white.opacity(0.07))
   content
  }
  .frame(minWidth:871,minHeight:585).background(bgMain)
  .animation(.easeInOut(duration:0.18),value:tab)
  .onReceive(NotificationCenter.default.publisher(for:.resetWave)){_ in s.levels=[] }
  .onAppear{mm.check()}
 }
 var sidebar:some View {
  VStack(alignment:.leading,spacing:0){
   Button{tab=0;s.reset()}label:{
    HStack(spacing:9){
     ZStack{
      RoundedRectangle(cornerRadius:7).fill(panelL)
      Image(nsImage:logoWhite()).resizable().frame(width:20,height:20)
     }.frame(width:30,height:30).overlay(RoundedRectangle(cornerRadius:7).strokeBorder(Color.white.opacity(0.07)))
     VStack(alignment:.leading,spacing:1){
      Text("Matr1X").font(.system(size:15,weight:.bold,design:.rounded)).foregroundStyle(.white)
      Text("Voice Lab").font(.system(size:12,weight:.medium,design:.rounded)).foregroundStyle(gold)
     }
    }.contentShape(Rectangle())
   }.buttonStyle(.plain)
   .padding(.horizontal,14).padding(.top,16).padding(.bottom,14)
   Divider().overlay(Color.white.opacity(0.06))
   VStack(alignment:.leading,spacing:3){
    navItem("转写",0,"waveform")
    navItem("替换规则",1,"arrow.triangle.swap")
    if s.diag {navItem("诊断",2,"chart.bar")}
    navItem("设置",3,"gearshape")
   }
   .padding(.horizontal,8).padding(.vertical,10)
   Spacer(minLength:0)
   VStack(alignment:.leading,spacing:4){
    Button{Task{await checkUpdate()}}label:{
     HStack(spacing:6){
      Text("v\(appVersion())").font(.system(size:12)).foregroundStyle(Color(white:0.5))
      Text("检查更新").font(.system(size:12)).foregroundStyle(gold)
     }.contentShape(Rectangle())
    }.buttonStyle(.plain)
    if !updateStatus.isEmpty {
     Text(updateStatus).font(.system(size:11)).foregroundStyle(Color(white:0.5)).lineLimit(2)
    }
   }
   .padding(.horizontal,14).padding(.bottom,14)
  }
  .background(Color(red:0.093,green:0.093,blue:0.093))
 }
 func navItem(_ t:String,_ i:Int,_ icon:String)->some View {
  Button{tab=i}label:{
   HStack(spacing:9){
    Image(systemName:icon).font(.system(size:15)).frame(width:18)
    Text(t).font(.system(size:15,weight:tab==i ? .semibold:.regular))
   }
   .foregroundStyle(tab==i ? gold:Color(white:0.62))
   .frame(maxWidth:.infinity,alignment:.leading)
   .padding(.horizontal,11).padding(.vertical,8)
   .background(tab==i ? gold.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
   .contentShape(Rectangle())
  }.buttonStyle(.plain).onHover{hov in hoverIcon = hov ? i : -1}
 }
 @MainActor func checkUpdate() async {
  updateStatus = "检查中…"
  guard let url = URL(string:"https://api.github.com/repos/Matr111X/Matr1X-Voice-Lab/releases/latest") else { updateStatus = "检查失败"; return }
  do {
   var req = URLRequest(url:url)
   req.timeoutInterval = 15
   let (data,_) = try await URLSession.shared.data(for:req)
   if let json = try JSONSerialization.jsonObject(with:data) as? [String:Any],
      let tag = json["tag_name"] as? String {
    let latest = tag.replacingOccurrences(of:"v",with:"")
    updateStatus = latest == appVersion() ? "已是最新 v\(appVersion())" : "有新版本 v\(latest)"
   } else {
    updateStatus = "检查失败"
   }
  } catch {
   updateStatus = "检查失败"
  }
 }
 @ViewBuilder var content:some View {
  if tab == 0 {
   studio
  } else {
   ScrollView{
    Group{if tab==1 {rules}else if tab==2 {diagnostics}else{settings}}
     .padding(24)
     .frame(maxWidth:680)
     .frame(maxWidth:.infinity)
   }
  }
 }
 func groupCard(_ title:String,@ViewBuilder _ c:()->some View)->some View {
  VStack(alignment:.leading,spacing:0){
   Text(title).font(.system(size:13,weight:.semibold)).foregroundStyle(gold).padding(.horizontal,16).padding(.vertical,12)
   Divider().overlay(Color.white.opacity(0.05))
   c()
  }
  .background(panelL,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.white.opacity(0.06)))
 }
 func row(_ label:String,@ViewBuilder _ c:()->some View)->some View {
  HStack{Text(label).font(.system(size:14)).foregroundStyle(Color(red:0.84,green:0.82,blue:0.78));Spacer();c()}.padding(.horizontal,16).padding(.vertical,12)
 }
 func sep()->some View {Divider().overlay(Color.white.opacity(0.04)).padding(.leading,18)}
 func subButton(_ t:String,_ act:@escaping ()->Void)->some View {
  Button(t,action:act).buttonStyle(.plain).font(.system(size:13)).foregroundStyle(Color(red:0.81,green:0.79,blue:0.73)).padding(.horizontal,14).padding(.vertical,6).background(ctrlBg,in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color(white:0.2)))
 }
 func goldButton(_ t:String,_ act:@escaping ()->Void)->some View {
  Button(t,action:act).buttonStyle(.plain).font(.system(size:13,weight:.semibold)).foregroundStyle(.black).padding(.horizontal,14).padding(.vertical,6).background(gold,in:RoundedRectangle(cornerRadius:8))
 }
 var studio:some View {
  VStack(spacing:0){
   if !mm.missingModels.isEmpty {
    Spacer(minLength:0)
    VStack(spacing:14){
     Image(systemName:"tray.and.arrow.down").font(.system(size:36)).foregroundStyle(gold)
     Text("需要先下载语音模型").font(.system(size:18,weight:.medium)).foregroundStyle(.white)
     VStack(alignment:.leading,spacing:8){
      ForEach(ModelManager.modelInfo,id:\.key){m in
       HStack(spacing:8){
        Image(systemName:mm.missingModels.contains(m.key) ? "circle" : "checkmark.circle.fill")
         .font(.system(size:13)).foregroundStyle(mm.missingModels.contains(m.key) ? Color(white:0.4) : gold)
        Text(m.name).font(.system(size:13)).foregroundStyle(.white)
        Text((mm.missingModels.contains(m.key) ? "待下载 · " : "已就绪 · ") + m.desc).font(.system(size:11)).foregroundStyle(mm.missingModels.contains(m.key) ? Color(white:0.55) : Color(white:0.4))
        Spacer()
        Text(m.size).font(.system(size:11)).monospacedDigit().foregroundStyle(Color(white:0.5))
       }
      }
     }
     .padding(.horizontal,14).padding(.vertical,12)
     .background(panelL,in:RoundedRectangle(cornerRadius:10))
     .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.white.opacity(0.08)))
     .frame(maxWidth:380)
     if !mm.downloading {
      VStack(alignment:.leading,spacing:6){
       Text("下载源").font(.system(size:12)).foregroundStyle(Color(white:0.5))
       Picker("",selection:$mm.selectedSource){
        ForEach(0..<ModelManager.sources.count,id:\.self){i in
         Text(ModelManager.sources[i].name).tag(i)
        }
       }
       .pickerStyle(.menu)
       .frame(maxWidth:230)
       if ModelManager.sources[mm.selectedSource].prefix=="__CUSTOM__" {
        TextField("镜像前缀，如 https://ghfast.top/",text:$mm.customPrefix)
         .textFieldStyle(.roundedBorder)
         .frame(maxWidth:230)
       }
      }
     }
     if mm.downloading {
      VStack(spacing:8){
       ProgressView(value:mm.progress).tint(gold).frame(maxWidth:300)
       Text(mm.stepText.isEmpty ? "准备下载…" : mm.stepText).font(.system(size:12)).foregroundStyle(Color(white:0.6))
       Text(mm.status).font(.system(size:11)).foregroundStyle(Color(white:0.45))
      }
     } else {
      goldButton("下载模型"){mm.download()}
     }
    }.padding(.horizontal,40)
    Spacer(minLength:0)
   } else {
   Spacer(minLength:20)
   Button{if s.recording{s.stop()}else{s.start()}}label:{
    VStack(spacing:0){
     ZStack{
      Circle().fill(gold.opacity(hoverMic ? 0.36:0.22)).frame(width:104,height:104).blur(radius:15)
      Circle().fill(s.recording ? Color.red:gold).frame(width:70,height:70)
      Image(systemName:s.recording ? "stop.fill":"mic.fill").font(.system(size:28,weight:.medium)).foregroundStyle(.black)
     }
     .contentShape(Circle())
     Text(s.recording ? "停止录音":"开始录音").font(.system(size:19,weight:.medium)).foregroundStyle(.white).padding(.top,14)
    }.contentShape(Rectangle())
   }.buttonStyle(.plain).disabled(s.busy && !s.recording).onHover{hoverMic=$0}
   Waveform(levels:s.levels, recording:s.recording).frame(maxWidth:.infinity).aspectRatio(6.0,contentMode:.fit).padding(.horizontal,32).padding(.top,22)
   Text(String(format:"%02d:%02d.%d s",Int(s.seconds)/60,Int(s.seconds)%60,Int(s.seconds*10)%10)).monospacedDigit().font(.system(size:18)).foregroundStyle(Color(white:0.55)).padding(.top,14)
   Spacer(minLength:24)
   HStack(spacing:16){
    VStack(alignment:.leading,spacing:0){HStack{Text("识别原文").font(.system(size:15,weight:.medium)).foregroundStyle(Color(white:0.75));Spacer();Button("测试本句"){s.process(requestCloud:true)}.buttonStyle(.plain).font(.system(size:14)).foregroundStyle(hoverTest ? gold:Color(white:0.62)).disabled(s.busy || s.raw.isEmpty || s.mode=="off").onHover{hoverTest=$0}}.padding(.horizontal,16).padding(.vertical,10);Divider().overlay(Color.white.opacity(0.08));TextEditor(text:Binding(get:{s.raw},set:{s.edit($0)})).font(.system(size:19)).scrollContentBackground(.hidden).disabled(s.busy).padding(.horizontal,12).padding(.bottom,10).frame(maxWidth:.infinity,maxHeight:.infinity).overlay(alignment:.topLeading){if s.raw.isEmpty{Text("录音后显示识别文本").font(.system(size:14)).foregroundStyle(Color(white:0.28)).padding(.top,6).padding(.leading,15).allowsHitTesting(false)}}}
     .background(panelL,in:RoundedRectangle(cornerRadius:13)).overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.white.opacity(0.06)))
    VStack(alignment:.leading,spacing:0){HStack{Text("最终输出").font(.system(size:15,weight:.medium)).foregroundStyle(Color(white:0.85));Spacer();Button("复制结果"){copyText(s.output)}.buttonStyle(.plain).font(.system(size:14)).foregroundStyle(hoverCopy ? gold:Color(white:0.62)).disabled(s.output.isEmpty).onHover{hoverCopy=$0}}.padding(.horizontal,16).padding(.vertical,10);Divider().overlay(Color.white.opacity(0.08));ScrollView{Text(s.output).font(.system(size:19)).foregroundStyle(.white).textSelection(.enabled).lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.bottom,10)}.frame(maxWidth:.infinity,maxHeight:.infinity).overlay(alignment:.topLeading){if s.output.isEmpty{Text("处理后在此显示最终结果").font(.system(size:14)).foregroundStyle(Color(white:0.28)).padding(.top,6).padding(.leading,15).allowsHitTesting(false)}}}
     .background(panelL,in:RoundedRectangle(cornerRadius:13)).overlay(RoundedRectangle(cornerRadius:13).strokeBorder(s.output.isEmpty ? Color.white.opacity(0.06):goldEdge))
   }.frame(minHeight:120,maxHeight:240).padding(.horizontal,32)
   Spacer(minLength:36)
   }
  }
 }
 @ViewBuilder var settings:some View {
  if apiPage {
   apiManager
  } else {
   VStack(alignment:.leading,spacing:16){
   groupCard("识别"){
   row("模型"){Picker("",selection:$s.model){Text("Large V3").tag("large");Text("Large V3 Turbo").tag("turbo");Text("DeepSeek ASR").tag("deepseek")}.pickerStyle(.menu).labelsHidden()}
   sep()
   row("方式"){Picker("",selection:Binding(get:{s.live},set:{s.stream=$0})){Text("流式分段").tag(true);Text("整段识别").tag(false)}.pickerStyle(.menu).labelsHidden().disabled(s.cloud)}
   sep()
   row("字形"){Picker("",selection:$s.form){Text("简体中文").tag("t2s");Text("繁體中文").tag("s2t");Text("模型原文").tag("text")}.pickerStyle(.menu).labelsHidden().onChange(of:s.form){if !s.parts.isEmpty{s.render();s.process()}}}
  }
  groupCard("语音"){
   row("人声提亮"){Toggle("",isOn:$s.boost).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small)}
   sep()
   row("无人声过滤"){Toggle("",isOn:$s.guardOn).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small)}
   sep()
   row("检测"){Picker("",selection:$s.vad){Text("VAD 2.0").tag("v2");Text("VAD 1.0").tag("v1")}.pickerStyle(.menu).labelsHidden().disabled(!s.guardOn)}
   sep()
   row("幻觉过滤"){Toggle("",isOn:$s.gate).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small).disabled(s.cloud)}
  }
  groupCard("输出"){
   row("智能标点"){Toggle("",isOn:$s.punct).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small).onChange(of:s.punct){s.process()}}
   sep()
   row("应用替换规则"){Toggle("",isOn:$s.enabled).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small)}
   sep()
   row("近音纠错"){Picker("",selection:$s.mode){Text("关闭").tag("off");Text("本地 Qwen3").tag("local");Text("DeepSeek").tag("cloud");Text("MiniMax").tag("minimax")}.pickerStyle(.menu).labelsHidden().onChange(of:s.mode){s.process()}}
   Text("仅按中文拼音、英文音素与重音核验。保留原文供对照。").font(.system(size:12)).foregroundStyle(Color(white:0.45)).padding(.horizontal,18).padding(.bottom,10)
  }
  groupCard("API 管理"){
   Button{apiPage=true}label:{
    HStack{
     Text("管理密钥").font(.system(size:13)).foregroundStyle(Color(white:0.55))
     Spacer()
     Image(systemName:"chevron.right").font(.system(size:12,weight:.semibold)).foregroundStyle(Color(white:0.45))
    }.contentShape(Rectangle())
   }.buttonStyle(.plain).padding(.horizontal,18).padding(.vertical,13)
  }
  groupCard("开发者"){
   row("开发者模式"){Toggle("",isOn:$s.diag).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small)}
   Text("开启后记录诊断、纠错、识别与转写内容（仅本地内存，最近 5 次）。").font(.system(size:12)).foregroundStyle(Color(white:0.45)).padding(.horizontal,16).padding(.bottom,10)
  }
   }
  }
 }
 @ViewBuilder var apiManager:some View {
  VStack(alignment:.leading,spacing:16){
   HStack{
    Button{apiPage=false}label:{HStack(spacing:5){Image(systemName:"chevron.left");Text("返回")}.contentShape(Rectangle())}.buttonStyle(.plain).font(.system(size:14)).foregroundStyle(gold)
    Spacer()
    Text("API 管理").font(.system(size:16,weight:.semibold)).foregroundStyle(.white)
    Spacer()
    Color.clear.frame(width:52,height:1)
   }.padding(.top,4)
   groupCard("DeepSeek API"){
    SecureField("输入 API Key",text:$links.key).textFieldStyle(.plain).onChange(of:links.key){if !links.key.isEmpty{links.feedback="待验证 · 尚未保存";links.tint = .secondary}else if links.feedback.contains("待验证 · 尚未保存"){links.savedStatus()}}.padding(.horizontal,18).padding(.vertical,11)
    sep()
    HStack(alignment:.top){
     VStack(alignment:.leading,spacing:3){
      Text("余额").font(.system(size:12)).foregroundStyle(Color(white:0.5))
      Text(links.deepseekBalance ?? "点「验证」后显示").font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
     }
     Spacer()
     VStack(alignment:.trailing,spacing:3){
      Text("纠错用量 · 计费预估").font(.system(size:12)).foregroundStyle(Color(white:0.5))
      let d=s.usageStats["deepseek"]
      let pt=Double(d?["prompt_tokens"] as? Int ?? 0)
      let ct=Double(d?["completion_tokens"] as? Int ?? 0)
      let req=d?["requests"] as? Int ?? 0
      Text(String(format:"输入 %d · 输出 %d token · %d 次",Int(pt),Int(ct),req)).font(.system(size:12)).foregroundStyle(Color(white:0.7))
      Text(String(format:"预估费用 ≈ ¥%.4f",pt/1_000_000*1.1 + ct/1_000_000*4.3)).font(.system(size:14,weight:.semibold)).foregroundStyle(gold)
     }
    }.padding(.horizontal,18).padding(.vertical,11)
    sep()
    HStack{
     goldButton(links.key.isEmpty ? "验证已存密钥":"保存并验证"){links.verify()}
     subButton("移除"){links.remove()}
     Text(links.feedback).foregroundStyle(links.tint).font(.system(size:12))
     Spacer()
    }.padding(.horizontal,18).padding(.vertical,11)
   }.disabled(links.checking)
   groupCard("MiniMax API"){
    SecureField("输入 API Key",text:$links.mkey).textFieldStyle(.plain).onChange(of:links.mkey){if !links.mkey.isEmpty{links.mfeedback="待验证 · 尚未保存";links.mtint = .secondary}else if links.mfeedback.contains("待验证 · 尚未保存"){links.minimaxSavedStatus()}}.padding(.horizontal,18).padding(.vertical,11)
    sep()
    HStack{
     goldButton(links.mkey.isEmpty ? "验证已存密钥":"保存并验证"){links.minimaxVerify()}
     subButton("移除"){links.minimaxRemove()}
     Text(links.mfeedback).foregroundStyle(links.mtint).font(.system(size:12))
     Spacer()
    }.padding(.horizontal,18).padding(.vertical,11)
   }.disabled(links.mchecking)
  }.onAppear{s.refreshUsage()}
 }
var rules:some View {
  VStack(alignment:.leading,spacing:16){
   HStack{
    Text("按顺序精确替换 · \(s.rules.count) / 300").font(.system(size:13)).foregroundStyle(Color(white:0.55))
    Spacer()
    subButton("导入 JSON"){s.transfer(false)}
    subButton("导出"){s.transfer(true)}
   }
   HStack(spacing:10){
    TextField("原词",text:$from).textFieldStyle(.plain).padding(7).background(ctrlBg,in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color(white:0.2)))
    Text("→").foregroundStyle(Color(white:0.45))
    TextField("替换为",text:$to).textFieldStyle(.plain).padding(7).background(ctrlBg,in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color(white:0.2)))
    goldButton("添加"){s.rules.append(Rule(a:from,b:to,on:true));from="";to=""}.disabled(from.isEmpty || from==to || from.count>160 || to.count>160 || s.rules.count>=300)
   }
   groupCard("词库"){
    ForEach(s.rules.indices,id:\.self){i in
     HStack(spacing:12){
      Toggle("",isOn:$s.rules[i].on).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.small)
      Text(s.rules[i].a).foregroundStyle(Color(red:0.9,green:0.88,blue:0.82))
      Text("→").foregroundStyle(Color(white:0.45))
      Text(s.rules[i].b).foregroundStyle(gold)
      Spacer()
      Button("删除"){s.rules.remove(at:i)}.buttonStyle(.plain).font(.system(size:13)).foregroundStyle(Color(white:0.45))
     }.padding(.horizontal,18).padding(.vertical,11)
     if i < s.rules.count-1 {sep()}
    }
    if s.rules.isEmpty {Text("暂无替换规则。").font(.system(size:13)).foregroundStyle(Color(white:0.45)).padding(18)}
   }
  }
 }
 var diagnostics:some View {
  VStack(alignment:.leading,spacing:16){
   if !s.diag {
    VStack(spacing:12){
     Image(systemName:"hammer").font(.system(size:28)).foregroundStyle(Color(white:0.4))
     Text("开发者模式未开启").font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
     Text("在「设置」中开启开发者模式后，这里会显示诊断记录。").font(.system(size:13)).foregroundStyle(Color(white:0.5))
    }.frame(maxWidth:.infinity,maxHeight:.infinity)
   } else {
    HStack{
     Spacer()
     subButton("刷新"){s.refreshHermesDiag()}
     subButton("复制报告"){copyText([s.history.joined(separator:"\n\n"),s.hermesDiag.joined(separator:"\n")].filter{!$0.isEmpty}.joined(separator:"\n\n"))}
     subButton("清空报告"){s.history=[];s.hermesDiag=[]}
    }
    if !s.history.isEmpty {
     groupCard("本次录音 · 最近 \(s.history.count) 次"){
      ForEach(s.history,id:\.self){h in
       Text(h).font(.system(size:12)).monospaced().foregroundStyle(Color(white:0.72)).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).padding(.vertical,10)
      }
     }
    }
    if !s.hermesDiag.isEmpty {
     groupCard("Hermes 听写 · 最近 \(s.hermesDiag.count) 次"){
      ForEach(s.hermesDiag,id:\.self){h in
       Text(h).font(.system(size:12)).monospaced().foregroundStyle(Color(white:0.72)).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).padding(.vertical,10)
      }
     }
    }
    if s.history.isEmpty && s.hermesDiag.isEmpty {Text("暂无诊断。").font(.system(size:13)).foregroundStyle(Color(white:0.45))}
    Text("诊断、纠错、识别与转写内容，仅本地内存最近 5 次。").font(.system(size:12)).foregroundStyle(Color(white:0.42))
   }
  }.onAppear{s.refreshHermesDiag()}
 }
}
struct Waveform:View {
 let levels:[Double]
 let recording:Bool
 var body:some View {
  GeometryReader{geo in
   let barW:CGFloat = 7
   let sp:CGFloat = 3
   let n = max(10, Int(geo.size.width / (barW + sp)))
   let maxH=geo.size.height
   HStack(spacing:sp){
    ForEach(0..<n,id:\.self){i in
     RoundedRectangle(cornerRadius:barW/2)
      .fill(gold.opacity(recording || !levels.isEmpty ? 1.0:0.35))
      .frame(width:barW,height:barH(i,n,maxH))
    }
   }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
  }
 }
 func barH(_ i:Int,_ n:Int,_ maxH:CGFloat)->CGFloat {
  let diamond=0.06+0.94*pow(0.85,abs(Double(i)-Double(n-1)/2))
  if levels.isEmpty { return max(3,CGFloat(diamond)*maxH) }
  if levels.count < n {
   if i < levels.count { return max(3,CGFloat(levels[i])*maxH) }
   if recording { return max(3,CGFloat(diamond)*maxH) }
   return maxH*0.12
  }
  return max(3,CGFloat(levels[levels.count-n+i])*maxH)
 }
}