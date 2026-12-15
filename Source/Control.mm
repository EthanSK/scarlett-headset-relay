// Implements acknowledged idempotent commands without keyboard shortcuts, global routes or blind toggles. — GPT-6.1 Sol
#include "Control.hpp"
#include "Gain.hpp"
#include <iostream>
#include <cstring>
#include <chrono>

NSString *controlDirectory() {
#ifdef RELAY_CONTROL_TEST
    // Test binaries alone use a private socket; production never accepts an environment override.
    NSString *path=NSProcessInfo.processInfo.environment[@"RELAY_TEST_CONTROL_DIRECTORY"];
    if(![path hasPrefix:@"/tmp/sr-"]){std::cerr<<"A private test socket directory is required\n";std::abort();}
    return path;
#else
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/ScarlettEPOSRelay"];
#endif
}
static std::string socketPath() {return [[controlDirectory() stringByAppendingPathComponent:@"control.sock"] UTF8String];}
static bool prepareDirectory() {
    NSString *path=controlDirectory();struct stat st{};
    if(lstat(path.fileSystemRepresentation,&st)==0)return S_ISDIR(st.st_mode) && st.st_uid==getuid() && (st.st_mode&077)==0;
    return mkdir(path.fileSystemRepresentation,0700)==0;
}
static int connectControl() {
    int fd=::socket(AF_UNIX,SOCK_STREAM,0);if(fd<0)return -1;
    sockaddr_un addr{};addr.sun_family=AF_UNIX;auto path=socketPath();
    if(path.size()>=sizeof(addr.sun_path)) {close(fd);return -1;}
    strlcpy(addr.sun_path,path.c_str(),sizeof(addr.sun_path));
    if(connect(fd,reinterpret_cast<sockaddr*>(&addr),sizeof(addr))!=0) {close(fd);return -1;}
    uid_t uid;gid_t gid;if(getpeereid(fd,&uid,&gid)!=0 || uid!=getuid()) {close(fd);return -1;}
    timeval timeout{12,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    int yes=1;setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));return fd;
}
NSDictionary *sendControlRequest(NSDictionary *request) {
    int fd=connectControl();if(fd<0)return nil;
    NSData *data=[NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
    NSMutableData *packet=[data mutableCopy];[packet appendBytes:"\n" length:1];
    const char *bytes=(const char*)packet.bytes;size_t remaining=packet.length;
    while(remaining) {ssize_t n=write(fd,bytes,remaining);if(n<=0) {close(fd);return @{@"ok":@NO,@"state":@"error",@"message":@"Command send failed"};}bytes+=n;remaining-=n;}
    NSMutableData *response=[NSMutableData data];char buffer[1024];
    while(response.length<16384) {ssize_t n=read(fd,buffer,sizeof(buffer));if(n<=0)break;[response appendBytes:buffer length:n];if(memchr(buffer,'\n',n))break;}
    close(fd);
    id parsed=[NSJSONSerialization JSONObjectWithData:response options:0 error:nil];
    return [parsed isKindOfClass:NSDictionary.class]?parsed:@{@"ok":@NO,@"state":@"unknown",@"message":@"Command result unavailable; run status before retrying"};
}
bool ControlServer::start(CommandHandler callback) {
    if(!prepareDirectory())return false;
    auto lockPath=[controlDirectory() stringByAppendingPathComponent:@"control.lock"];
    lockFD=open(lockPath.fileSystemRepresentation,O_CREAT|O_RDWR|O_NOFOLLOW,0600);
    if(lockFD<0 || flock(lockFD,LOCK_EX|LOCK_NB)!=0) {if(lockFD>=0)close(lockFD);lockFD=-1;return false;}
    auto path=socketPath();struct stat st{};
    if(lstat(path.c_str(),&st)==0 && (!S_ISSOCK(st.st_mode) || st.st_uid!=getuid())) {stop();return false;}
    unlink(path.c_str());
    int fd=::socket(AF_UNIX,SOCK_STREAM,0);if(fd<0) {stop();return false;}
    sockaddr_un addr{};addr.sun_family=AF_UNIX;
    if(path.size()>=sizeof(addr.sun_path)) {close(fd);stop();return false;}
    strlcpy(addr.sun_path,path.c_str(),sizeof(addr.sun_path));
    if(bind(fd,reinterpret_cast<sockaddr*>(&addr),sizeof(addr))!=0 || chmod(path.c_str(),0600)!=0 || listen(fd,8)!=0) {close(fd);stop();return false;}
    handler=[callback copy];CFSocketContext context{0,this,nullptr,nullptr,nullptr};
    socket=CFSocketCreateWithNative(nullptr,fd,kCFSocketAcceptCallBack,acceptCallback,&context);
    if(!socket) {close(fd);stop();return false;}
    runloopSource=CFSocketCreateRunLoopSource(nullptr,socket,0);CFRunLoopAddSource(CFRunLoopGetMain(),runloopSource,kCFRunLoopCommonModes);return true;
}
void ControlServer::stop() {
    if(runloopSource) {CFRunLoopRemoveSource(CFRunLoopGetMain(),runloopSource,kCFRunLoopCommonModes);CFRelease(runloopSource);runloopSource=nullptr;}
    if(socket) {CFSocketInvalidate(socket);CFRelease(socket);socket=nullptr;}
    if(lockFD>=0) {unlink(socketPath().c_str());flock(lockFD,LOCK_UN);close(lockFD);lockFD=-1;}
}
void ControlServer::acceptCallback(CFSocketRef,CFSocketCallBackType,CFDataRef,const void *data,void *info) {
    int fd=*static_cast<const int*>(data);auto *server=static_cast<ControlServer*>(info);
    uid_t uid;gid_t gid;if(getpeereid(fd,&uid,&gid)!=0 || uid!=getuid()) {close(fd);return;}
    auto callback=server->handler;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @autoreleasepool {
            timeval timeout{2,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));
            int yes=1;setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));
            char bytes[4096];size_t used=0;
            while(used<sizeof(bytes)) {auto count=read(fd,bytes+used,sizeof(bytes)-used);if(count<=0)break;used+=count;if(memchr(bytes,'\n',used))break;}
            NSData *payload=[NSData dataWithBytes:bytes length:used];id parsed=[NSJSONSerialization JSONObjectWithData:payload options:0 error:nil];
            if(![parsed isKindOfClass:NSDictionary.class]) {close(fd);return;}
            dispatch_async(dispatch_get_main_queue(),^{callback(parsed,^(NSDictionary *result){
                NSData *body=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:nil];NSMutableData *packet=[body mutableCopy];[packet appendBytes:"\n" length:1];
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
                    const char *p=(const char*)packet.bytes;size_t remaining=packet.length;
                    while(remaining) {auto count=write(fd,p,remaining);if(count<=0)break;p+=count;remaining-=count;}close(fd);
                });
            });});
        }
    });
}
int runControlCommand(NSString *command,NSNumber *startMuteOverride,NSNumber *gainDB,bool dryRun,NSNumber *muteChoice,NSString *destination) {
    const bool starts=[command isEqualToString:@"start"];
    if(![@[@"start",@"stop",@"status",@"verify",@"monitor-status",@"gain",@"mute",@"destination"] containsObject:command]) {std::cerr<<"Use --command start [--mute-monitors | --no-mute-monitors] | stop | status | verify | monitor-status | gain dB [--dry-run] | mute on|off\n";return 64;}
    if(startMuteOverride && !starts) {std::cerr<<"Monitor override flags are only valid with start\n";return 64;}
    const bool changesMute=[command isEqualToString:@"mute"];
    if(changesMute && !muteChoice)return 64;
    const bool changesGain=[command isEqualToString:@"gain"];
    if(changesGain && (!gainDB || !RelayGain::isValid(gainDB.doubleValue))) {std::cerr<<"Gain must be a finite number from -24 to +50 dB\n";return 64;}
    if(dryRun && !changesGain) {std::cerr<<"--dry-run is only valid with gain\n";return 64;}
    if(dryRun) {std::cout<<"{\"ok\":true,\"state\":\"validated\",\"gainDB\":"<<gainDB.doubleValue<<",\"sent\":false}\n";return 0;}
    NSMutableDictionary *request=[(changesMute?@{@"command":command,@"enabled":muteChoice}:changesGain?@{@"command":command,@"gainDB":gainDB}:@{@"command":command}) mutableCopy];
    if(starts && startMuteOverride)request[@"muteMonitors"]=startMuteOverride;
    if(destination)request[@"destination"]=destination;
    auto result=sendControlRequest(request);
    if(!result && starts) {
        if(!prepareDirectory()) {std::cerr<<"Private control directory is unavailable\n";return 1;}
        // Listen for the app's socket creation while NSWorkspace launches it in the background; no timed padding.
        int directory=open(controlDirectory().fileSystemRepresentation,O_EVTONLY);int queue=kqueue();
        if(directory<0 || queue<0) {if(directory>=0)close(directory);if(queue>=0)close(queue);return 1;}
        struct kevent event;EV_SET(&event,directory,EVFILT_VNODE,EV_ADD|EV_CLEAR,NOTE_WRITE,0,nullptr);kevent(queue,&event,1,nullptr,0,nullptr);
        NSTask *launch=[NSTask new];launch.executableURL=[NSURL fileURLWithPath:@"/usr/bin/open"];
        launch.arguments=@[@"-g",NSBundle.mainBundle.bundleURL.path,@"--args",@"--background"];
        NSError *launchError=nil;
        if(![launch launchAndReturnError:&launchError]) {close(queue);close(directory);std::cerr<<"App launch failed\n";return 1;}
        [launch waitUntilExit];
        const auto deadline=std::chrono::steady_clock::now()+std::chrono::seconds(8);
        while(!result && std::chrono::steady_clock::now()<deadline) {
            result=sendControlRequest(request);if(result)break;
            const auto ns=std::chrono::duration_cast<std::chrono::nanoseconds>(deadline-std::chrono::steady_clock::now()).count();
            if(ns<=0)break;timespec wait{time_t(ns/1000000000),long(ns%1000000000)};
            if(kevent(queue,nullptr,0,&event,1,&wait)<=0)break;
        }
        close(queue);close(directory);
    }
    if(!result && [command isEqualToString:@"monitor-status"])result=@{@"ok":@NO,@"state":@"unavailable",@"message":@"App is not running; monitor state was not inspected"};
    if(!result && (changesGain || changesMute || [command isEqualToString:@"destination"]))result=@{@"ok":@NO,@"state":@"stopped",@"message":@"App is not running; the setting was not changed"};
    if(!result)result=starts?@{@"ok":@NO,@"state":@"unknown",@"message":@"App launch was not confirmed; run status before retrying"}:@{@"ok":@YES,@"state":@"stopped",@"running":@NO,@"message":@"App is not running; no relay streams are open"};
    NSData *json=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:nil];std::cout.write((const char*)json.bytes,json.length);std::cout<<"\n";
    return [result[@"ok"] boolValue]?0:1;
}
