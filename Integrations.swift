import SwiftUI
import Security
enum KeyCheck:String {
 case valid="密钥有效 · 账户可用",unfunded="密钥有效 · 余额不足",invalid="密钥无效或已失效",unknown="暂时无法验证，请重试",limited="请求过于频繁，请稍后重试",denied="无查询权限"
 static func classify(_ code:Int,_ data:Data?)->Self {
  switch code {
  case 401:return .invalid
  case 402:return .unfunded
  case 403:return .denied
  case 429:return .limited
  case 200:
   if let data,let info=try? JSONDecoder().decode(Balance.self,from:data){return info.is_available ? .valid:.unfunded}
   return .unknown
  default:return .unknown
  }
 }
 struct Balance:Decodable {
  let is_available:Bool
  let balance_infos:[BalanceInfo]?
  var balanceText:String? {
   guard let info=balance_infos?.first,let tb=Double(info.total_balance) else{return nil}
   let symbol=info.currency=="CNY" ? "¥":info.currency+" "
   return String(format:"%@%.2f",symbol,tb)
  }
  struct BalanceInfo:Decodable {let currency:String;let total_balance:String}
 }
}
final class NoRedirect:NSObject,URLSessionTaskDelegate {
 func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
}
final class Links:ObservableObject {
 @Published var key=""
 @Published var feedback="未配置"
 @Published var tint=Color.secondary
 @Published var checking=false
 @Published var mkey=""
 @Published var mfeedback="未配置"
 @Published var mtint=Color.secondary
 @Published var mchecking=false
 @Published var deepseekBalance:String?=nil
 init(){savedStatus();minimaxSavedStatus()}
 func savedStatus(){
  var q=Keys.query();q[kSecReturnAttributes as String]=true
  feedback=SecItemCopyMatching(q as CFDictionary,nil)==errSecSuccess ? "已保存 · 待验证":"未配置";tint = .secondary
 }
 func remove(){do{try Keys.set("");key="";savedStatus()}catch{feedback=error.localizedDescription;tint = .orange}}
 func minimaxSavedStatus(){
  var q=Keys.query("minimax");q[kSecReturnAttributes as String]=true
  mfeedback=SecItemCopyMatching(q as CFDictionary,nil)==errSecSuccess ? "已保存 · 待验证":"未配置";mtint = .secondary
 }
 func minimaxRemove(){do{try Keys.set("",account:"minimax");mkey="";minimaxSavedStatus()}catch{mfeedback=error.localizedDescription;mtint = .orange}}
 func minimaxVerify(){
  let replacing = !mkey.isEmpty
  do {
   let token=try replacing ? mkey.trimmingCharacters(in:.whitespacesAndNewlines):Keys.get("minimax")
   guard !token.isEmpty,token.utf8.allSatisfy({$0>32 && $0<127}) else{throw LabError("密钥格式有误")}
   mchecking=true;mfeedback="正在验证…";mtint = .secondary
   var r=URLRequest(url:URL(string:"https://api.minimax.cn/v1/chat/completions")!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
   r.httpMethod="POST";r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization");r.setValue("application/json",forHTTPHeaderField:"Content-Type")
   r.httpBody=try JSONSerialization.data(withJSONObject:["model":"MiniMax-M3.1-Flash","messages":[["role":"user","content":"hi"]],"max_tokens":1])
   let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
   session.dataTask(with:r){[self] data,response,_ in
    let code=(response as? HTTPURLResponse)?.statusCode ?? 0
    var state:KeyCheck
    switch code {case 200:state = .valid;case 401:state = .invalid;case 402:state = .unfunded;case 403:state = .denied;case 429:state = .limited;default:state = .unknown}
    DispatchQueue.main.async { [self] in
     mchecking=false;mfeedback=state.rawValue;mtint=state == .valid ? .green:.orange
     if replacing {
      guard state == .valid || state == .unfunded else{mfeedback+=" · 未保存";return}
      do{try Keys.set(token,account:"minimax");mkey="";mfeedback+=" · 已保存"}catch{mfeedback=error.localizedDescription;mtint = .orange}
     }
    }
   }.resume();session.finishTasksAndInvalidate()
  }catch{mfeedback=error.localizedDescription;mtint = .orange}
 }
 func verify(){
  let replacing = !key.isEmpty
  do {
   let token=try replacing ? key.trimmingCharacters(in:.whitespacesAndNewlines):Keys.get()
   guard !token.isEmpty,token.utf8.allSatisfy({$0>32 && $0<127}) else{throw LabError("密钥格式有误")}
   checking=true;feedback="正在验证…";tint = .secondary
   var r=URLRequest(url:URL(string:"https://api.deepseek.com/user/balance")!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
   r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
   let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
   session.dataTask(with:r){[self] data,response,_ in
    let code=(response as? HTTPURLResponse)?.statusCode ?? 0
    let state=KeyCheck.classify(code,data)
    var balance:String?=nil
    if let data,let info=try? JSONDecoder().decode(KeyCheck.Balance.self,from:data){balance=info.balanceText}
    DispatchQueue.main.async { [self] in
     checking=false;feedback=state.rawValue;tint=state == .valid ? .green:.orange
     if let balance{deepseekBalance=balance}
     if replacing {
      guard state == .valid || state == .unfunded else{feedback+=" · 未保存";return}
      do{try Keys.set(token);key="";feedback+=" · 已保存"}catch{feedback=error.localizedDescription;tint = .orange}
     }
    }
   }.resume();session.finishTasksAndInvalidate()
  }catch{feedback=error.localizedDescription;tint = .orange}
 }
}
