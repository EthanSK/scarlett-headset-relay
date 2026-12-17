// The Scarlett → EPOS artwork follows the relay, never opens or samples a device. — GPT-6.3 Astra
#pragma once
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

namespace RelayTheme {
enum class Link { idle, sending, attention };
inline NSColor *color(unsigned rgb, CGFloat alpha=1) {
    return [NSColor colorWithSRGBRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:alpha];
}
inline NSColor *mint(){return color(0x90F5E1);}
inline NSColor *coral(){return color(0xFF9485);}
inline NSColor *amber(){return color(0xFFD18B);}
inline NSColor *secondary(){return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast?NSColor.whiteColor:color(0xDFDBF0);}
}

@interface RelayBackdrop : NSView
@end
@implementation RelayBackdrop
- (void)drawRect:(NSRect)dirty {
    using namespace RelayTheme;
    (void)dirty;
    NSGradient *base=[[NSGradient alloc] initWithColors:@[color(0x9A1F3E),color(0x351836),color(0x201C40),color(0x035468)]];
    [base drawInRect:self.bounds angle:-53];
    NSGradient *pool=[[NSGradient alloc] initWithStartingColor:color(0x009A99,0.5) endingColor:color(0x009A99,0)];
    [pool drawFromCenter:NSMakePoint(NSMaxX(self.bounds),NSMaxY(self.bounds)) radius:0
                toCenter:NSMakePoint(NSMaxX(self.bounds),NSMaxY(self.bounds)) radius:350 options:0];
}
@end

