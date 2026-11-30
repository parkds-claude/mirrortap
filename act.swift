// 마우스 · 키보드 신호를 보낸다. 좌표는 화면 좌표(포인트)다. 마우스를 되돌리지 않는다.
// 쓰는 법:
//   act where | act front | act perm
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
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
    e.flags = []   // 사람이 Control 을 누르고 있어도 누르기가 오른쪽 누르기로 바뀌지 않게 한다
    e.post(tap: .cghidEventTap)
    if t == .leftMouseUp { mouseIsDown = false }
}
// 신호 처리 안에서는 CoreGraphics 나 usleep 을 부르면 안 된다(멈춤이 날 수 있다). 여기서는 표시만 세운다.
// 손을 떼고 끝내는 일은 nap 이 보통 흐름에서 한다.
var interrupted: Int32 = 0
for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { _ in interrupted = 1 }
}
func stopIfInterrupted() {
    if interrupted == 0 { return }
    if mouseIsDown {
        let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: mouseDownAt, mouseButton: .left)
        e?.flags = []
        e?.post(tap: .cghidEventTap)
        mouseIsDown = false
        usleep(100_000)
    }
    FileHandle.standardError.write("끊겼다. 누르고 있던 마우스는 뗐다.\n".data(using: .utf8)!)
    exit(130)
}
// 기다린다. 10ms 마다 끊김 표시를 본다. 길게 누르는 도중에 끊겨도 0.01초 안에 손을 뗀다.
func nap(_ us: UInt32) {
    var left = us
    while left > 0 {
        stopIfInterrupted()
        let step = min(left, 10_000)
        usleep(step)
        left -= step
    }
    stopIfInterrupted()
}
// 손쉬운 사용 권한이 없으면 신호가 조용히 버려진다. 성공한 것처럼 끝나지 않게 먼저 본다.
func requireAccessibility() {
    if !AXIsProcessTrusted() {
        fail("손쉬운 사용 권한이 없다. 신호를 보내지 않았다. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 이 도구를 부르는 앱을 허용한다.", 9)
    }
}
// 경고: 키보드 신호는 맨 앞 앱으로 간다. 맨 앞 앱이 iPhone 미러링이 아니면 보내지 않는다.
// typed: 이미 친 글자 수. 0 이면 아무것도 치지 않은 것(종료값 4), 1 이상이면 치다 멈춘 것(종료값 10)이다.
func requireMirroringFront(typed: Int = 0, total: Int = 0) {
    requireAccessibility()
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
    if front == mirroringBundle {
        requireNoPasswordField(sent: typed > 0 ? "\(total)글자 가운데 앞의 \(typed)글자만 쳤다." : "아무 글자도 치지 않았다.")
        return
    }
    if typed > 0 {
        fail("치는 도중 맨 앞 앱이 바뀌었다(\(front)). \(total)글자 가운데 앞의 \(typed)글자만 쳤다. 나머지는 치지 않았다. 다시 칠 때는 화면을 보고 남은 글만 친다.", 10)
    }
    fail("맨 앞 앱이 iPhone 미러링이 아니다(\(front)). 아무 글자도 치지 않았다.", 4)
}
// 보조 키를 진짜 키 신호로 누른 채 키 하나를 누른다. 표시값(flags)만 붙이면 미러링이 버린다는 기록이 있다.
func keyTapWithCommand(_ code: CGKeyCode) {
    let cmd: CGKeyCode = 55
    let down = CGEvent(keyboardEventSource: src, virtualKey: cmd, keyDown: true)!
    down.flags = .maskCommand; down.post(tap: .cghidEventTap); nap(40_000)
    for isDown in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: isDown)!
        e.flags = .maskCommand; e.post(tap: .cghidEventTap); nap(30_000)
    }
    let up = CGEvent(keyboardEventSource: src, virtualKey: cmd, keyDown: false)!
    up.flags = []; up.post(tap: .cghidEventTap); nap(40_000)
}
// 경고: 마우스 신호는 그 자리의 맨 위 창으로 간다. 맨 위 창이 iPhone 미러링이 아니면 보내지 않는다.
// 2026-11-30 에 다른 앱 창이 미러링 창을 덮은 것을 모르고 눌러서 누르기 3번이 그 앱에 닿았다.
// 창 목록은 앞에서 뒤 순서다. 미러링 창을 만나기 전에 다른 앱의 창이 그 자리를 덮고 있으면 거절한다.
// 건너뛰는 것은 둘뿐이다: 미러링 앱 자신의 떠 있는 조각(도구 막대), 그리고 아래 목록의 앱이 띄운 떠 있는 창.
// 목록의 앱은 화면을 통째로 덮는 투명 막을 늘 띄워 둔다. 누르기를 받지 않는다.
// 다른 앱의 막 때문에 막히면 MIRRORTAP_PASS_THROUGH 에 그 앱의 식별 이름을 쉼표로 이어 준다. 사람이 정한다.
let passThrough: Set<String> = {
    var s: Set<String> = ["com.apple.dock", "com.apple.WindowManager"]
    for b in (ProcessInfo.processInfo.environment["MIRRORTAP_PASS_THROUGH"] ?? "").split(separator: ",") {
        s.insert(b.trimmingCharacters(in: .whitespaces))
    }
    return s
}()
// 창 목록과 자리를 받아, 그 자리의 맨 위 창이 미러링이면 nil, 아니면 거절하는 까닭을 돌려준다. 시험할 수 있게 따로 둔다.
func coverReason(_ wl: [[String: Any]], _ p: CGPoint, bundleOf: (Int32) -> String) -> String? {
    for w in wl {
        guard let b = w["kCGWindowBounds"] as? [String: Any] else { continue }
        let r = CGRect(x: (b["X"] as? NSNumber)?.doubleValue ?? 0, y: (b["Y"] as? NSNumber)?.doubleValue ?? 0,
                       width: (b["Width"] as? NSNumber)?.doubleValue ?? 0, height: (b["Height"] as? NSNumber)?.doubleValue ?? 0)
        if !r.contains(p) { continue }
        if ((w["kCGWindowAlpha"] as? NSNumber)?.doubleValue ?? 1) <= 0 { continue }
        let layer = (w["kCGWindowLayer"] as? NSNumber)?.intValue ?? 0
        let bundle = bundleOf((w["kCGWindowOwnerPID"] as? NSNumber)?.int32Value ?? 0)
        if bundle == mirroringBundle {
            if layer == 0 { return nil }   // 미러링 창이 그 자리의 맨 위다
            continue                       // 미러링 앱의 도구 막대 같은 떠 있는 조각
        }
        if layer != 0 && passThrough.contains(bundle) { continue }
        return "그 자리(\(Int(p.x)),\(Int(p.y)))를 다른 창이 덮고 있다(\(bundle), layer \(layer))."
    }
    return "그 자리(\(Int(p.x)),\(Int(p.y)))에 미러링 창이 없다."
}
func liveCoverReason(_ p: CGPoint) -> String? {
    let wl = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return coverReason(wl, p, bundleOf: { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier ?? "?" })
}
func requireMirroringAt(_ p: CGPoint, moved: Bool = false) {
    let tail = moved ? " 마우스는 그 자리로 옮겼지만 누르지 않았다." : " 마우스 신호를 보내지 않았다."
    requireAccessibility()
    if let why = liveCoverReason(p) { fail(why + tail, 5) }
}
// 미러링 창 안에 암호 칸이 있으면 잠금 화면이다. 글자 인식과 달리 언어와 상관없다.
// 잠금 화면에서 글자를 치면 맥 로그인 암호 칸에 들어간다. 그래서 신호를 보내기 전마다 본다.
func hasSecureField(_ el: AXUIElement, _ depth: Int) -> Bool {
    if depth > 12 { return false }
    var role: CFTypeRef?
    if AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &role) == .success, (role as? String) == "AXSecureTextField" { return true }
    var kids: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &kids) == .success, let arr = kids as? [AXUIElement] else { return false }
    for k in arr.prefix(200) where hasSecureField(k, depth + 1) { return true }
    return false
}
func requireNoPasswordField(sent: String) {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: mirroringBundle).first else { return }
    if hasSecureField(AXUIElementCreateApplication(app.processIdentifier), 0) {
        fail("iPhone 미러링 창에 암호 칸이 있다(잠금 화면). " + sent + " 사용자가 맥 로그인 암호를 직접 넣어야 한다.", 8)
    }
}
func keyTap(_ code: CGKeyCode) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        e.flags = []
        e.post(tap: .cghidEventTap)
        nap(30_000)
    }
}

