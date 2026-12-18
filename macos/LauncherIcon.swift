import AppKit
let out=URL(fileURLWithPath:CommandLine.arguments[1])
let grid=[
 "000000111100000000", "000011111000000000",
 "000111110000001000", "001111100000001000",
 "011111100000111110", "011111000000011100",
 "111111000000001000", "111111000000000000",
 "111111000000000000", "111111100000000001",
 "011111110000000011", "011111111100001111",
 "001111111111111110", "000111111111111100",
 "000011111111111000", "000000111111100000" ]
for size in [16,32,128,256,512] {
 for factor in [1,2] {
   let n = size * factor
   let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
   NSGraphicsContext.saveGraphicsState()
   NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
   let d=CGFloat(n)/32
   let rect=NSRect(x:3*d,y:3*d,width:26*d,height:26*d)
   let bg=NSBezierPath(roundedRect:rect,xRadius:6*d,yRadius:6*d)
   NSGradient(starting:NSColor(srgbRed:0.26,green:0.22,blue:0.36,alpha:1),ending:NSColor(srgbRed:0.12,green:0.11,blue:0.17,alpha:1))!.draw(in:bg,angle:270)
   NSGraphicsContext.current?.shouldAntialias=false
   for (j,row) in grid.enumerated(){
     for (i,c) in row.enumerated() where c=="1"{
        let star=j<8 && i>10
        (star ? NSColor(srgbRed:0.80,green:0.71,blue:1,alpha:1) : NSColor(srgbRed:1,green:0.79,blue:0.48,alpha:1)).setFill()
        NSRect(x:CGFloat(7+i)*d,y:CGFloat(23-j)*d,width:d,height:d).fill()
     }
   }
   NSGraphicsContext.restoreGraphicsState()
   let file="icon_\(size)x\(size)"+(factor==2 ? "@2x" : "")+".png"
   try rep.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(file))
 }
}
