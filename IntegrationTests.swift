import Foundation
@main struct Tests { static func main(){
 precondition(KeyCheck.classify(200,Data("{\"is_available\":true}".utf8)) == .valid)
 precondition(KeyCheck.classify(200,Data("{\"is_available\":false}".utf8)) == .unfunded)
 precondition(KeyCheck.classify(401,nil) == .invalid)
 precondition(KeyCheck.classify(200,nil) == .unknown)
 precondition(KeyCheck.classify(429,nil) == .limited)
 print("key check OK")
}}
