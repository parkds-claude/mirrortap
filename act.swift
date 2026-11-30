// 마우스 · 키보드 신호를 보낸다. 좌표는 화면 좌표(포인트)다. 마우스를 되돌리지 않는다.
// 쓰는 법:
//   act where | act front
//   act restore <x> <y>            마우스를 제자리로 돌린다(검사 없음, 누르지 않음)
//   act hover <x> <y> | act click <x> <y> | act scroll <x> <y> <dx> <dy>   (미러링 창 위에서만)
//   act press <x> <y> <ms>        길게 누른다 (미러링 창 위에서만)
//   act type <글> | act key <이름>
import AppKit
import CoreGraphics
import Foundation

let mirroringBundle = "com.apple.ScreenContinuity"
let a = CommandLine.arguments
let src = CGEventSource(stateID: .hidSystemState)

func fail(_ s: String, _ code: Int32 = 2) -> Never {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
    exit(code)
}
func num(_ i: Int) -> Double {
    guard a.count > i, let v = Double(a[i]), v.isFinite, abs(v) < 100_000 else { fail("숫자가 아니다: 인자 \(i)") }
    return v
}
// 누른 채 프로그램이 끊기면 맥의 마우스가 눌린 상태로 남는다. 끊길 때 '손 뗌' 신호를 보낸다.
var mouseIsDown = false
var mouseDownAt = CGPoint.zero
func mouse(_ t: CGEventType, _ p: CGPoint) {
    if t == .leftMouseDown { mouseIsDown = true; mouseDownAt = p }
    CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap)
    if t == .leftMouseUp { mouseIsDown = false }
}
for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { _ in
        if mouseIsDown {
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: mouseDownAt, mouseButton: .left)?.post(tap: .cghidEventTap)
            usleep(100_000)
        }
        _exit(130)
    }
}
// 손쉬운 사용 권한이 없으면 신호가 조용히 버려진다. 성공한 것처럼 끝나지 않게 먼저 본다.
func requireAccessibility() {
    if !AXIsProcessTrusted() {
        fail("손쉬운 사용 권한이 없다. 신호를 보내지 않았다. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 이 도구를 부르는 앱을 허용한다.", 9)
    }
}
// 경고: 키보드 신호는 맨 앞 앱으로 간다. 맨 앞 앱이 iPhone 미러링이 아니면 보내지 않는다.
func requireMirroringFront() {
    requireAccessibility()
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
    if front != mirroringBundle { fail("맨 앞 앱이 iPhone 미러링이 아니다(\(front)). 글자를 치지 않았다. 먼저 tap 으로 입력 칸을 누른다.", 4) }
}
// 경고: 마우스 신호는 그 자리의 맨 위 창으로 간다. 맨 위 창이 iPhone 미러링이 아니면 보내지 않는다.
// 2026-11-30 에 다른 앱 창이 미러링 창을 덮은 것을 모르고 눌러서 누르기 3번이 그 앱에 닿았다.
// 창 목록은 앞에서 뒤 순서다. 미러링 창을 만나기 전에 다른 앱의 창이 그 자리를 덮고 있으면 거절한다.
// 보통 창(layer 0)은 모두 본다. 떠 있는 창(layer 가 0 이 아님)은 화면을 통째로 덮는 투명 막이 많아서
// 작은 것(넓이 60만 미만)만 가림막으로 본다. 알림 띠와 작은 떠 있는 창을 잡으려는 것이다.
func requireMirroringAt(_ p: CGPoint) {
    requireAccessibility()
    let wl = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in wl {
        guard let b = w["kCGWindowBounds"] as? [String: Any] else { continue }
        let r = CGRect(x: (b["X"] as? NSNumber)?.doubleValue ?? 0, y: (b["Y"] as? NSNumber)?.doubleValue ?? 0,
                       width: (b["Width"] as? NSNumber)?.doubleValue ?? 0, height: (b["Height"] as? NSNumber)?.doubleValue ?? 0)
        if !r.contains(p) { continue }
        if ((w["kCGWindowAlpha"] as? NSNumber)?.doubleValue ?? 1) <= 0 { continue }
        let layer = (w["kCGWindowLayer"] as? NSNumber)?.intValue ?? 0
        let pid = (w["kCGWindowOwnerPID"] as? NSNumber)?.int32Value ?? 0
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "?"
        if bundle == mirroringBundle {
            if layer == 0 { return }   // 미러링 창이 그 자리의 맨 위다
            continue                   // 미러링 앱의 도구 막대 같은 떠 있는 조각
        }
        if layer != 0 && r.width * r.height >= 600_000 { continue }   // 화면을 통째로 덮는 투명 막
        fail("그 자리(\(Int(p.x)),\(Int(p.y)))를 다른 창이 덮고 있다(\(bundle), layer \(layer)). 마우스 신호를 보내지 않았다.", 5)
    }
    fail("그 자리에 미러링 창이 없다. 마우스 신호를 보내지 않았다.", 5)
}
func keyTap(_ code: CGKeyCode, flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap)
        usleep(30_000)
    }
}

