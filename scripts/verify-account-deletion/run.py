#!/usr/bin/env python3
"""Compile and exercise the real receipt validator without networking or accounts."""
from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[2]
s=(root/'ChordCrack/Services/Auth/AccountDeletion.swift').read_text().split('@MainActor')[0]
s=s.replace('import AuthenticationServices\n','').replace('import UIKit\n','')
tests=r'''
let own = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
func valid(_ changes: [String:Any] = [:], apple: Bool = false) -> Bool {
 var d: [String:Any] = ["user_id":own,"status":"deleted","auth_deleted":true,"data_deleted":true,"apple_revoked":"not_required"]
 for (k,v) in changes { d[k]=v }
 let data=try! JSONSerialization.data(withJSONObject:d)
 return (try? JSONDecoder().decode(AccountDeletionReceipt.self,from:data))?.confirms(userID:own,requiresAppleRevocation:apple) ?? false
}
var n=0
func check(_ yes:Bool) { precondition(yes); n += 1 }
check(valid()); check(valid(["apple_revoked":true],apple:true)); check(!valid(apple:true))
check(!valid(["user_id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"]))
check(!valid(["user_id":"not-an-id"]))
check(!valid(["status":"pending"]))
check(!valid(["auth_deleted":false])); check(!valid(["data_deleted":false]))
check(!valid(["apple_revoked":false])); check(!valid(["apple_revoked":"pending"]))
check(!valid(["apple_revoked":NSNull()])); check(!valid(["auth_deleted":"true"]))
check(valid(["user_id":own.uppercased()])); check(!valid(["status":NSNull()]))
let gate = AuthMutationGate()
check(gate.begin())
// The active deletion spans suspension; all competing auth entrypoints are denied.
DispatchQueue.concurrentPerform(iterations: 100) { _ in precondition(!gate.begin()) }
check(!gate.begin()); gate.end(); check(gate.begin()); gate.end()
var request = URLRequest(url: URL(string:"https://example.invalid/delete")!)
request.httpMethod = "POST"; request.setValue("Bearer synthetic-fixed",forHTTPHeaderField:"Authorization")
request.httpBody = Data("synthetic".utf8)
var requests: [URLRequest] = []
let recovered = try await AccountDeletionTransport.send(request, using: { incoming in
 requests.append(incoming)
 if requests.count == 1 { throw URLError(.networkConnectionLost) }
 return (Data(), HTTPURLResponse(url: incoming.url!, statusCode:200,httpVersion:nil,headerFields:nil)!)
})
check(requests.count == 2 && requests[0] == requests[1]); check((recovered.1 as? HTTPURLResponse)?.statusCode == 200)
requests=[]
_ = try await AccountDeletionTransport.send(request, using: { incoming in
 requests.append(incoming)
 return (Data(),HTTPURLResponse(url:incoming.url!,statusCode:503,httpVersion:nil,headerFields:nil)!)
})
check(requests.count == 2 && requests[0] == requests[1])
requests=[]
_ = try await AccountDeletionTransport.send(request, using: { incoming in
 requests.append(incoming)
 return (Data(),HTTPURLResponse(url:incoming.url!,statusCode:401,httpVersion:nil,headerFields:nil)!)
})
check(requests.count == 1)
requests=[]
do { _ = try await AccountDeletionTransport.send(request, using: { incoming in
 requests.append(incoming); throw CancellationError()
}); preconditionFailure("Cancellation swallowed") } catch is CancellationError {}
check(requests.count == 1)
print("\(n) receipt/gate/transport checks passed; no account, network or deletion used.")
'''
with tempfile.TemporaryDirectory(prefix='chord-delete-validation-') as d:
 p=Path(d); (p/'main.swift').write_text(s+'\n'+tests)
 subprocess.run(['xcrun','swiftc','-module-cache-path',str(p/'cache'),str(p/'main.swift'),'-o',str(p/'test')],check=True)
 subprocess.run([str(p/'test')],check=True)
