// Single, event-driven update owner. Uses Agent Flow's cooperative-quit/wait pattern;
// unlike Agent Flow, this app's protected work is its relay I/O and owned monitor mute. — GPT-6.1 Sol
import AppKit
import CoreAudio
import CryptoKit
import Darwin

final class UpdatePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class RelayUpdater: NSObject, NSApplicationDelegate {
    let root=Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
    var current:URL {root.appendingPathComponent("Scarlett to Headset Relay.app")}
    var candidate:URL {root.appendingPathComponent("Next Build/Scarlett to Headset Relay.app")}
    var receipt:URL {root.appendingPathComponent("update-status.json")}
    let bundleID="com.ethansk.ScarlettEPOSRelay"
    var lockFD:Int32 = -1
    var expectedVersion="",expectedHash=""
    var panel:UpdatePanel?,messageLabel:NSTextField?
    var hidden=false,installing=false,finished=false
    var appInfo:NSRunningApplication?,watchedProcess:AudioObjectID=0
    var observed:[(AudioObjectID,AudioObjectPropertyAddress)]=[]
    var listener:AudioObjectPropertyListenerBlock?
    let notificationQueue=DispatchQueue(label:"com.ethansk.ScarlettEPOSRelay.updater-notifications")
    var quitWatcher:DispatchSourceProcess?
    var installTimer:Timer?,settleTimer:Timer?
    var settleAttempts=0
    var workspaceObservers:[NSObjectProtocol]=[]
    var lastState:[String:Any]=[:]
    var finalBefore:[String:Any]=[:]
    var checking=false

