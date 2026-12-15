import Foundation
@main struct UpdateTests {
 static func main() throws {
    let idle=RelayUpdateSnapshot(known:true,appPresent:true,running:false,busy:false,ownsMute:false,ioActive:false,restorationPending:false)
    precondition(idle.ready)
    for key in 0..<6 {
        var value=idle
        switch key {case 0:value.known=false;case 1:value.running=true;case 2:value.busy=true;case 3:value.ownsMute=true;case 4:value.ioActive=true;default:value.restorationPending=true}
        precondition(!value.ready)
    }
    var resumed=idle;resumed.running=true;precondition(!resumed.ready)
    resumed.running=false;precondition(resumed.ready)
    let root=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("update-fixture-"+UUID().uuidString)
    let manager=FileManager.default;try manager.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? manager.removeItem(at:root)}
    let current=root.appendingPathComponent("Current.app"),candidate=root.appendingPathComponent("Candidate.app")
    for app in [current,candidate]{try manager.createDirectory(at:app,withIntermediateDirectories:true)}
    try Data("old".utf8).write(to:current.appendingPathComponent("version"));try Data("new".utf8).write(to:candidate.appendingPathComponent("version"))
    func requireVersion(_ app:URL,_ expected:String)throws {let found=try String(contentsOf:app.appendingPathComponent("version"),encoding:.utf8);precondition(found==expected)}
    let validate:(URL)throws->Void={try requireVersion($0,"new")}
    do {try replaceRelayApp(current:current,candidate:candidate,isApplicationRunning:{true},validate:validate);preconditionFailure("busy replacement") }catch {}
    try requireVersion(current,"old")
    var checks=0
    do {try replaceRelayApp(current:current,candidate:candidate,isApplicationRunning:{checks+=1;return checks>1},validate:validate);preconditionFailure("resumed replacement") }catch {}
    try requireVersion(current,"old")
    try replaceRelayApp(current:current,candidate:candidate,isApplicationRunning:{false},validate:validate)
    try requireVersion(current,"new")
    print("PASS update hold for running/busy/owned mute/unknown/I/O; recheck on resume; atomic replacement and new-version readback when idle")
 }
}
