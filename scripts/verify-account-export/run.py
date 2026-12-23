#!/usr/bin/env python3
"""Synthetic export tests. No account, network, simulator or real preferences."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
s=(root/'ChordCrack/Services/Auth/AccountDataExporter.swift').read_text()
tests=r'''
@main struct Checks {
 @MainActor static func main() async throws {
 let id=UUID(uuidString:"11111111-1111-4111-8111-111111111111")!
 let identity=AccountExportIdentity(id:id,email:"fixture@example.invalid",username:"fixture")
 func page(_ rows:[[String:Any]],_ range:String?) throws -> AccountExportPage {
   AccountExportPage(data:try JSONSerialization.data(withJSONObject:rows),contentRange:range)
 }
 var checks=0
 func check(_ value:Bool) { precondition(value); checks += 1 }
 func rejected(_ work:() async throws -> String) async {
   do { _ = try await work(); preconditionFailure("Invalid export accepted") }
   catch { checks += 1 }
 }
 let empty = try await AccountDataExporter.make(identity:identity) { _,_,_ in try page([],"*/0") }
 let emptyJSON=try JSONSerialization.jsonObject(with:Data(empty.utf8)) as! [String:Any]
 check((emptyJSON["account_records"] as! [String:Any]).count == 6)
 check((emptyJSON["excluded"] as! [String]).count == 4)
 var requests=0
 let full = try await AccountDataExporter.make(identity:identity) { path,offset,limit in
   guard path.hasPrefix("game_sessions?") else { return try page([],"*/0") }
   precondition(path.contains("user_id=eq.\(id.uuidString.lowercased())") && path.contains("order=id.asc"))
   precondition(limit==500);requests += 1
   let end=min(offset+137,600)
   let rows=(offset..<end).map { ["id":$0,"user_id":id.uuidString,"score":1] as [String:Any] }
   return try page(rows,"\(offset)-\(end-1)/600")
 }
 let parsed=try JSONSerialization.jsonObject(with:Data(full.utf8)) as! [String:Any]
 check(requests==5)
 check(((parsed["account_records"] as! [String:Any])["game_sessions"] as! [[String:Any]]).count==600)
 let row:[[String:Any]]=[["id":id.uuidString]]
 for range in [nil,"*/*","0-0/*","0-0/50001","1-1/1","0-2/1","0-0/-1","0--0/1","-0-0/1","+0-0/1","0-0/+1"] as [String?] {
   await rejected { try await AccountDataExporter.make(identity:identity) { _,_,_ in try page(row,range) } }
 }
 await rejected { try await AccountDataExporter.make(identity:identity) { _,_,_ in try page([["id":"22222222-2222-4222-8222-222222222222"]],"0-0/1") } }
 await rejected { try await AccountDataExporter.make(identity:identity) { _,offset,_ in try page(row,"\(offset)-\(offset)/2") } }
 await rejected { try await AccountDataExporter.make(identity:identity) { _,offset,_ in try page(row,"\(offset)-\(offset)/\(offset == 0 ? 2 : 3)") } }
 await rejected { try await AccountDataExporter.make(identity:identity) { _,_,_ in try page([],"0-0/1") } }
 await rejected { try await AccountDataExporter.make(identity:identity) { _,_,_ in throw CancellationError() } }
 await rejected { try await AccountDataExporter.make(identity:identity) { _,_,_ in try page([["id":id.uuidString,"padding":String(repeating:"x",count:33*1024*1024)]],"0-0/1") } }
 let friends = try await AccountDataExporter.make(identity:identity) { path,_,_ in
   if path.hasPrefix("friends?") { return try page([["id":"friendship-fixture","friend_id":id.uuidString,"user_id":"22222222-2222-4222-8222-222222222222"]],"0-0/1") }
   return try page([],"*/0")
 }
 check(friends.contains("friendship-fixture"))
 func stream(_ count:Int) -> AsyncStream<UInt8> { AsyncStream { c in for _ in 0..<count { c.yield(1) }; c.finish() } }
 let bounded = try await AccountExportTransport.collect(stream(4),maximum:4)
 check(bounded.count == 4)
 do { _ = try await AccountExportTransport.collect(stream(5),maximum:4); preconditionFailure() } catch { checks += 1 }
 var current:UUID? = id
 var request = URLRequest(url:URL(string:"https://example.invalid/export")!)
 request.setValue("Bearer frozen-fixture",forHTTPHeaderField:"Authorization")
 do { _ = try await AccountExportTransport.accountBound(request,owner:id,current:{current}) { r in
   precondition(r.value(forHTTPHeaderField:"Authorization") == "Bearer frozen-fixture")
   await Task.yield(); current=UUID(); return try page([],"*/0")
 }; preconditionFailure("Account change accepted") } catch { checks += 1 }
 var called=false
 do { _ = try await AccountExportTransport.accountBound(request,owner:id,current:{current}) { _ in called=true; return try page([],"*/0") }; preconditionFailure() } catch { checks += 1 }
 check(!called)
 print("\(checks) synthetic export pagination/ownership/scope/failure checks passed; no account or network used")
 }
}
'''
with tempfile.TemporaryDirectory(prefix='chord-export-checks-') as t:
 p=Path(t);(p/'Checks.swift').write_text(s+'\n'+tests)
 subprocess.run(['xcrun','swiftc','-parse-as-library','-module-cache-path',str(p/'cache'),str(p/'Checks.swift'),'-o',str(p/'checks')],check=True)
 subprocess.run([str(p/'checks')],check=True)
