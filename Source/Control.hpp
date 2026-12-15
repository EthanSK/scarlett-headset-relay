// Local same-user JSON command socket; the app owns it only while running. — GPT-6.1 Sol
#pragma once
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/event.h>
#include <sys/file.h>
#include <unistd.h>
#include <fcntl.h>
#include <cerrno>
#include <string>

using CommandReply=void (^)(NSDictionary *);
using CommandHandler=void (^)(NSDictionary *,CommandReply);

class ControlServer {
public:
    bool start(CommandHandler callback);
    void stop();
    ~ControlServer(){stop();}
private:
    CFSocketRef socket=nullptr;CFRunLoopSourceRef runloopSource=nullptr;int lockFD=-1;
    CommandHandler handler;
    static void acceptCallback(CFSocketRef,CFSocketCallBackType,CFDataRef,const void*,void*);
};
int runControlCommand(NSString *command,NSNumber *startMuteOverride=nil,NSNumber *gainDB=nil,bool dryRun=false,NSNumber *muteChoice=nil,NSString *destination=nil);
NSDictionary *sendControlRequest(NSDictionary *request);
NSString *controlDirectory();
