// Dibuja las hojas de un PDF como JPG, para revisarlo: swift hojas.swift <pdf> <carpeta> <ancho>
import AppKit
import PDFKit
let a = CommandLine.arguments
let doc = PDFDocument(url: URL(fileURLWithPath: a[1]))!
let w = Double(a[3])!
for i in 0..<doc.pageCount {
  let p = doc.page(at: i)!, b = p.bounds(for: .mediaBox)
  let img = p.thumbnail(of: NSSize(width: w, height: w * b.height / b.width), for: .mediaBox)
  let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
  try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!.write(to: URL(fileURLWithPath: a[2] + String(format: "/p%02d.jpg", i + 1)))
}
print(doc.pageCount, "hojas")