guard a.count >= 2 else { fail("쓰는 법: act where|front|perm|covertest|restore|hover|click|press|scroll|type|key") }
switch a[1] {
case "where":
    let l = CGEvent(source: nil)!.location
    print(l.x, l.y)
case "front":
    print(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")
case "covertest":
    // 쓰는 법: act covertest <x> <y> <"식별이름:layer:x:y:너비:높이" ...>   앞에서 뒤 순서. 신호를 보내지 않는다.
    let p = CGPoint(x: num(2), y: num(3))
    var names: [Int32: String] = [:]
    var wl: [[String: Any]] = []
    for (i, spec) in a.dropFirst(4).enumerated() {
        let f = spec.split(separator: ":").map(String.init)
        guard f.count == 6, let layer = Int(f[1]), let x = Double(f[2]), let y = Double(f[3]), let w = Double(f[4]), let h = Double(f[5]) else { fail("창 꼴이 틀리다: \(spec)") }
        names[Int32(i + 1)] = f[0]
        wl.append(["kCGWindowLayer": layer, "kCGWindowOwnerPID": i + 1, "kCGWindowAlpha": 1.0,
                   "kCGWindowBounds": ["X": x, "Y": y, "Width": w, "Height": h]])
    }
    if let why = coverReason(wl, p, bundleOf: { names[$0] ?? "?" }) { fail(why, 5) }
    print("ok")
case "perm":
    // 권한을 읽기만 한다. 권한 창을 띄우지 않는다.
    print("accessibility=\(AXIsProcessTrusted() ? 1 : 0) screen=\(CGPreflightScreenCaptureAccess() ? 1 : 0)")
case "restore":
    mouse(.mouseMoved, CGPoint(x: num(2), y: num(3))); nap(200_000)
case "hover":
    let p = CGPoint(x: num(2), y: num(3))
    requireMirroringAt(p)
    mouse(.mouseMoved, p); nap(200_000)
case "click":
    let p = CGPoint(x: num(2), y: num(3))
    requireNoPasswordField(sent: "누르지 않았다.")
    requireMirroringAt(p)
    mouse(.mouseMoved, p); nap(200_000)
    requireMirroringAt(p, moved: true)   // 기다리는 0.2초 사이에 다른 창이 덮었는지 다시 본다
    mouse(.leftMouseDown, p); nap(80_000)
    mouse(.leftMouseUp, p)
    // 경고: 이 기다림을 지우지 말 것. 프로그램이 바로 끝나면 '손 뗌' 신호가 빠져 길게 누르기가 된다(2026-11-30).
    nap(300_000)
case "press":
    let p = CGPoint(x: num(2), y: num(3))
    let ms = num(4)
    guard ms >= 100, ms <= 5000 else { fail("ms 는 100 에서 5000 사이다") }
    requireNoPasswordField(sent: "누르지 않았다.")
    requireMirroringAt(p)
    mouse(.mouseMoved, p); nap(200_000)
    requireMirroringAt(p, moved: true)
    mouse(.leftMouseDown, p); nap(UInt32(ms * 1000))
    mouse(.leftMouseUp, p)
    nap(300_000)
case "scroll":
    let p = CGPoint(x: num(2), y: num(3))
    let dx = Int32(num(4)), dy = Int32(num(5))
    requireNoPasswordField(sent: "쓸어 넘기지 않았다.")
    requireMirroringAt(p)
    mouse(.mouseMoved, p); nap(200_000)
    requireMirroringAt(p, moved: true)
    let steps: Int32 = 10
    for i in 0..<steps {
        // 걸음마다 그 자리의 맨 위 창을 다시 본다. 도중에 다른 창이 덮으면 남은 걸음을 보내지 않는다.
        if i > 0, let why = liveCoverReason(p) { fail(why + " 쓸어 넘기기를 \(steps) 걸음 가운데 \(i) 걸음에서 멈췄다.", 11) }
        // 나눈 나머지는 마지막 걸음에 더한다.
        let last = (i == steps - 1)
        let sy = dy / steps + (last ? dy % steps : 0), sx = dx / steps + (last ? dx % steps : 0)
        CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: sy, wheel2: sx, wheel3: 0)!.post(tap: .cghidEventTap)
        nap(20_000)
    }
    nap(300_000)
case "type":
    guard a.count == 3 else { fail("쓰는 법: act type <글>") }
    let total = a[2].count
    var typed = 0
    for ch in a[2] {
        requireMirroringFront(typed: typed, total: total)   // 긴 글을 치는 도중에 맨 앞 앱이 바뀌면 멈춘다
        let u = Array(String(ch).utf16)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)!
            e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
            e.flags = []   // 사람이 Command 같은 키를 누르고 있어도 글자가 단축키가 되지 않게 한다
            e.post(tap: .cghidEventTap)
            nap(25_000)
        }
        typed += 1
    }
    nap(200_000)
case "key":
    guard a.count == 3 else { fail("쓰는 법: act key <이름>") }
    // cmd: true 는 Command 를 누른 채 누른다. home · switcher · spotlight 는 Apple 이 밝힌 iPhone 미러링 단축키다(Cmd+1, 2, 3).
    let table: [String: (code: CGKeyCode, cmd: Bool)] = [
        "return": (36, false), "delete": (51, false), "escape": (53, false), "tab": (48, false), "space": (49, false),
        "up": (126, false), "down": (125, false), "left": (123, false), "right": (124, false),
        "selectall": (0, true),   // 붙여넣기는 두지 않는다. 맥 클립보드가 통째로 폰에 들어간다
        "home": (18, true), "switcher": (19, true), "spotlight": (20, true),
    ]
    guard let k = table[a[2]] else { fail("모르는 키: \(a[2]). 쓸 수 있는 이름: " + table.keys.sorted().joined(separator: " ")) }
    requireMirroringFront()
    if k.cmd { keyTapWithCommand(k.code) } else { keyTap(k.code) }
    nap(200_000)
default:
    fail("모르는 명령: \(a[1])")
}
