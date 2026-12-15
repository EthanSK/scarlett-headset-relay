// Draws an original vector-based headset/relay icon and every macOS iconset size. Run via build.sh. — GPT-6.1 Sol
import AppKit
let output = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) -> NSColor {NSColor(srgbRed:r/255,green:g/255,blue:b/255,alpha:1)}
func drawIcon() {
    let tile=NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:180,yRadius:180)
    NSGraphicsContext.saveGraphicsState()
    let shadow=NSShadow();shadow.shadowColor=NSColor.black.withAlphaComponent(0.23);shadow.shadowBlurRadius=26;shadow.shadowOffset=NSSize(width:0,height:-14);shadow.set()
    color(160,38,53).setFill();tile.fill();NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting:color(240,99,88),ending:color(137,29,53))!.draw(in:tile,angle:-70)
    NSGraphicsContext.saveGraphicsState();tile.addClip()
    let gleam=NSBezierPath(ovalIn:NSRect(x:85,y:655,width:830,height:370));color(255,183,149).withAlphaComponent(0.14).setFill();gleam.fill()
    NSGraphicsContext.restoreGraphicsState()
    let band=NSBezierPath();band.move(to:NSPoint(x:285,y:423));band.line(to:NSPoint(x:285,y:532));band.curve(to:NSPoint(x:739,y:532),controlPoint1:NSPoint(x:285,y:841),controlPoint2:NSPoint(x:739,y:841));band.line(to:NSPoint(x:739,y:423));band.lineWidth=65;band.lineCapStyle = .round
    let bandShadow=NSShadow();bandShadow.shadowColor=NSColor.black.withAlphaComponent(0.2);bandShadow.shadowBlurRadius=12;bandShadow.shadowOffset=NSSize(width:0,height:-8)
    NSGraphicsContext.saveGraphicsState();bandShadow.set();color(248,239,225).setStroke();band.stroke();NSGraphicsContext.restoreGraphicsState()
    for x in [236.0,668.0] {
        let cup=NSBezierPath(roundedRect:NSRect(x:x,y:285,width:120,height:238),xRadius:54,yRadius:54)
        NSGradient(starting:color(56,52,62),ending:color(24,24,32))!.draw(in:cup,angle:0)
        color(244,226,218).setStroke();cup.lineWidth=12;cup.stroke()
        let stripe=NSBezierPath(roundedRect:NSRect(x:x+22,y:333,width:10,height:134),xRadius:5,yRadius:5);color(255,255,255).withAlphaComponent(0.28).setFill();stripe.fill()
    }
    let route=NSBezierPath();route.move(to:NSPoint(x:407,y:414));route.curve(to:NSPoint(x:601,y:414),controlPoint1:NSPoint(x:457,y:367),controlPoint2:NSPoint(x:551,y:461));route.lineWidth=37;route.lineCapStyle = .round;color(144,245,225).setStroke();route.stroke()
    let arrow=NSBezierPath();arrow.move(to:NSPoint(x:566,y:463));arrow.line(to:NSPoint(x:624,y:414));arrow.line(to:NSPoint(x:566,y:365));arrow.lineCapStyle = .round;arrow.lineJoinStyle = .round;arrow.lineWidth=31;arrow.stroke()
    let source=NSBezierPath(ovalIn:NSRect(x:380,y:395,width:38,height:38));source.fill()
}
for points in [16,32,128,256,512] {for scale in [1,2] {
    let pixels=points*scale
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    rep.size=NSSize(width:pixels,height:pixels)
    NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    let transform=NSAffineTransform();transform.scale(by:CGFloat(pixels)/1024);transform.concat();drawIcon();NSGraphicsContext.restoreGraphicsState()
    let suffix=scale==2 ? "@2x" : ""
    try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:output+"/icon_\(points)x\(points)\(suffix).png"))
}}