// The two traces are decorative stereo paths. Only the native meters report levels. — GPT-6.3 Astra
@interface RelayLinkView : NSView {
    RelayTheme::Link _link;
    CAShapeLayer *_traces[2];
    CALayer *_pulses[2];
}
- (BOOL)showLink:(RelayTheme::Link)link;
- (void)applyVisibility:(BOOL)visible reduceMotion:(BOOL)reduceMotion;
@end
@implementation RelayLinkView
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame]))return nil;
    self.wantsLayer=YES;
    for(int i=0;i<2;++i) {
        CAShapeLayer *trace=_traces[i]=[CAShapeLayer layer];
        trace.frame=self.bounds;
        trace.path=[self curve:i bend:1].CGPath;
        trace.fillColor=nil;trace.lineWidth=2;trace.lineCap=kCALineCapRound;
        trace.shadowOffset=CGSizeZero;trace.shadowOpacity=0.95;trace.shadowRadius=5;
        [self.layer addSublayer:trace];
        CALayer *pulse=_pulses[i]=[CALayer layer];
        pulse.bounds=CGRectMake(0,0,6,6);pulse.cornerRadius=3;
        pulse.backgroundColor=NSColor.whiteColor.CGColor;
        pulse.shadowOffset=CGSizeZero;pulse.shadowOpacity=1;pulse.shadowRadius=6;
        [self.layer addSublayer:pulse];
    }
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(visibilityChanged:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowDidChangeOcclusionStateNotification object:nil];
    if(self.window)[center addObserver:self selector:@selector(visibilityChanged:) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self refreshMotion];
}
- (NSView*)hitTest:(NSPoint)point {(void)point;return nil;}
- (void)visibilityChanged:(NSNotification*)note {(void)note;[self refreshMotion];}
- (BOOL)showLink:(RelayTheme::Link)link {
    if(_link==link)return NO;
    _link=link;
    [self refreshMotion];
    return YES;
}
- (void)refreshMotion {
    [self applyVisibility:(self.window.occlusionState & NSWindowOcclusionStateVisible)!=0
             reduceMotion:NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion];
}
- (void)applyVisibility:(BOOL)visible reduceMotion:(BOOL)reduceMotion {
    using namespace RelayTheme;
    BOOL animate=visible && !reduceMotion && _link!=Link::attention;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(int i=0;i<2;++i) {
        CAShapeLayer *trace=_traces[i];CALayer *pulse=_pulses[i];
        [trace removeAllAnimations];[pulse removeAllAnimations];
        NSColor *ink=_link==Link::attention?amber():(i?mint():coral());
        trace.strokeColor=trace.shadowColor=pulse.shadowColor=ink.CGColor;
        pulse.hidden=!animate || _link!=Link::sending;
        if(!animate)continue;
        CABasicAnimation *hue=[CABasicAnimation animationWithKeyPath:@"strokeColor"];
        hue.fromValue=(__bridge id)ink.CGColor;
        hue.toValue=(__bridge id)color(i?0x65B8FF:0xF58DF6).CGColor;
        hue.duration=i?3.1:2.4;hue.autoreverses=YES;hue.repeatCount=HUGE_VALF;
        hue.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [trace addAnimation:hue forKey:@"hue"];
        if(pulse.hidden) {
            CABasicAnimation *drift=[CABasicAnimation animationWithKeyPath:@"path"];
            drift.fromValue=(__bridge id)trace.path;
            drift.toValue=(__bridge id)[self curve:i bend:0.38].CGPath;
            drift.duration=i?2.2:3.3;drift.autoreverses=YES;drift.repeatCount=HUGE_VALF;
            drift.timingFunction=hue.timingFunction;
            [trace addAnimation:drift forKey:@"idle"];
        } else {
            CAKeyframeAnimation *signal=[CAKeyframeAnimation animationWithKeyPath:@"position"];
            signal.path=trace.path;signal.calculationMode=kCAAnimationPaced;
            signal.duration=i?1.9:1.6;signal.timeOffset=i?0.7:0;signal.repeatCount=HUGE_VALF;
            [pulse addAnimation:signal forKey:@"send"];
        }
    }
    [CATransaction commit];
}
- (NSBezierPath*)curve:(int)i bend:(CGFloat)b {
    NSBezierPath *p=[NSBezierPath bezierPath];
    CGFloat h=i?39:49, a=(i?-1:1)*b;
    [p moveToPoint:NSMakePoint(91,h)];
    [p curveToPoint:NSMakePoint(166,h) controlPoint1:NSMakePoint(128,h) controlPoint2:NSMakePoint(139,h+46*a)];
    [p curveToPoint:NSMakePoint(248,h) controlPoint1:NSMakePoint(193,h-46*a) controlPoint2:NSMakePoint(211,h)];
    return p;
}
- (void)drawRect:(NSRect)dirty {
    using namespace RelayTheme;
    (void)dirty;
    auto box=[](NSRect rect,CGFloat radius,NSColor *fill,NSColor *rim){
        NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
        [fill setFill];[shape fill];[rim setStroke];[shape stroke];
    };
    auto disc=[](CGFloat x,CGFloat y,CGFloat r,NSColor *fill){
        [fill setFill];[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-r,y-r,r*2,r*2)] fill];
    };
    NSColor *dark=color(0x14132A),*ivory=color(0xF8EFE1);
    NSBezierPath *chassis=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(3,24,88,40) xRadius:7 yRadius:7];
    [[[NSGradient alloc] initWithStartingColor:color(0xFF8062) endingColor:color(0xBA173F)] drawInBezierPath:chassis angle:-84];
    [coral() setStroke];[chassis stroke];
    box(NSMakeRect(7,29,80,30),4,color(0x29182A),color(0x7A2032));
    for(int x:{21,43}){
        disc(x,44,8,color(0xB4AAAE));disc(x,44,6,dark);disc(x,44,2,color(0x655462));
    }
    disc(70,44,11,mint());disc(70,44,9,dark);disc(70,44,7,color(0x514556));disc(73,48,1.4,ivory);
    NSBezierPath *band=[NSBezierPath bezierPath];
    [band moveToPoint:NSMakePoint(252,39)];[band lineToPoint:NSMakePoint(252,47)];
    [band curveToPoint:NSMakePoint(302,47) controlPoint1:NSMakePoint(252,82) controlPoint2:NSMakePoint(302,82)];
    [band lineToPoint:NSMakePoint(302,39)];band.lineWidth=5;[ivory setStroke];[band stroke];
    for(int x:{246,294}){
        box(NSMakeRect(x,19,14,31),6,dark,ivory);
        box(NSMakeRect(x+4,25,2,19),1,mint(),mint());
    }
}
@end
