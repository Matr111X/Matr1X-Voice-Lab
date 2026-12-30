import Foundation
import Security
struct Rule: Codable { var a,b:String; var on:Bool }
func replaceTerms(_ input:String,_ rules:[Rule])->String {
 var s=input
 for r in rules where r.on && !r.a.isEmpty {
  let parts=s.components(separatedBy:r.a)
  if s.utf16.count + (parts.count-1)*(r.b.utf16.count-r.a.utf16.count) <= 40000 {s=parts.joined(separator:r.b)}
 }
 return s
}
func joinText(_ left:String,_ right:String,_ overlap:Bool)->String {
 let a=left.trimmingCharacters(in:.whitespacesAndNewlines)
 var b=right.trimmingCharacters(in:.whitespacesAndNewlines)
 if overlap {
  let rx=try! NSRegularExpression(pattern:"[a-zA-Z0-9']+|[㐀-鿿]")
  func tokens(_ s:String)->[(String,Int)] { rx.matches(in:s,range:NSRange(location:0,length:s.utf16.count)).map{((s as NSString).substring(with:$0.range).lowercased(),NSMaxRange($0.range))} }
  let l=tokens(a),r=tokens(b)
  for k in stride(from:min(6,l.count,r.count),through:2,by:-1) {
   if l.suffix(k).map({$0.0})==r.prefix(k).map({$0.0}) {
    b=(b as NSString).substring(from:r[k-1].1).replacingOccurrences(of:"^[，,。.!！?？]+",with:"",options:.regularExpression);break
   }
  }
 }
 let space=a.range(of:"[a-zA-Z0-9.,!?]$",options:.regularExpression) != nil && b.range(of:"^[a-zA-Z0-9]",options:.regularExpression) != nil
 return a+(space ? " ":"")+b
}
struct LabError: LocalizedError { let message:String; init(_ s:String){message=s};var errorDescription:String? {message} }
enum Keys {
 static func query(_ account:String="deepseek")->[String:Any]{[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"com.matr1x.voicelab.native",kSecAttrAccount as String:account]}
 static func set(_ key:String,account:String="deepseek")throws {
  let q=query(account)
  let data=[kSecValueData as String:Data(key.utf8)]
  var status=key.isEmpty ? SecItemDelete(q as CFDictionary):SecItemUpdate(q as CFDictionary,data as CFDictionary)
  if status==errSecItemNotFound {status=key.isEmpty ? errSecSuccess:SecItemAdd(q.merging(data){$1} as CFDictionary,nil)}
  if status != errSecSuccess {throw LabError("钥匙串写入失败：\(status)")}
 }
 static func get(_ account:String="deepseek")throws->String {
  var q=query(account); q[kSecReturnData as String]=true;var result:CFTypeRef?
  guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data,let s=String(data:data,encoding:.utf8),!s.isEmpty else {throw LabError("请先在设置中保存 "+(account=="minimax" ? "MiniMax":"DeepSeek")+" 密钥")};return s
 }
}
typealias JSON=[String:Any]
final class Bridge {
 private let queue=DispatchQueue(label:"lab.pipe",qos:.userInitiated)
 private var child:Process?,input:FileHandle?,output:FileHandle?
 private func start()throws {
  if child?.isRunning==true{return}
  let p=Process(),i=Pipe(),o=Pipe(),r=Bundle.main.resourceURL!
  p.executableURL=r.appendingPathComponent("runtime/bin/python3.12")
  p.arguments=["-I","-B","-u",r.appendingPathComponent("app/engine.py").path]
  p.environment=ProcessInfo.processInfo.environment.merging(["HF_HUB_OFFLINE":"1","TOKENIZERS_PARALLELISM":"false"]){$1}
  p.standardInput=i;p.standardOutput=o;p.standardError=FileHandle.nullDevice
  try p.run();child=p;input=i.fileHandleForWriting;output=o.fileHandleForReading
 }
 func send(_ request:JSON,_ audio:Data=Data(),_ done:@escaping (JSON)->Void) {
  queue.async { [self] in
   var reply:JSON
   do {
    try start();var q=request;q["n"]=audio.count
    var d=try JSONSerialization.data(withJSONObject:q);d.append(10);d.append(audio)
    let proc=child!;let timer=DispatchWorkItem {if proc.isRunning{proc.terminate()}}
    DispatchQueue.global().asyncAfter(deadline:.now()+180,execute:timer);defer{timer.cancel()}
    try input!.write(contentsOf:d);var buf=Data()
    while buf.last != 10 {
     let chunk=output!.availableData;guard !chunk.isEmpty,buf.count<2000000 else {throw LabError("引擎中断，请重试")};buf.append(chunk)
    }
    guard let obj=try JSONSerialization.jsonObject(with:buf) as? JSON else{throw LabError("引擎响应异常")};reply=obj
   }catch{if child?.isRunning==true{child?.terminate()};child=nil;reply=["error":error.localizedDescription]}
   let result=reply;DispatchQueue.main.async {done(result)}
  }
 }
}
