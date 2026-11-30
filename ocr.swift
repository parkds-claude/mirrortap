// 그림에서 글자를 찾아 "가운데 x <탭> 가운데 y <탭> 너비 <탭> 높이 <탭> 글" 을 한 줄씩 찍는다.
// 좌표는 그림의 픽셀 좌표다. mirrortap tap 에 그대로 줄 수 있다.
// 맥의 Vision 글자 인식을 쓴다. 그림은 맥 밖으로 나가지 않는다.
// 쓰는 법: ocr <그림 경로> [--json]
//          ocr --mark <x> <y> <그림 경로> <저장 경로>   그 좌표에 빨간 고리를 그린 그림을 만든다
import AppKit
import Foundation
import Vision

func fail(_ s: String, _ code: Int32) -> Never {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
    exit(code)
}
let a = CommandLine.arguments
guard a.count >= 2 else { fail("쓰는 법: ocr <그림 경로> [--json]", 2) }
if a[1] == "--mark" {
    guard a.count == 6, let mx = Double(a[2]), let my = Double(a[3]) else { fail("쓰는 법: ocr --mark <x> <y> <그림 경로> <저장 경로>", 2) }
    guard let src = NSImage(contentsOfFile: a[4]), let cgIn = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail("그림을 열지 못했다: \(a[4])", 1) }
    let w = cgIn.width, h = cgIn.height
    guard mx >= 0, my >= 0, mx < Double(w), my < Double(h) else { fail("좌표가 그림 밖이다: \(Int(mx)),\(Int(my)) (그림 \(w)x\(h))", 2) }
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("그림을 만들지 못했다", 1) }
    ctx.draw(cgIn, in: CGRect(x: 0, y: 0, width: w, height: h))
    let cy = Double(h) - my   // CGContext 는 원점이 왼쪽 아래다
    ctx.setStrokeColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.setLineWidth(5)
    ctx.strokeEllipse(in: CGRect(x: mx - 28, y: cy - 28, width: 56, height: 56))
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: mx - 5, y: cy - 5, width: 10, height: 10))
    guard let out = ctx.makeImage(), let data = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { fail("그림을 만들지 못했다", 1) }
    do { try data.write(to: URL(fileURLWithPath: a[5])) } catch { fail("그림을 저장하지 못했다: \(a[5])", 1) }
    exit(0)
}
let asJSON = a.contains("--json")
guard let img = NSImage(contentsOfFile: a[1]),
      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail("그림을 열지 못했다: \(a[1])", 1) }
let W = Double(cg.width), H = Double(cg.height)

let req = VNRecognizeTextRequest()
req.recognitionLevel = .accurate
req.recognitionLanguages = ["ko-KR", "en-US"]
req.usesLanguageCorrection = false   // 단추 글귀와 이름은 고쳐 쓰면 틀린다
do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([req]) } catch { fail("글자를 읽지 못했다: \(error.localizedDescription)", 1) }

struct Item { let cx: Int, cy: Int, w: Int, h: Int, text: String }
var items: [Item] = []
for ob in req.results ?? [] {
    guard let top = ob.topCandidates(1).first else { continue }
    let b = ob.boundingBox   // 0~1, 원점은 왼쪽 아래
    let w = b.width * W, h = b.height * H
    let x = b.minX * W, y = (1 - b.maxY) * H
    items.append(Item(cx: Int((x + w / 2).rounded()), cy: Int((y + h / 2).rounded()), w: Int(w.rounded()), h: Int(h.rounded()),
                      text: top.string.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")))
}
// 위에서 아래, 왼쪽에서 오른쪽 순서로 찍는다.
items.sort { abs($0.cy - $1.cy) > 12 ? $0.cy < $1.cy : $0.cx < $1.cx }
if asJSON {
    let arr = items.map { ["x": $0.cx, "y": $0.cy, "w": $0.w, "h": $0.h, "text": $0.text] as [String: Any] }
    let data = try! JSONSerialization.data(withJSONObject: ["width": Int(W), "height": Int(H), "items": arr], options: [.sortedKeys])
    print(String(data: data, encoding: .utf8)!)
} else {
    for i in items { print("\(i.cx)\t\(i.cy)\t\(i.w)\t\(i.h)\t\(i.text)") }
}
