// One same-filesystem replacement boundary, shared by the installer and disposable tests. — GPT-6.1 Sol
import Foundation
func replaceRelayApp(current:URL,candidate:URL,isApplicationRunning:()->Bool,validate:(URL)throws->Void)throws {
    func busy() -> NSError {NSError(domain:"RelayUpdater",code:10,userInfo:[NSLocalizedDescriptionKey:"The relay became active before replacement"])}
    guard !isApplicationRunning() else {throw busy()}
    let manager=FileManager.default
    let temporary=try manager.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:current,create:true)
    defer {try? manager.removeItem(at:temporary)}
    let prepared=temporary.appendingPathComponent("incoming.noindex.app")
    try manager.copyItem(at:candidate,to:prepared)
    try validate(prepared)
    guard !isApplicationRunning() else {throw busy()}
    _=try manager.replaceItemAt(current,withItemAt:prepared,backupItemName:nil,options:.usingNewMetadataOnly)
}
