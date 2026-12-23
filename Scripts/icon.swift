import AppKit
import CoreGraphics
import Foundation

let dest = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        let cg = context.cgContext; cg.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let rect = CGRect(x:73,y:66,width:878,height:878)
        let tile = CGPath(roundedRect:rect,cornerWidth:203,cornerHeight:203,transform:nil)
        cg.addPath(tile); cg.clip()
        let space = CGColorSpaceCreateDeviceRGB()
        let gradient = CGGradient(colorsSpace:space,colors:[CGColor(red:0.18,green:0.39,blue:0.31,alpha:1),CGColor(red:0.065,green:0.15,blue:0.13,alpha:1)] as CFArray,locations:[0,1])!
        cg.drawLinearGradient(gradient,start:CGPoint(x:0,y:1024),end:CGPoint(x:930,y:0),options:[])
        for (i,h) in [124,258,430,310,155].enumerated() {
            let x = 249 + i*111, y = 518-h/2
            cg.setFillColor(CGColor(red:0.81,green:0.90,blue:0.74,alpha:1))
            cg.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:61,height:h),cornerWidth:30.5,cornerHeight:30.5,transform:nil)); cg.fillPath()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:dest.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}
