import AppKit

func color(_ hex:Int, _ alpha:Double=1) -> NSColor {
    NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:alpha)
}
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ radius:CGFloat=0)->NSBezierPath {
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius)
}
func fill(_ p:NSBezierPath,_ hex:Int,_ alpha:Double=1) { color(hex,alpha).setFill(); p.fill() }
func grad(_ p:NSBezierPath,_ a:Int,_ b:Int,_ angle:CGFloat=90) {
    NSGradient(starting:color(a),ending:color(b))!.draw(in:p,angle:angle)
}
func poly(_ pairs:[(CGFloat,CGFloat)]) -> NSBezierPath {
    let path=NSBezierPath()
    for (i,p) in pairs.enumerated() {
        let v=NSPoint(x:p.0,y:p.1)
        if i==0 { path.move(to:v) } else { path.line(to:v) }
    }
    path.close()
    return path
}
func printer(_ icon:Bool) {
    let g=NSGraphicsContext.current!.cgContext
    g.saveGState()
    g.setShadow(offset:CGSize(width:0,height:-19),blur:28,color:color(0x102845,0.3).cgColor)
    fill(rect(85,232,472,178,28),0x152031)
    g.restoreGState()
    grad(rect(104,380,432,50,24),0x12161d,0x293340)
    grad(rect(68,176,508,230,31),0x4c5869,0x1b212b)
    grad(poly([(70,205),(121,102),(521,102),(574,205)]),0x586677,0x8c99a9)
    grad(rect(112,91,418,48,20),0x8190a3,0x657484)
    grad(poly([(138,183),(160,110),(482,110),(504,183)]),0x111722,0x4d5967)
    grad(poly([(148,171),(173,113),(470,113),(495,171)]),0x353c47,0x101924)
    grad(rect(99,159,444,47,19),0x697683,0x374150)
    grad(rect(132,163,377,33,12),0x111b27,0x252f3d)
    g.saveGState()
    g.setShadow(offset:CGSize(width:0,height:-6),blur:13,color:color(0x16263e,0.26).cgColor)
    let paper=NSBezierPath()
    paper.move(to:CGPoint(x:172,y:186))
    paper.curve(to:CGPoint(x:194,y:29),controlPoint1:CGPoint(x:178,y:120),controlPoint2:CGPoint(x:180,y:63))
    paper.line(to:CGPoint(x:452,y:29))
    paper.curve(to:CGPoint(x:470,y:186),controlPoint1:CGPoint(x:461,y:82),controlPoint2:CGPoint(x:463,y:127))
    paper.close()
    grad(paper,0xffffff,0xced8e2)
    g.restoreGState()
    if icon {
        fill(rect(229,72,111,12,6),0x0c907e)
        fill(rect(228,105,182,8,4),0xa7b6c1)
        fill(rect(226,130,142,8,4),0xa7b6c1)
    } else {
        for i in 0..<4 { fill(rect(218-CGFloat(i)*2,71+CGFloat(i)*15,i==0 ? 77 : (i==3 ? 140 : 196),i==0 ? 6 : 3,1),i==0 ? 0x889bac : 0xb9c8d2) }
    }
    grad(rect(67,188,509,196,24),0x647384,0x242d39)
    grad(rect(69,191,505,193,23),0x424e5c,0x1b2430)
    grad(rect(104,199,433,55,17),0x111722,0x354151)
    fill(rect(125,203,390,31,9),0x101722)
    grad(rect(80,244,483,125,18),0x455161,0x222c36)
    fill(rect(95,249,450,2,1),0x8a9ba8,0.27)
    grad(rect(148,325,347,65,11),0x212b36,0x0c1320)
    grad(poly([(132,395),(153,363),(490,363),(511,395),(511,414),(132,414)]),0x2f3947,0x5e6a76)
    grad(rect(137,388,369,29,8),0x4b5868,0x26303b)
    grad(poly([(181,352),(461,352),(477,420),(165,420)]),0xb9c6d1,0xfafcfd)
    for i in 0..<3 { fill(rect(167,413+CGFloat(i)*2,308,1),0xbac7d3) }
    fill(rect(515,267,32,14,7),0x17202b)
    g.saveGState()
    g.setShadow(offset:.zero,blur:6,color:color(0x4ceac1,0.85).cgColor)
    fill(rect(523,271,16,6,3),0x63efd1)
    g.restoreGState()
    if !icon {
        let attr:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:15,weight:.semibold),.foregroundColor:color(0xf4f8fc,0.92)]
        g.saveGState(); g.translateBy(x:101,y:286); g.scaleBy(x:1,y:-1); ("LBP2900B" as NSString).draw(at:.zero,withAttributes:attr); g.restoreGState()
        for i in 0..<6 { fill(rect(514,308+CGFloat(i)*5,29,2,1),0x131c28,0.68) }
    }
}
func make(_ icon:Bool,_ path:String) {
    let w=icon ? 1024 : 1280,h=icon ? 1024 : 960
    let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:image)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    let g=ctx.cgContext
    g.translateBy(x:0,y:CGFloat(h))
    g.scaleBy(x:1,y:-1)
    if icon {
        grad(rect(63,63,898,898,203),0x52ead0,0x088b97,65)
        g.translateBy(x:50,y:174)
        g.scaleBy(x:1.44,y:1.44)
    } else { g.scaleBy(x:2,y:2) }
    printer(icon)
    NSGraphicsContext.restoreGraphicsState()
    try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}
make(false,"Assets/Printer.png")
make(true,"Assets/Icon.png")
