import Foundation
@main struct Checks {
 static func main() throws {
  precondition(joinText("用 Python 调用", "Python 调用 API",true)=="用 Python 调用 API")
  precondition(joinText("test", "test",false)=="test test")
  precondition(joinText("hello world", "hello world! Next",true)=="hello world Next")
  precondition(replaceTerms("API API",[Rule(a:"API",b:"SDK",on:true)])=="SDK SDK")
  precondition(replaceTerms("API",[Rule(a:"API",b:"SDK",on:false)])=="API")
  print("stitch and rules OK")
 }
}
