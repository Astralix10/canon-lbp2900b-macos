import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import PrinterBridge

public struct Leaf {
    public let preview: Data
    public let coverage: Double
    public let dots: UInt64
    public let scale: Double
    public let inset: Double?
    public let edges: Int
    public let frame: Bool
    public var edgeNames:String {
        [(1,"слева"),(2,"сверху"),(4,"справа"),(8,"снизу")]
            .compactMap { edges & $0.0 != 0 ? $0.1 : nil }.joined(separator:", ")
    }
}
public struct Proof {
    public let pdf:Data
    public let pages:[Leaf]
    public let profile:Profile
    public var original: [Leaf]? = nil
    public var sides: [Side] = []
    public var duplex:Bool { profile.edge != .off && pages.count>1 }
    public var sheets:Int { duplex ? (pages.count+1)/2 : pages.count }
    public var savingEstimate:Double? {
        guard let original else { return nil }
        let base=original.reduce(0.0){$0+$1.coverage}
        guard base>0 else {return nil}
        return (1-pages.reduce(0.0){$0+$1.coverage}/base)*100
    }
    public var coverage:Double { pages.reduce(0){ $0+$1.coverage }/Double(max(1,pages.count)) }
}

public enum Render {
    static let a4=CGRect(x:0,y:0,width:595,height:842)
    static var ppd: String {
        let root = "/Library/Printers/LBP2900BNative/"
        let latest = root+"1.1.0/LBP29B.PPD"
        return FileManager.default.isReadableFile(atPath:latest) ? latest : root+"1.0.2/LBP29B.PPD"
    }
    public static func read(_ url:URL) throws -> Data {
        guard url.isFileURL else { throw PMError.message("Откройте локальный файл.") }
        if url.pathExtension.lowercased()=="pdf" || url.pathExtension.isEmpty {
            return try Data(contentsOf:url,options:.mappedIfSafe)
        }
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,
               [kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:7017] as CFDictionary)
        else { throw PMError.message("Выберите PDF, PNG, JPEG, TIFF или HEIC. Из Word используйте меню PDF в окне печати.") }
        return try create { ctx in
            ctx.beginPDFPage(nil)
            ctx.draw(image,in:fit(CGSize(width:image.width,height:image.height),into:a4.insetBy(dx:18,dy:18)))
            ctx.endPDFPage()
        }
    }
    static func fit(_ s:CGSize,into box:CGRect)->CGRect {
        let f=min(box.width/s.width,box.height/s.height)
        let size=CGSize(width:s.width*f,height:s.height*f)
        return CGRect(x:box.midX-size.width/2,y:box.midY-size.height/2,width:size.width,height:size.height)
    }
    static func create(_ draw:(CGContext)throws->Void) throws -> Data {
        let output=NSMutableData()
        var box=a4
        guard let consumer=CGDataConsumer(data:output),
              let ctx=CGContext(consumer:consumer,mediaBox:&box,nil) else {
            throw PMError.message("Не удалось создать PDF для печати.")
        }
        try draw(ctx)
        ctx.closePDF()
        return output as Data
    }
    static func load(_ data:Data)throws->CGPDFDocument {
        guard let src=CGDataProvider(data:data as CFData), let doc=CGPDFDocument(src), doc.isUnlocked, doc.allowsPrinting,
              doc.numberOfPages>0 else { throw PMError.message("PDF повреждён, защищён паролем или печать запрещена.") }
        return doc
    }
    public static func pageCount(_ data:Data) throws -> Int { try load(data).numberOfPages }
    static func prepare(_ data:Data,profile p:Profile,range:ClosedRange<Int>?) throws -> (Data,Int) {
        let doc=try load(data)
        let selection=range ?? 1...doc.numberOfPages
        guard selection.lowerBound>=1 && selection.upperBound<=doc.numberOfPages else {
            throw PMError.message("Страницы вне диапазона документа.")
        }
        if !p.transformsTone && !p.transformsLayout && selection.count==doc.numberOfPages &&
            selection.allSatisfy({ n in
                guard let page=doc.page(at:n) else { return false }
                let rect=page.getBoxRect(.mediaBox)
                return abs(rect.width-a4.width)<1.1 && abs(rect.height-a4.height)<1.1 && page.rotationAngle==0
            }) { return (data,selection.count) }

        let table=p.adjustment
        let mm=72.0/25.4
        var rect=a4.insetBy(dx:p.margin*mm,dy:p.margin*mm)
        rect=rect.insetBy(dx:rect.width*(1-p.scale/100)/2,dy:rect.height*(1-p.scale/100)/2)
        rect=rect.offsetBy(dx:mm*p.dx,dy:-mm*p.dy)
        let out=try create { context in
            for n in selection {
                try Task.checkCancellation()
                try autoreleasepool {
                    guard let page=doc.page(at:n) else { throw PMError.message("Не удалось прочитать страницу \(n).") }
                    let box=page.getBoxRect(.cropBox)
                    let swap=abs(page.rotationAngle)%180 != 0
                    let landscape=swap ? box.width<box.height : box.width>box.height
                    let transform=page.getDrawingTransform(.cropBox,rect:rect,rotate:landscape ? 90 : 0,preserveAspectRatio:true)
                    func draw(in ctx:CGContext) {
                        ctx.saveGState()
                        ctx.concatenate(transform)
                        ctx.clip(to:box)
                        ctx.drawPDFPage(page)
                        ctx.restoreGState()
                    }
                    context.beginPDFPage(nil)
                    if p.transformsTone {
                        let w=4958,h=7017
                        guard let bitmap=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                                     space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
                              let bytes=bitmap.data else { throw PMError.message("Недостаточно памяти для обработки страницы.") }
                        bitmap.setFillColor(gray:1,alpha:1)
                        bitmap.fill(CGRect(x:0,y:0,width:w,height:h))
                        bitmap.scaleBy(x:CGFloat(w)/a4.width,y:CGFloat(h)/a4.height)
                        draw(in:bitmap)
                        if p.advancedTone {
                            cpm_tone(bytes.assumingMemoryBound(to:UInt8.self),w,h,table,Int32(p.savings.rounded()),
                                     p.cleanScan == true ? 1 : 0, p.protectInk == false ? 0 : 1)
                        } else { cpm_map(bytes.assumingMemoryBound(to:UInt8.self),w*h,table) }
                        guard let rendered=bitmap.makeImage() else { throw PMError.message("Не удалось обработать тона.") }
                        context.interpolationQuality = .none
                        context.draw(rendered,in:a4)
                    } else { draw(in:context) }
                    context.endPDFPage()
                }
            }
        }
        return (out,selection.count)
    }

    // Only the PDF-to-raster converter runs here. It cannot reach the printer backend.
    public static func proof(source:Data, profile:Profile, range:ClosedRange<Int>?=nil,
                             progress:@escaping (Int,Int)->Void={_,_ in}) throws -> Proof {
        let n=try pageCount(source)
        let selection=range ?? 1...n
        guard selection.lowerBound>=1 && selection.upperBound<=n else { throw PMError.message("Страницы вне диапазона документа.") }
        let plan=Imposition.sides(for:selection,profile:profile)
        let change=profile.grid != .single || profile.edge == .short
        let input=change ? try impose(source,plan:plan,layout:profile.grid) : source
        let part=change ? nil : selection
        let compare=profile.transformsTone
        let count=plan.count
        let reference=compare ? try rasterize(source:input,profile:profile.reference.safe,range:part) { i,_ in progress(i,count*2) } : nil
        var output=try rasterize(source:input,profile:profile.safe,range:part) { i,_ in
            progress(compare ? count+i : i,compare ? count*2 : count)
        }
        output.original=reference?.pages; output.sides=plan
        guard output.pages.count==plan.count else { throw PMError.message("Неверное количество сторон.") }
        return Proof(pdf:output.pdf,pages:output.pages,profile:profile,original:output.original,sides:plan)
    }

    private static func rasterize(source:Data,profile:Profile,range:ClosedRange<Int>?,
                                  progress:(Int,Int)->Void) throws -> Proof {
        let (pdf,count)=try prepare(source,profile:profile,range:range)
        try Task.checkCancellation()
        guard FileManager.default.isReadableFile(atPath:ppd) else {
            throw PMError.message("Для точного предпросмотра нужен драйвер LBP2900B USB 1.1.0 или 1.0.2.")
        }
        let task=Process(), input=Pipe(), output=Pipe()
        task.executableURL=URL(fileURLWithPath:"/usr/sbin/cupsfilter")
        task.arguments=["-i","application/pdf","-m","application/vnd.cups-raster","-p",ppd,
                        "-o","PageSize=A4","-o","MediaType="+profile.stock.rawValue,
                        "-o","captTonerSave="+(profile.economy ? "True":"False")]
        task.standardInput=input; task.standardOutput=output; task.standardError=FileHandle.nullDevice
        try task.run()
        let writer=input.fileHandleForWriting
        _=fcntl(writer.fileDescriptor,F_SETNOSIGPIPE,1)
        DispatchQueue.global(qos:.userInitiated).async {
            try? writer.write(contentsOf:pdf)
            try? writer.close()
        }
        let handle=output.fileHandleForReading
        defer {
            try? handle.close()
            if task.isRunning { task.terminate() }
        }
        guard let raster=cpm_open(handle.fileDescriptor) else { throw PMError.message("Система не смогла преобразовать PDF.") }
        defer { cpm_close(raster) }
        var result=[Leaf]()
        var pixels=[UInt8](repeating:0,count:1250*1760)
        for n in 1...count {
            try Task.checkCancellation()
            try autoreleasepool {
                var page=CPMPage()
                let cap=pixels.count
                guard cpm_page(raster,&page,&pixels,cap)==1 else {
                    throw PMError.message("Неверный растр страницы \(n). Проверьте формат документа.")
                }
                let w=Int(page.width+3)/4,h=Int(page.height+3)/4
                let bitmap=Data(pixels.prefix(w*h))
                let dest=NSMutableData()
                guard let src=CGDataProvider(data:bitmap as CFData),
                      let image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:w,
                        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGBitmapInfo(rawValue:0),provider:src,decode:nil,shouldInterpolate:true,intent:.defaultIntent),
                      let encoder=CGImageDestinationCreateWithData(dest,UTType.png.identifier as CFString,1,nil) else {
                    throw PMError.message("Недостаточно памяти для предпросмотра.")
                }
                CGImageDestinationAddImage(encoder,image,nil)
                guard CGImageDestinationFinalize(encoder) else { throw PMError.message("Не удалось сохранить предпросмотр.") }
                let coverage=100*Double(page.dots)/Double(page.width*page.height)
                let inset=min(page.top,page.bottom,page.left,page.right)
                result.append(Leaf(preview:dest as Data,coverage:coverage,dots:page.dots,scale:Double(page.scale)/100,
                                   inset:page.dots==0 ? nil : Double(inset)*25.4/600,edges:Int(page.edges),frame:page.frame != 0))
            }
            progress(n,count)
        }
        var extra=CPMPage()
        let cap=pixels.count
        guard cpm_page(raster,&extra,&pixels,cap)==0 else { throw PMError.message("Изменилось число страниц в задании.") }
        task.waitUntilExit()
        guard task.terminationStatus==0 else { throw PMError.message("Ошибка преобразования CUPS.") }
        return Proof(pdf:pdf,pages:result,profile:profile)
    }
}