    func applicationDidFinishLaunching(_ notification:Notification) {start()}
    func run(_ tool:String,_ arguments:[String],timeout:Double=8)->(Int32,Data) {
        let p=Process();p.executableURL=URL(fileURLWithPath:tool);p.arguments=arguments
        let pipe=Pipe();p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
        do {try p.run()}catch{return (-1,Data())}
        // Process termination delivery needs the launching thread's run loop on
        // macOS. A semaphore on AppKit's main thread can falsely time out a
        // completed child. waitUntilExit services that run loop; a separate
        // bounded deadline terminates only this read-only child if it stalls.
        let deadline=DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+timeout,execute:deadline)
        p.waitUntilExit();deadline.cancel()
        return (p.terminationStatus,pipe.fileHandleForReading.readDataToEndOfFile())
    }
    func hash(_ app:URL)throws->String {
        let data=try Data(contentsOf:app.appendingPathComponent("Contents/MacOS/ScarlettEPOSRelay"))
        return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
    }
    func validate()throws {
        guard Bundle(url:candidate)?.bundleIdentifier==bundleID,
              Bundle(url:candidate)?.infoDictionary?["CFBundleShortVersionString"] as? String==expectedVersion,
              try hash(candidate)==expectedHash,
              run("/usr/bin/codesign",["--verify","--deep","--strict",candidate.path]).0==0 else {
            throw NSError(domain:"RelayUpdater",code:1,userInfo:[NSLocalizedDescriptionKey:"The staged update changed or its signature is invalid"])
        }
    }
    func write(_ phase:String,_ message:String) {
        let data:[String:Any]=["phase":phase,"message":message,"version":expectedVersion,"ownerPID":ProcessInfo.processInfo.processIdentifier,"updatedAt":ISO8601DateFormatter().string(from:Date()),"observed":lastState]
        if let encoded=try? JSONSerialization.data(withJSONObject:data,options:[.prettyPrinted,.sortedKeys]) {try? encoded.write(to:receipt,options:.atomic)}
        messageLabel?.stringValue=message
    }
    func show(_ message:String) {
        guard !hidden else{return}
        if panel==nil {
            let p=UpdatePanel(contentRect:NSRect(x:0,y:0,width:430,height:112),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            p.isFloatingPanel=true;p.level = .floating;p.backgroundColor=NSColor(calibratedWhite:0.12,alpha:0.97);p.hasShadow=true
            let title=NSTextField(labelWithString:"Scarlett to Headset Relay update");title.font = .boldSystemFont(ofSize:13);title.textColor = .white;title.frame=NSRect(x:18,y:80,width:392,height:18)
            let label=NSTextField(wrappingLabelWithString:message);label.font = .systemFont(ofSize:12);label.textColor = .white;label.frame=NSRect(x:18,y:36,width:392,height:36)
            let hide=NSButton(title:"Hide",target:self,action:#selector(hideNotice));hide.frame=NSRect(x:286,y:8,width:55,height:24)
            let cancel=NSButton(title:"Cancel update",target:self,action:#selector(cancelUpdate));cancel.frame=NSRect(x:339,y:8,width:82,height:24)
            for view in [title,label,hide,cancel]{p.contentView?.addSubview(view)}
            if let screen=NSScreen.screens.first(where:{$0.localizedName=="Built-in Retina Display"}) ?? NSScreen.main {
                p.setFrameOrigin(NSPoint(x:screen.visibleFrame.maxX-454,y:screen.visibleFrame.minY+78))
            }
            panel=p;messageLabel=label;p.orderFrontRegardless()
        }
        messageLabel?.stringValue=message
    }
    @objc func hideNotice(){hidden=true;panel?.orderOut(nil)}
    @objc func cancelUpdate(){finish("cancelled","Update cancelled; the running relay was left unchanged")}
    func scalar(_ id:AudioObjectID,_ key:AudioObjectPropertySelector)->UInt32? {
        var address=AudioObjectPropertyAddress(mSelector:key,mScope:kAudioObjectPropertyScopeGlobal,mElement:0),value:UInt32=0,size=UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id,&address,0,nil,&size,&value)==0 ? value:nil
    }
    func processObject(_ pid:pid_t)->(Bool,AudioObjectID) {
        var address=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyProcessObjectList,mScope:kAudioObjectPropertyScopeGlobal,mElement:0),size:UInt32=0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),&address,0,nil,&size)==0 else{return(false,0)}
        var ids=[AudioObjectID](repeating:0,count:Int(size)/4)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,0,nil,&size,&ids)==0 else{return(false,0)}
        return(true,ids.first{scalar($0,kAudioProcessPropertyPID)==UInt32(pid)} ?? 0)
    }
    func snapshot()->RelayUpdateSnapshot {
        let apps=NSWorkspace.shared.runningApplications.filter{$0.bundleIdentifier==bundleID}
        guard apps.count<=1,apps.first?.bundleURL?.standardizedFileURL==current.standardizedFileURL || apps.isEmpty else {
            lastState=["identity":"unexpected app instance"];return .init(known:false,appPresent:true,running:true,busy:true,ownsMute:true,ioActive:true,restorationPending:true)
        }
        appInfo=apps.first
        guard let app=appInfo else {lastState=["appPresent":false];return .init(known:true,appPresent:false,running:false,busy:false,ownsMute:false,ioActive:false,restorationPending:false)}
        let result=run(root.appendingPathComponent("relayctl").path,["status"],timeout:3)
        guard result.0==0,let state=(try? JSONSerialization.jsonObject(with:result.1)) as? [String:Any],state["ok"] as? Bool==true,
              let running=state["running"] as? Bool,let busy=state["busy"] as? Bool,let owned=state["ownsMonitorMute"] as? Bool else {
            lastState=["appPresent":true,"statusKnown":false,"statusExitCode":result.0,"statusBytes":result.1.count];return .init(known:false,appPresent:true,running:true,busy:true,ownsMute:true,ioActive:true,restorationPending:true)
        }
        lastState=state
        let (known,object)=processObject(app.processIdentifier)
        watchProcess(object)
        let flags=object==0 ? [UInt32?(0),UInt32?(0),UInt32?(0)] : [scalar(object,kAudioProcessPropertyIsRunning),scalar(object,kAudioProcessPropertyIsRunningInput),scalar(object,kAudioProcessPropertyIsRunningOutput)]
        return .init(known:known && flags.allSatisfy{$0 != nil},appPresent:true,running:running,busy:busy,ownsMute:owned,ioActive:flags.contains{$0 != nil && $0! != 0},restorationPending:state["state"] as? String=="restoration_required")
    }
    func watch(_ object:AudioObjectID,_ selector:AudioObjectPropertySelector) {
        guard let listener=listener else{return}
        var address=AudioObjectPropertyAddress(mSelector:selector,mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
        if AudioObjectAddPropertyListenerBlock(object,&address,notificationQueue,listener)==0 {observed.append((object,address))}
    }
    func watchProcess(_ object:AudioObjectID) {
        guard object != watchedProcess else{return};watchedProcess=object
        if object != 0 {for key in [kAudioProcessPropertyIsRunning,kAudioProcessPropertyIsRunningInput,kAudioProcessPropertyIsRunningOutput]{watch(object,key)}}
    }
    func start() {
        let lock=root.deletingLastPathComponent().appendingPathComponent("work/relay-update.lock").path
        lockFD=Darwin.open(lock,O_CREAT|O_RDWR,0o600)
        guard lockFD>=0,flock(lockFD,LOCK_EX|LOCK_NB)==0 else {NSApp.terminate(nil);return}
        guard let version=Bundle(url:candidate)?.infoDictionary?["CFBundleShortVersionString"] as? String,
              let digest=try? hash(candidate) else {finish("error","No valid staged relay update is available");return}
        expectedVersion=version;expectedHash=digest
        do {try validate()}catch{finish("error",error.localizedDescription);return}
        // Return to HAL before readiness checks add or remove any listeners.
        listener={ [weak self] _,_ in DispatchQueue.main.async {self?.check()} }
        watch(AudioObjectID(kAudioObjectSystemObject),kAudioHardwarePropertyProcessObjectList)
        for name in [NSWorkspace.didTerminateApplicationNotification,NSWorkspace.didLaunchApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:name,object:nil,queue:.main){[weak self] note in
                guard let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,app.bundleIdentifier==self?.bundleID else{return};self?.check()
            })
        }
        Timer.scheduledTimer(withTimeInterval:86400,repeats:false){[weak self]_ in self?.finish("expired","Update waiting expired; the running app was left unchanged")}
        check()
    }
    func check() {
        guard !finished && !installing && !checking else{return}
        checking=true;defer{checking=false}
        let state=snapshot()
        if !state.ready {
            installTimer?.invalidate();installTimer=nil
            write("waiting",state.waitingReason);show(state.waitingReason)
            // A stop notification can precede the app's final busy=false receipt.
            // Retry only that bounded transition, never poll throughout playback.
            if state.known && !state.running && !state.ioActive && settleAttempts<50 {
                settleAttempts += 1;settleTimer?.invalidate();settleTimer=Timer.scheduledTimer(withTimeInterval:0.2,repeats:false){[weak self]_ in self?.check()}
            }
            return
        }
        settleAttempts=0;settleTimer?.invalidate();settleTimer=nil
        guard installTimer==nil else{return}
        write("ready","Relay is idle. Installing the update in 5 seconds…");show("Relay is idle. Installing the update in 5 seconds…")
        installTimer=Timer.scheduledTimer(withTimeInterval:5,repeats:false){[weak self]_ in self?.attempt()}
    }
    func attempt() {
        installTimer=nil
        do {try validate()}catch{finish("error",error.localizedDescription);return}
        let state=snapshot();guard state.ready else{check();return}
        finalBefore=lastState;installing=true;write("installing","Installing the relay update…");show("Installing the relay update…")
        guard let app=appInfo else{replace();return}
        let pid=app.processIdentifier
        let watcher=DispatchSource.makeProcessSource(identifier:pid,eventMask:.exit,queue:.main)
        watcher.setEventHandler{[weak self] in self?.quitWatcher?.cancel();self?.quitWatcher=nil;self?.replace()};quitWatcher=watcher;watcher.resume()
        // Fresh readback is immediately followed by normal cooperative termination.
        // The app's busy veto remains authoritative; there is no force quit or Stop.
        guard app.terminate() else {watcher.cancel();quitWatcher=nil;installing=false;check();return}
        Timer.scheduledTimer(withTimeInterval:3,repeats:false){[weak self] _ in
            guard let self=self,self.installing,self.quitWatcher != nil else{return}
            self.quitWatcher?.cancel();self.quitWatcher=nil;self.installing=false;self.check()
        }
    }
    func replace() {
        guard !finished else{return}
        guard NSWorkspace.shared.runningApplications.allSatisfy({$0.bundleIdentifier != bundleID}) else {installing=false;check();return}
        do {
            try validate()
            let manager=FileManager.default
            try replaceRelayApp(current:current,candidate:candidate,isApplicationRunning:{NSWorkspace.shared.runningApplications.contains{$0.bundleIdentifier==self.bundleID}},validate:{prepared in
                guard self.run("/usr/bin/codesign",["--verify","--deep","--strict",prepared.path]).0==0 else{throw NSError(domain:"RelayUpdater",code:2,userInfo:[NSLocalizedDescriptionKey:"Prepared update signature failed"])}
            })
            let helper=try Data(contentsOf:root.appendingPathComponent("Next Build/relayctl"));try helper.write(to:root.appendingPathComponent("relayctl"),options:.atomic)
            try manager.setAttributes([.posixPermissions:0o755],ofItemAtPath:root.appendingPathComponent("relayctl").path)
            guard run("/usr/bin/codesign",["--verify","--deep","--strict",current.path]).0==0,
                  run("/usr/bin/open",["-g",current.path,"--args","--background"]).0==0 else{throw NSError(domain:"RelayUpdater",code:3,userInfo:[NSLocalizedDescriptionKey:"Installed update could not be verified or launched"])}
            verifyLaunch(attempt:0)
        }catch{finish("error",error.localizedDescription)}
    }
    func verifyLaunch(attempt:Int) {
        let state=snapshot()
        if state.known && lastState["version"] as? String==expectedVersion && state.appPresent && state.ready {
            let settingsMatch=["gainDB","preferredMuteMonitors"].allSatisfy { key in
                guard let before=finalBefore[key] as? NSObject,let after=lastState[key] as? NSObject else{return true};return before==after
            }
            let permissions=lastState["inputAccess"] as? Bool==true && lastState["accessibilityAccess"] as? Bool==true
            let previousLogin=(finalBefore["launchAtLogin"] as? [String:Any])?["enabled"] as? Bool
            let currentLogin=(lastState["launchAtLogin"] as? [String:Any])?["enabled"] as? Bool
            let loginMatches=previousLogin==nil || previousLogin==currentLogin
            finish("installed",settingsMatch && permissions && loginMatches ? "Installed \(expectedVersion). Settings preserved; relay stopped." : "Installed \(expectedVersion). Check the recorded settings or permission status.")
        }else if attempt<25 {Timer.scheduledTimer(withTimeInterval:0.2,repeats:false){[weak self]_ in self?.verifyLaunch(attempt:attempt+1)}}
        else{finish("error","Update installed, but runtime readback was not confirmed")}
    }
    func finish(_ phase:String,_ message:String) {
        guard !finished else{return};finished=true;write(phase,message);show(message)
        installTimer?.invalidate();settleTimer?.invalidate();quitWatcher?.cancel()
        if let listener=listener {for (object,var address) in observed{AudioObjectRemovePropertyListenerBlock(object,&address,notificationQueue,listener)}}
        for observer in workspaceObservers{NSWorkspace.shared.notificationCenter.removeObserver(observer)}
        Timer.scheduledTimer(withTimeInterval:2,repeats:false){_ in NSApp.terminate(nil)}
    }
}
@main struct RelayUpdateMain {
    static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        let owner=RelayUpdater()
        if CommandLine.arguments.contains("--check") {
            // Exercise the same AppKit run-loop context as the real updater.
            DispatchQueue.main.async {
                let state=owner.snapshot();print(state.ready ? "Ready: relay is idle" : state.waitingReason)
                exit(state.ready ? 0:1)
            }
            app.run();return
        }
        guard CommandLine.arguments.contains("--apply") || CommandLine.arguments.contains("--defer") else {fputs("Use --apply, --defer or --check\n",stderr);return}
        app.delegate=owner;app.run();withExtendedLifetime(owner){}
    }
}