guard a.count >= 2 else { fail("쓰는 법: act where|front|restore|hover|click|press|scroll|type|key") }
switch a[1] {
case "where":
    let l = CGEvent(source: nil)!.location
    print(l.x, l.y)
case "front":
    print(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")
case "restore":
    mouse(.mouseMoved, CGPoint(x: num(2), y: num(3))); usleep(200_000)
case "hover":
    let p = CGPoint(x: num(2), y: num(3))
    requireMirroringAt(p)
    mouse(.mouseMoved, p); usleep(200_000)
case "click":
    let p = CGPoint(x: num(2), y: num(3))
    requireMirroringAt(p)
    mouse(.mouseMoved, p); usleep(200_000)
    requireMirroringAt(p)   // 기다리는 0.2초 사이에 다른 창이 덮었는지 다시 본다
    mouse(.leftMouseDown, p); usleep(80_000)
    mouse(.leftMouseUp, p)
    // 경고: 이 기다림을 지우지 말 것. 프로그램이 바로 끝나면 '손 뗌' 신호가 빠져 길게 누르기가 된다(2026-11-30).
    usleep(300_000)
case "press":
    let p = CGPoint(x: num(2), y: num(3))
    let ms = num(4)
    guard ms >= 100, ms <= 5000 else { fail("ms 는 100 에서 5000 사이다") }
    requireMirroringAt(p)
    mouse(.mouseMoved, p); usleep(200_000)
    requireMirroringAt(p)
    mouse(.leftMouseDown, p); usleep(UInt32(ms * 1000))
    mouse(.leftMouseUp, p)
    usleep(300_000)
case "scroll":
    let p = CGPoint(x: num(2), y: num(3))
    let dx = Int32(num(4)), dy = Int32(num(5))
    requireMirroringAt(p)
    mouse(.mouseMoved, p); usleep(200_000)
    requireMirroringAt(p)
    let steps: Int32 = 10
    for i in 0..<steps {
        // 나눈 나머지는 마지막 걸음에 더한다.
        let last = (i == steps - 1)
        let sy = dy / steps + (last ? dy % steps : 0), sx = dx / steps + (last ? dx % steps : 0)
        CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: sy, wheel2: sx, wheel3: 0)!.post(tap: .cghidEventTap)
        usleep(20_000)
    }
    usleep(300_000)
case "type":
    guard a.count == 3 else { fail("쓰는 법: act type <글>") }
    for ch in a[2] {
        requireMirroringFront()   // 긴 글을 치는 도중에 맨 앞 앱이 바뀌면 멈춘다
        let u = Array(String(ch).utf16)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)!
            e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
            e.flags = []   // 사람이 Command 같은 키를 누르고 있어도 글자가 단축키가 되지 않게 한다
            e.post(tap: .cghidEventTap)
            usleep(25_000)
        }
    }
    usleep(200_000)
case "key":
    guard a.count == 3 else { fail("쓰는 법: act key <이름>") }
    requireMirroringFront()
    let table: [String: (CGKeyCode, CGEventFlags)] = [
        "return": (36, []), "delete": (51, []), "escape": (53, []), "tab": (48, []), "space": (49, []),
        "up": (126, []), "down": (125, []), "left": (123, []), "right": (124, []),
        "selectall": (0, .maskCommand),   // 붙여넣기는 두지 않는다. 맥 클립보드가 통째로 폰에 들어간다
    ]
    guard let k = table[a[2]] else { fail("모르는 키: \(a[2]). 쓸 수 있는 이름: " + table.keys.sorted().joined(separator: " ")) }
    keyTap(k.0, flags: k.1)
    usleep(200_000)
default:
    fail("모르는 명령: \(a[1])")
}
