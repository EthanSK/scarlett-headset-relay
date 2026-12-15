// Render the native artwork at social preview size without a browser or a screenshot.
import AppKit
let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1200,pixelsHigh:630,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
func rgb(_ hex:Int)->NSColor { NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1) }
func label(_ s:String,_ y:CGFloat,_ size:CGFloat,_ color:Int,_ bold:Bool=true) {
    let f=NSFont.systemFont(ofSize:size,weight:bold ? .bold:.medium)
    (s as NSString).draw(at:NSPoint(x:74,y:y),withAttributes:[.font:f,.kern:bold ? -size*0.026:0,.foregroundColor:rgb(color)])
}
rgb(0xf4f2e9).setFill()
NSRect(x:0,y:0,width:1200,height:630).fill()
label("MAC MENU BAR APP",515,24,0x363838,false)
label("Scarlett to",355,100,0x161b21)
label("Headset Relay",251,94,0xb42a2d)
label("Hear the same mix on your headset.",159,34,0x363838,false)
for i in 0..<35 {
    rgb(i<26 ? 0x006252 : i<30 ? 0xba752b : 0xd8d8cf).setFill()
    NSRect(x:76+i*17,y:93,width:13,height:20).fill()
}
let icon=NSImage(contentsOfFile:"work/artwork.iconset/icon_512x512.png")!
icon.draw(in:NSRect(x:705,y:85,width:460,height:460))
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"docs/social.png"))
