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
let rawArgs = CommandLine.arguments
// 마우스 명령(hover, click, press, scroll)의 끝에 "--win 창번호 x y 너비 높이" 를 붙일 수 있다. 그 부분을 떼어 낸 것이 a 다.
// 다른 명령에서는 떼지 않는다. type 이 치는 글이 "--win" 일 수 있다.
let winFlagAt: Int? = (rawArgs.count >= 2 && ["hover", "click", "press", "scroll"].contains(rawArgs[1])) ? rawArgs.firstIndex(of: "--win") : nil
let a = winFlagAt.map { Array(rawArgs[..<$0]) } ?? rawArgs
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
// 지금 맨 앞 앱의 식별 이름. 두 가지로 묻고, 둘 다 미러링이라고 할 때만 미러링으로 본다.
//   1) NSWorkspace.frontmostApplication. 이 값은 실행 고리(run loop)가 돌아야 갱신된다는 지적이 있다. 읽기 전에 고리를 한 번 돌린다.
//   2) 손쉬운 사용으로 묻는 "지금 초점이 있는 앱". 그때그때 묻는 값이다.
// 2) 를 세 번 물어도 읽지 못하면 "?" 를 돌려준다. 그러면 검사가 거절한다. 1) 하나만 믿고 신호를 보내지 않는다:
// 그 값이 늦으면 글자가 다른 앱으로 간다. 모르면 하지 않는다.
// 창 목록의 맨 위 창으로 짐작하지도 않는다: 맥 화면이 잠겨도 뒤의 앱을 맨 앞이라고 한다.
func axFocusedBundle() -> String? {
    let sys = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(sys, 0.3)
    var app: CFTypeRef?
    if AXUIElementCopyAttributeValue(sys, kAXFocusedApplicationAttribute as CFString, &app) == .success, let el = app {
        var pid: pid_t = 0
        guard AXUIElementGetPid(el as! AXUIElement, &pid) == .success else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }
    // 시스템에 묻는 길은 실제 맥에서 자주 실패한다(2026-12-01, 오류 -25204, 미러링이 맨 앞일 때도).
    // 그때는 미러링 앱에 직접 묻는다: "네가 맨 앞이냐". 이것도 그때그때 묻는 값이다.
    return mirroringSaysFront().map { $0 ? mirroringBundle : notMirroring }
}
// 미러링 앱이 스스로 맨 앞이 아니라고 할 때 쓰는 이름. 어떤 앱의 식별 이름과도 같지 않다.
let notMirroring = "?not-mirroring"
// 미러링 앱의 AXFrontmost. 앱이 없거나 읽지 못하면 nil.
func mirroringSaysFront() -> Bool? {
    guard let m = NSRunningApplication.runningApplications(withBundleIdentifier: mirroringBundle).first else { return nil }
    let ae = AXUIElementCreateApplication(m.processIdentifier)
    AXUIElementSetMessagingTimeout(ae, 0.5)
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(ae, kAXFrontmostAttribute as CFString, &v) == .success, let b = v as? Bool else { return nil }
    return b
}
// 두 답을 하나로 정한다. 시험할 수 있게 따로 둔다.
func decideFront(workspace: String, focused: String?) -> String {
    guard let f = focused else { return "?" }          // 초점 앱을 읽지 못함: 모른다
    if workspace == mirroringBundle && f != mirroringBundle { return f }
    if workspace != mirroringBundle && f == mirroringBundle { return workspace }
    return workspace
}
// 맥 화면이 잠겨 있는지: 1 잠김, 0 열림, nil 모름(세션 값을 읽지 못함). 잠겨 있으면 키보드 입력이 맥의 로그인 암호 칸으로 간다.
func macLockState() -> Int? {
    guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
    return ((d["CGSSessionScreenIsLocked"] as? Bool) == true || (d["CGSSessionScreenIsLocked"] as? Int) == 1) ? 1 : 0
}
// 신호를 보내도 되는지로 바꾼 값. 모르면 잠긴 것으로 다룬다(모르면 하지 않는다).
func lockedFrom(_ state: Int?) -> Bool { state != 0 }
func macScreenLocked() -> Bool { lockedFrom(macLockState()) }
// 시험 때는 이 값을 바꿔 끼운다.
var macLocked: () -> Bool = macScreenLocked
func liveFrontBundle() -> String {
    // 맥 화면이 잠겨 있으면 다른 값이 무엇이든 미러링이 맨 앞이 아니다.
    if macLocked() { return "com.apple.loginwindow" }
    RunLoop.current.run(until: Date().addingTimeInterval(0.005))
    let ws = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
    // 초점이 있는 앱을 못 읽으면 두 번 더 묻는다. 그래도 못 읽으면 모르는 것("?")이다.
    var focused = axFocusedBundle()
    var tries = 0
    while focused == nil && tries < 2 { pause(30_000); focused = axFocusedBundle(); tries += 1 }
    return decideFront(workspace: ws, focused: focused)
}
// 시험 때는 이 값을 바꿔 끼운다(act inttest). 보내는 코드 안에 시험용 갈림길을 두지 않으려는 것이다.
var frontBundle: () -> String = liveFrontBundle
// 짧게 기다린다. 시험 때는 기다리지 않게 바꿔 끼운다(act inttest).
var pause: (UInt32) -> Void = { usleep($0) }
// 신호를 보내는 한 곳. 시험 때는 보내지 않고 세는 것으로 바꿔 끼운다(act inttest).
var sunk = 0
var send: (CGEvent?) -> Void = { $0?.post(tap: .cghidEventTap) }
// 신호를 만드는 일. 시험 때는 만들지 못한 경우(nil)를 흉내 낸다.
var failMaking = false
// 신호를 만든다. 만들지 못하면 누르고 있던 마우스와 키를 떼고 끝낸다(강제로 풀다 죽으면 눌린 채 남는다).
func made(_ e: CGEvent?) -> CGEvent {
    if let e = e, !failMaking { return e }
    releaseHeldKeys()
    if mouseIsDown {
        let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: mouseDownAt, mouseButton: .left)
        up?.flags = []
        send(up)
        mouseIsDown = false
        pause(100_000)
    }
    fail("신호를 만들지 못했다. 누르고 있던 마우스와 키는 뗐다. 일부 신호가 나갔을 수 있다. 화면을 다시 본다.", 13)
}
var mouseIsDown = false
var mouseDownAt = CGPoint.zero
func mouse(_ t: CGEventType, _ p: CGPoint) {
    // 누르는 신호 바로 앞에서 끊김 표시를 본다. 느린 검사 도중에 끊겼으면 누르지 않고 끝낸다.
    if t == .leftMouseDown { stopIfInterrupted() }
    let e = made(CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left))
    e.flags = []   // 사람이 Control 을 누르고 있어도 누르기가 오른쪽 누르기로 바뀌지 않게 한다
    // 누른 표시는 신호를 만든 뒤에 세운다. 만들지 못했는데 표시가 서 있으면 누른 적 없는 마우스를 떼게 된다.
    if t == .leftMouseDown { mouseIsDown = true; mouseDownAt = p }
    send(e)
    if t == .leftMouseUp { mouseIsDown = false }
}
// 신호 처리 안에서는 CoreGraphics 나 usleep 을 부르면 안 된다(멈춤이 날 수 있다). 여기서는 표시만 세운다.
// 손을 떼고 끝내는 일은 nap 이 보통 흐름에서 한다.
var interrupted: Int32 = 0
for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { _ in interrupted = 1 }
}
// 지금 누르고 있는 키. 끊기면 거꾸로 순서로 뗀다. 떼지 않으면 맥에 Command 같은 키가 눌린 채 남는다.
var heldKeys: [CGKeyCode] = []
var keysSent = 0
var typedSoFar = 0, typedTotal = 0   // type 이 지금까지 친 글자 수와 전체 글자 수
func stopIfInterrupted() {
    if interrupted == 0 { return }
    releaseHeldKeys()
    if mouseIsDown {
        let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: mouseDownAt, mouseButton: .left)
        e?.flags = []
        send(e)
        mouseIsDown = false
        pause(100_000)
    }
    FileHandle.standardError.write("끊겼다. 누르고 있던 마우스와 키는 뗐다.\n".data(using: .utf8)!)
    exit(130)
}
// 기다린다. 10ms 마다 끊김 표시를 본다. 길게 누르는 도중에 끊겨도 0.01초 안에 손을 뗀다.
func nap(_ us: UInt32) {
    var left = us
    while left > 0 {
        stopIfInterrupted()
        let step = min(left, 10_000)
        pause(step)
        left -= step
    }
    stopIfInterrupted()
}
// 손쉬운 사용 권한이 없으면 신호가 조용히 버려진다. 성공한 것처럼 끝나지 않게 먼저 본다.
// partial: 이미 일부를 보냈으면 true. 그때는 종료값 10 을 낸다(9 는 아무것도 보내지 않았다는 뜻이다).
func requireAccessibility(partial: Bool = false, sent: String = "신호를 보내지 않았다.") {
    if !AXIsProcessTrusted() {
        releaseHeldKeys()
        fail("손쉬운 사용 권한이 없다. " + sent + " 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 이 도구를 부르는 앱을 허용한다.", partial ? 10 : 9)
    }
}
// 경고: 키보드 신호는 맨 앞 앱으로 간다. 맨 앞 앱이 iPhone 미러링이 아니면 보내지 않는다.
// 맨 앞 앱의 식별 이름과 이미 친 글자 수를 받아, 계속해도 되면 nil, 아니면 (종료값, 까닭)을 돌려준다.
// typed 가 0 이면 아무것도 치지 않은 것(종료값 4), 1 이상이면 치다 멈춘 것(종료값 10)이다. 시험할 수 있게 따로 둔다.
func frontProblem(front: String, typed: Int, total: Int) -> (Int32, String)? {
    if front == mirroringBundle { return nil }
    if typed > 0 {
        return (10, "치는 도중 맨 앞 앱이 바뀌었다(\(front)). \(total)글자 가운데 앞의 \(typed)글자만 쳤다. 나머지는 치지 않았다. 다시 칠 때는 화면을 보고 남은 글만 친다.")
    }
    if front == "?" { return (4, "맨 앞 앱을 읽지 못했다(손쉬운 사용이 초점이 있는 앱을 알려 주지 않았다). 아무 글자도 치지 않았다. 한 번 다시 한다.") }
    return (4, "맨 앞 앱이 iPhone 미러링이 아니다(\(front)). 아무 글자도 치지 않았다.")
}
// 마우스 신호를 보내도 되는지 맨 앞 앱으로 본다. 되면 nil. 시험할 수 있게 따로 둔다.
func mouseFrontProblem(_ front: String) -> String? {
    if front == mirroringBundle { return nil }
    return front == "?" ? "맨 앞 앱을 읽지 못했다(손쉬운 사용이 초점이 있는 앱을 알려 주지 않았다)." : "맨 앞 앱이 iPhone 미러링이 아니다(\(front))."
}
// 누르고 있는 키를 모두 뗀다. 실패해서 끝낼 때 쓴다.
func releaseHeldKeys() {
    for code in heldKeys.reversed() {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
        e?.flags = []
        send(e)
    }
    // 떼는 신호가 나갈 틈을 준다. 바로 끝나면 신호가 빠져 키가 눌린 채 남을 수 있다(마우스에서 겪은 일과 같다).
    if !heldKeys.isEmpty { pause(60_000) }
    heldKeys.removeAll()
}
// 맥 화면이 잠겼으면 끝낸다. 아무것도 보내지 않았으면 8, 일부를 보낸 뒤면 10 이다.
func requireMacUnlocked(sent: String, partial: Bool = false) {
    if macLocked() {
        releaseHeldKeys()
        fail("맥 화면이 잠겨 있다(또는 잠겼는지 읽지 못했다). " + sent + " 사용자가 맥을 직접 풀어야 한다.", partial ? 10 : 8)
    }
}
func requireMirroringFront(typed: Int = 0, total: Int = 0) {
    requireMacUnlocked(sent: typed > 0 ? "\(total)글자 가운데 앞의 \(typed)글자만 쳤다." : "아무 글자도 치지 않았다.", partial: typed > 0)
    requireAccessibility(partial: typed > 0, sent: typed > 0 ? "\(total)글자 가운데 앞의 \(typed)글자만 쳤다." : "신호를 보내지 않았다.")
    let front = frontBundle()
    if let (code, why) = frontProblem(front: front, typed: typed, total: total) {
        releaseHeldKeys()
        fail(why, code)
    }
    requireNoPasswordField(sent: typed > 0 ? "\(total)글자 가운데 앞의 \(typed)글자만 쳤다." : "아무 글자도 치지 않았다.", partial: typed > 0)
}
// 키 하나를 누르거나 뗀다. 누른 키는 heldKeys 에 적어 두었다가 뗄 때 지운다.
// 누르는 신호마다 맨 앞 앱을 다시 본다. 떼는 신호는 늘 보낸다(눌린 채 남기지 않으려는 것이다).
func postKey(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, unicode: [UniChar]? = nil) {
    let e = made(CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down))
    if let u = unicode { e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
    e.flags = flags
    if down {
        stopIfInterrupted()   // 누르는 신호 바로 앞에서 끊김 표시를 본다
        requireMacUnlocked(sent: keysSent > 0 ? (typedTotal > 0 ? "\(typedTotal)글자 가운데 앞의 \(typedSoFar)글자만 쳤다." : "단축키의 일부 키만 보냈다. 누르던 키는 뗐다.") : "아무 키도 보내지 않았다.", partial: keysSent > 0)
        let front = frontBundle()
        stopIfInterrupted()   // 맨 앞 앱을 묻는 사이에 끊겼으면 누르지 않는다
        if front != mirroringBundle {
            let partial = keysSent > 0
            releaseHeldKeys()
            let how = typedTotal > 0 ? "\(typedTotal)글자 가운데 앞의 \(typedSoFar)글자만 쳤다." : (partial ? "단축키의 일부 키만 보냈다. 누르던 키는 뗐다." : "아무 키도 보내지 않았다.")
            fail("키를 보내는 도중 맨 앞 앱이 바뀌었다(\(front)). " + how, partial ? 10 : 4)
        }
        heldKeys.append(code); keysSent += 1
    }
    send(e)
    if !down, let i = heldKeys.lastIndex(of: code) { heldKeys.remove(at: i) }
}
// 보조 키를 진짜 키 신호로 누른 채 키 하나를 누른다. 표시값(flags)만 붙이면 미러링이 버린다는 기록이 있다.
func keyTapWithCommand(_ code: CGKeyCode) {
    let cmd: CGKeyCode = 55
    postKey(cmd, down: true, flags: .maskCommand); nap(40_000)
    postKey(code, down: true, flags: .maskCommand); nap(30_000)
    postKey(code, down: false, flags: .maskCommand); nap(30_000)
    postKey(cmd, down: false, flags: []); nap(40_000)
}
func keyTap(_ code: CGKeyCode) {
    postKey(code, down: true, flags: []); nap(30_000)
    postKey(code, down: false, flags: []); nap(30_000)
}
// 경고: 마우스 신호는 그 자리의 맨 위 창으로 간다. 맨 위 창이 iPhone 미러링이 아니면 보내지 않는다.
// 2026-11-30 에 다른 앱 창이 미러링 창을 덮은 것을 모르고 눌러서 누르기 3번이 그 앱에 닿았다.
// 창 목록은 앞에서 뒤 순서다. 미러링 창을 만나기 전에 다른 앱의 창이 그 자리를 덮고 있으면 거절한다.
// 건너뛰는 것은 하나뿐이다: Dock 이나 창 관리자가 Dock 층(layer 20)에 띄운 창 가운데 미러링 창의 보이는 부분을 통째로 덮는 것.
// 두 앱은 그 층에 화면 전체의 투명 막을 늘 띄워 둔다. 이것까지 거절하면 어떤 누르기도 할 수 없다.
// 그 창이 정말 누르기를 받지 않는지는 알 수 없다. 그래서 맨 앞 앱 검사를 함께 한다(requireMirroringAt).
// Launchpad 나 Mission Control 이 떠 있으면 맨 앞 앱이 미러링이 아니므로 거기서 거절된다.
// 투명도가 0 인 창도 건너뛰지 않는다. 보이지 않아도 누르기를 받을 수 있다.
// 미러링 앱 자신의 떠 있는 조각도 건너뛰지 않는다. 폰 화면이 아니라 그 조각이 눌리기 때문이다.
// 이 목록을 늘리는 길(환경 변수 같은 것)은 두지 않는다.
let passThrough: Set<String> = ["com.apple.dock", "com.apple.WindowManager"]
let dockLayer = 20
func rectOf(_ w: [String: Any]) -> CGRect? {
    guard let b = w["kCGWindowBounds"] as? [String: Any] else { return nil }
    return CGRect(x: (b["X"] as? NSNumber)?.doubleValue ?? 0, y: (b["Y"] as? NSNumber)?.doubleValue ?? 0,
                  width: (b["Width"] as? NSNumber)?.doubleValue ?? 0, height: (b["Height"] as? NSNumber)?.doubleValue ?? 0)
}
// screens: 화면들의 넓이(창 목록과 같은 좌표). 미러링 창이 화면 밖으로 일부 나가 있을 때, 보이는 부분만 견준다.
// expectId: 묶음 명령이 넘긴 창 번호. 있으면 그 번호의 창만 누를 창으로 받는다. 미러링 앱의 다른 보통 창(안내 창 같은 것)이 덮고 있으면 거절한다.
func coverReason(_ wl: [[String: Any]], _ p: CGPoint, screens: [CGRect] = [], expectId: Int? = nil, bundleOf: (Int32) -> String) -> String? {
    // 그 자리에 있는 미러링 창(보통 창)의 넓이. 투명 막인지 가릴 때 쓴다.
    var mirror: CGRect? = nil
    for w in wl {
        guard let r = rectOf(w), r.contains(p), (w["kCGWindowLayer"] as? NSNumber)?.intValue == 0,
              bundleOf((w["kCGWindowOwnerPID"] as? NSNumber)?.int32Value ?? 0) == mirroringBundle else { continue }
        if let id = expectId, (w["kCGWindowNumber"] as? NSNumber)?.intValue != id { continue }
        mirror = r; break
    }
    guard let whole = mirror else { return "그 자리(\(Int(p.x)),\(Int(p.y)))에 미러링 창이 없다." }
    // 그 자리가 놓인 화면 안에 보이는 부분. 화면을 모르면 창 전체다.
    let mirrorRect = screens.first(where: { $0.contains(p) }).map { whole.intersection($0) } ?? whole
    for w in wl {
        guard let r = rectOf(w) else { continue }
        if !r.contains(p) { continue }
        let layer = (w["kCGWindowLayer"] as? NSNumber)?.intValue ?? 0
        let bundle = bundleOf((w["kCGWindowOwnerPID"] as? NSNumber)?.int32Value ?? 0)
        if bundle == mirroringBundle {
            if layer == 0 {
                if let id = expectId, (w["kCGWindowNumber"] as? NSNumber)?.intValue != id {
                    return "그 자리(\(Int(p.x)),\(Int(p.y)))를 iPhone 미러링의 다른 창이 덮고 있다. 폰 화면 창이 아니다."
                }
                return nil   // 누를 미러링 창이 그 자리의 맨 위다
            }
            return "그 자리(\(Int(p.x)),\(Int(p.y)))를 iPhone 미러링의 떠 있는 조각이 덮고 있다(layer \(layer)). 폰 화면이 아니다."
        }
        // Dock 층의 창이 미러링 창의 보이는 부분을 통째로 덮을 때만 건너뛴다. Dock 막대처럼 작은 창은 누르기를 받는다.
        if layer == dockLayer && passThrough.contains(bundle) && r.contains(mirrorRect) { continue }
        return "그 자리(\(Int(p.x)),\(Int(p.y)))를 다른 창이 덮고 있다(\(bundle), layer \(layer))."
    }
    return "그 자리(\(Int(p.x)),\(Int(p.y)))에 미러링 창이 없다."
}
// 묶음 명령이 넘겨준 미러링 창(번호와 위치). 마우스 신호 직전에 이 창이 그 자리에 그대로 있는지 본다.
// 좌표를 셈한 뒤 창이 움직였으면 같은 화면 좌표가 폰의 다른 자리가 된다.
struct ExpectedWindow { let id: Int; let rect: CGRect }
var expectedWindow: ExpectedWindow? = nil
// 창 목록에서 그 번호의 창을 찾아 위치가 같은지 본다. 같으면 nil. 시험할 수 있게 따로 둔다.
func windowMovedReason(_ wl: [[String: Any]], _ ex: ExpectedWindow) -> String? {
    for w in wl where (w["kCGWindowNumber"] as? NSNumber)?.intValue == ex.id {
        guard let r = rectOf(w) else { break }
        // 묶음 명령은 소수점을 버린 값을 넘긴다. 창 위치에 소수가 있어도 같다고 보도록 1포인트 안의 차이는 허락한다.
        let same = abs(r.minX - ex.rect.minX) < 1 && abs(r.minY - ex.rect.minY) < 1 && abs(r.width - ex.rect.width) < 1 && abs(r.height - ex.rect.height) < 1
        return same ? nil : "iPhone 미러링 창이 움직였거나 크기가 바뀌었다(위치 \(ex.rect.minX),\(ex.rect.minY) 크기 \(ex.rect.width)x\(ex.rect.height) → 위치 \(r.minX),\(r.minY) 크기 \(r.width)x\(r.height))."
    }
    return "iPhone 미러링 창(번호 \(ex.id))이 사라졌다."
}
// 화면에 보이는 창의 목록(앞에서 뒤 순서)과 화면들의 넓이를 지금 한 번 읽는다.
func snapshot() -> (wl: [[String: Any]], screens: [CGRect]) {
    let wl = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
    CGGetActiveDisplayList(16, &ids, &n)
    return (wl, ids.prefix(Int(n)).map { CGDisplayBounds($0) })
}
// 창 목록 하나로 두 가지를 함께 본다: 묶어 넘긴 창이 그대로인지, 다른 창이 덮지 않았는지. 되면 nil.
// 두 판정이 서로 다른 순간의 목록을 보면, 그사이 창이 움직였을 때 옛 좌표가 통과할 수 있다. 시험할 수 있게 따로 둔다.
func windowProblem(_ wl: [[String: Any]], _ p: CGPoint, screens: [CGRect], expected: ExpectedWindow?, bundleOf: (Int32) -> String) -> String? {
    if let ex = expected, let why = windowMovedReason(wl, ex) { return why }
    return coverReason(wl, p, screens: screens, expectId: expected?.id, bundleOf: bundleOf)
}
// 마우스 신호를 보내도 되는지 지금 상태로 본다: 창이 그대로인지, 덮였는지(창 목록 한 번), 맨 앞 앱이 미러링인지. 되면 nil.
func liveMouseProblem(_ p: CGPoint) -> String? {
    let snap = snapshot()
    if let why = windowProblem(snap.wl, p, screens: snap.screens, expected: expectedWindow,
                               bundleOf: { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier ?? "?" }) { return why }
    // 맨 앞 앱도 본다. Launchpad 나 Mission Control 이 떠 있으면 맨 앞 앱이 미러링이 아니다.
    return mouseFrontProblem(frontBundle())
}
func requireMirroringAt(_ p: CGPoint, moved: Bool = false) {
    let tail = moved ? " 마우스는 그 자리로 옮겼지만 누르지 않았다." : " 마우스 신호를 보내지 않았다."
    requireMacUnlocked(sent: moved ? "마우스는 그 자리로 옮겼지만 누르지 않았다." : "마우스 신호를 보내지 않았다.")
    requireAccessibility(sent: moved ? "마우스는 그 자리로 옮겼지만 누르지 않았다." : "신호를 보내지 않았다.")
    if let why = liveMouseProblem(p) { fail(why + tail, 5) }
    stopIfInterrupted()
}
// 쓸어 넘기기의 스크롤 신호를 만든다. 10걸음으로 나누고, 나눈 나머지는 마지막 걸음에 더한다.
// 경고: 걸음마다 자리(location)를 박는다. 박지 않으면 신호가 그때의 마우스 자리로 간다.
// 사람이 마우스를 옮기면 다른 앱이 스크롤된다.
func scrollEvents(_ p: CGPoint, _ dx: Int32, _ dy: Int32) -> [CGEvent] {
    let steps: Int32 = 10
    var out: [CGEvent] = []
    for i in 0..<steps {
        let last = (i == steps - 1)
        let sy = dy / steps + (last ? dy % steps : 0), sx = dx / steps + (last ? dx % steps : 0)
        let e = made(CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: sy, wheel2: sx, wheel3: 0))
        e.location = p
        e.flags = []
        out.append(e)
    }
    return out
}
// 쓸어 넘기기의 걸음을 차례로 보낸다. 걸음마다 끊김 표시와 지금 상태(창이 그대로인지, 덮였는지, 맨 앞 앱)를 다시 본다.
// 도중에 달라지면 남은 걸음을 보내지 않는다(종료값 11). cover 는 시험 때 바꿔 끼운다.
func postScroll(_ p: CGPoint, _ dx: Int32, _ dy: Int32, cover: (CGPoint) -> String? = liveMouseProblem) {
    let events = scrollEvents(p, dx, dy)
    for (i, e) in events.enumerated() {
        if i > 0, let why = cover(p) { fail(why + " 쓸어 넘기기를 \(events.count) 걸음 가운데 \(i) 걸음에서 멈췄다.", 11) }
        stopIfInterrupted()   // 검사하는 사이에 끊겼으면 보내지 않는다. 보내는 신호 바로 앞이다
        send(e)
        nap(20_000)
    }
}
// 미러링 창 안에 암호 칸이 있으면 잠금 화면이다. 글자 인식과 달리 언어와 상관없다.
// 잠금 화면에서 글자를 치면 맥 로그인 암호 칸에 들어간다. 그래서 신호를 보내기 전마다 본다.
enum LockLook { case found, clear, unknown }
// 요소 하나를 읽은 결과. role 이 nil 이면 종류를 읽지 못한 것, kids 가 nil 이면 자식을 읽지 못한 것이다.
struct AXNode<N> { let role: String?; let kids: [N]? }
// 창 구조를 훑는다. 다 훑지 못하면 unknown 이다: 종류나 자식을 읽지 못함, 너무 깊음(12 넘음), 자식이 너무 많음(200 넘음), 시간이 다 됨.
// 읽는 방법을 인자로 받는다. 가짜 나무로 시험할 수 있게 하려는 것이다(act axtest).
func lookForSecureField<N>(_ el: N, _ depth: Int, read: (N) -> AXNode<N>, expired: () -> Bool = { false }) -> LockLook {
    if depth > 12 || expired() { return .unknown }
    let node = read(el)
    guard let role = node.role else { return .unknown }
    if role == "AXSecureTextField" { return .found }
    guard let kids = node.kids else { return .unknown }
    if kids.count > 200 { return .unknown }
    var result = LockLook.clear
    for k in kids {
        switch lookForSecureField(k, depth + 1, read: read, expired: expired) {
        case .found: return .found
        case .unknown: result = .unknown
        case .clear: break
        }
    }
    return result
}
// 진짜 창 요소를 읽는다. 자식이 없는 끝 요소는 빈 목록이다. 다른 오류는 읽지 못한 것(nil)이다.
// expired: 시간이 다 됐는지. 종류를 읽은 뒤 자식을 읽기 전에도 본다. 다 됐으면 자식을 읽지 않고 "읽지 못함"으로 돌려준다.
func readAX(_ el: AXUIElement, expired: () -> Bool = { false }) -> AXNode<AXUIElement> {
    var role: CFTypeRef?
    let roleStr = AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &role) == .success ? (role as? String) : nil
    if expired() { return AXNode(role: roleStr, kids: nil) }
    var kids: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &kids)
    if err == .noValue || err == .attributeUnsupported { return AXNode(role: roleStr, kids: []) }
    guard err == .success, let arr = kids as? [AXUIElement] else { return AXNode(role: roleStr, kids: nil) }
    return AXNode(role: roleStr, kids: arr)
}
// 미러링 앱의 창 구조에서 암호 칸을 찾는다. nil 은 앱이 켜져 있지 않은 것이다.
// 요소 하나를 읽는 데 0.5초까지 기다린다. 시작하고 1.5초가 지나면 새 읽기를 시작하지 않고 모름으로 끝낸다.
// 그때 하고 있던 읽기 하나는 끝까지 가므로, 가장 길면 2초쯤 걸린다.
func lookAtMirroringLock() -> LockLook? {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: mirroringBundle).first else { return nil }
    let el = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(el, 0.5)
    let deadline = Date().addingTimeInterval(1.5)
    let expired = { Date() > deadline }
    return lookForSecureField(el, 0, read: { readAX($0, expired: expired) }, expired: expired)
}
// partial: 이미 일부를 보냈으면 true. 그때는 종료값 10 을 낸다(8 은 아무것도 보내지 않았다는 뜻이다).
func requireNoPasswordField(sent: String, partial: Bool = false) {
    let code: Int32 = partial ? 10 : 8
    switch lookAtMirroringLock() {
    case .some(.clear): stopIfInterrupted(); return
    case .none:
        releaseHeldKeys()
        fail("iPhone 미러링 앱이 켜져 있지 않다. " + sent, partial ? 10 : 1)
    case .some(.found):
        releaseHeldKeys()
        fail("iPhone 미러링 창에 암호 칸이 있다(잠금 화면). " + sent + " 사용자가 맥 로그인 암호를 직접 넣어야 한다.", code)
    case .some(.unknown):
        releaseHeldKeys()
        fail("iPhone 미러링 창의 구조를 다 읽지 못해서 잠겼는지 알 수 없다. " + sent, code)
    }
}
// "--win 창번호 x y 너비 높이" 가 있으면 그 창이 그대로인지 신호 직전에 본다(liveMouseProblem).
if let i = winFlagAt {
    let r = rawArgs
    guard r.count == i + 6, let id = Int(r[i + 1]), let x = Double(r[i + 2]), let y = Double(r[i + 3]), let w = Double(r[i + 4]), let h = Double(r[i + 5]) else {
        fail("쓰는 법: ... --win <창번호> <x> <y> <너비> <높이>")
    }
    expectedWindow = ExpectedWindow(id: id, rect: CGRect(x: x, y: y, width: w, height: h))
}
// 명령마다 받는 인자의 수(명령 이름 뒤). 남거나 모자라면 거절한다. 시험용 명령 가운데 수가 정해지지 않은 것은 여기 없다.
let arity: [String: ClosedRange<Int>] = [
    "where": 0...0, "front": 0...0, "perm": 0...0, "lockcheck": 0...0, "maclocked": 0...0,
    "restore": 2...2, "hover": 2...2, "click": 2...2, "press": 3...3, "scroll": 4...4, "type": 1...1, "key": 1...1,
    "scrolltest": 4...4, "inttest": 1...1, "locktest": 1...1,
]
if a.count >= 2, let r = arity[a[1]], !r.contains(a.count - 2) {
    fail("\(a[1]) 의 인자 수가 틀리다(받은 것 \(a.count - 2)개). 신호를 보내지 않았다.")
}
guard a.count >= 2 else { fail("쓰는 법: act where|front|perm|lockcheck|covertest|movetest|fronttest|axtest|scrolltest|inttest|restore|hover|click|press|scroll|type|key [--win 창번호 x y 너비 높이]") }
switch a[1] {
case "where":
    guard let l = CGEvent(source: nil)?.location else { fail("마우스의 자리를 읽지 못했다.", 1) }
    print(l.x, l.y)
case "front":
    print(frontBundle())
case "fronttest":
    // 쓰는 법: act fronttest <맨 앞 앱의 식별 이름> <친 글자 수> <전체 글자 수>   신호를 보내지 않는다.
    // act fronttest decide <NSWorkspace 의 답> <초점 앱의 답 또는 none> 은 두 답을 하나로 정하는 규칙을 본다.
    if a.count == 5, a[2] == "decide" { print(decideFront(workspace: a[3], focused: a[4] == "none" ? nil : a[4])); exit(0) }
    // act fronttest <식별 이름> mouse 는 마우스 신호의 판정을 본다.
    if a.count == 4, a[3] == "mouse" {
        if let why = mouseFrontProblem(a[2]) { fail(why, 5) }
        print("ok"); exit(0)
    }
    guard a.count == 5 else { fail("쓰는 법: act fronttest <식별 이름> <친 글자 수> <전체 글자 수>  또는  act fronttest <식별 이름> mouse") }
    if let (code, why) = frontProblem(front: a[2], typed: Int(num(3)), total: Int(num(4))) { fail(why, code) }
    print("ok")
case "inttest":
    // 쓰는 법: act inttest mouse|key|scroll|scrollcover|held|mousedown|keyfront0|keyfront1|nomake|nomakeheld|maclock|maclockkey|maclockmid   끊김과 멈춤을 본다. 신호를 보내지 않고 센다.
    // 진짜 조작이 쓰는 함수(mouse, postKey, postScroll, stopIfInterrupted)를 그대로 부른다.
    guard a.count == 3 else { fail("쓰는 법: act inttest mouse|key|scroll|scrollcover|held|mousedown|keyfront0|keyfront1|nomake|nomakeheld|maclock|maclockkey|maclockmid") }
    send = { _ in sunk += 1 }
    pause = { _ in }
    macLocked = { false }                     // 이 맥의 잠금 상태에 기대지 않는다. 잠금을 보는 경우만 true 로 바꾼다
    var fronts = [mirroringBundle]            // frontBundle 이 차례로 내줄 답. 마지막 답을 되풀이한다
    frontBundle = { fronts.count > 1 ? fronts.removeFirst() : fronts[0] }
    atexit { print("sunk=\(sunk) held=\(heldKeys.count) down=\(mouseIsDown ? 1 : 0)") }
    let p = CGPoint(x: 10, y: 10)
    switch a[2] {
    case "mouse": interrupted = 1; mouse(.leftMouseDown, p)                  // 누르기 전에 끊김: 신호 0개
    case "key": interrupted = 1; postKey(0, down: true, flags: [])            // 키 누르기 전에 끊김: 신호 0개
    case "scroll": interrupted = 1; postScroll(p, 0, -100, cover: { _ in nil })   // 쓸어 넘기기 전에 끊김: 신호 0개
    case "scrollcover":                                                        // 3걸음 뒤 다른 창이 덮음: 신호 3개, 종료값 11
        var calls = 0
        postScroll(p, 0, -100, cover: { _ in calls += 1; return calls >= 3 ? "덮였다." : nil })
    case "held":                                                               // 키 2개를 누른 채 끊김: 누름 2 + 뗌 2 = 4
        postKey(55, down: true, flags: .maskCommand); postKey(18, down: true, flags: .maskCommand)
        interrupted = 1; stopIfInterrupted()
    case "keyfront0":                                                          // 키를 보내기 전에 맨 앞 앱이 다른 앱: 신호 0개, 종료값 4
        fronts = ["com.x.other"]
        postKey(55, down: true, flags: .maskCommand)
    case "keyfront1":                                                          // 키 하나를 누른 뒤 맨 앞 앱이 바뀜: 누름 1 + 뗌 1 = 2, 종료값 10
        fronts = [mirroringBundle, "com.x.other"]
        postKey(55, down: true, flags: .maskCommand); postKey(18, down: true, flags: .maskCommand)
    case "nomake":                                                             // 누르는 신호를 만들지 못함: 신호 0개, 누른 표시 없음, 종료값 13
        failMaking = true
        mouse(.leftMouseDown, p)
    case "nomakeheld":                                                         // 키 하나를 누른 뒤 다음 신호를 만들지 못함: 누름 1 + 뗌 1 = 2, 종료값 13
        postKey(55, down: true, flags: .maskCommand)
        failMaking = true
        postKey(18, down: true, flags: .maskCommand)
    case "maclockkey":                                                         // 맥이 잠긴 채 키를 누르려 함: 신호 0개, 종료값 8
        macLocked = { true }
        frontBundle = liveFrontBundle
        postKey(0, down: true, flags: [])
    case "maclockmid":                                                         // 키 하나를 누른 뒤 맥이 잠김: 누름 1 + 뗌 1 = 2, 종료값 10
        postKey(55, down: true, flags: .maskCommand)
        macLocked = { true }
        postKey(18, down: true, flags: .maskCommand)
    case "maclock":                                                            // 맥 화면이 잠겨 있으면 맨 앞 앱은 로그인 창이다
        macLocked = { true }
        print(liveFrontBundle()); exit(0)
    case "mousedown":                                                          // 마우스를 누른 채 끊김: 누름 1 + 뗌 1 = 2
        mouse(.leftMouseDown, p)
        interrupted = 1; stopIfInterrupted()
    default: fail("쓰는 법: act inttest mouse|key|scroll|scrollcover|held|mousedown|keyfront0|keyfront1|nomake|nomakeheld|maclock|maclockkey|maclockmid")
    }
    print("끊김을 놓쳤다")   // 여기 오면 안 된다
case "scrolltest":
    // 쓰는 법: act scrolltest <x> <y> <dx> <dy>   만들 스크롤 신호의 자리와 양을 찍는다. 신호를 보내지 않는다.
    let p = CGPoint(x: num(2), y: num(3))
    var sumX: Int64 = 0, sumY: Int64 = 0, pinned = true
    let ev = scrollEvents(p, Int32(num(4)), Int32(num(5)))
    for e in ev {
        if e.location != p { pinned = false }
        sumY += e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        sumX += e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
    }
    print("steps=\(ev.count) pinned=\(pinned ? 1 : 0) dx=\(sumX) dy=\(sumY)")
case "axtest":
    // 쓰는 법: act axtest <나무>   가짜 창 구조로 암호 칸 찾기를 본다. 신호를 보내지 않는다.
    // 나무: G(자식,자식,...) 묶음, L 끝 요소, S 암호 칸, R 종류를 읽지 못한 요소, C 자식을 읽지 못한 요소, D<숫자> 그만큼 깊은 묶음, W<숫자> 자식이 그만큼 많은 묶음.
    // 둘째 인자 <n> 을 주면 요소를 n개 읽은 뒤부터 시간이 다 된 것으로 본다(시간 제한 시험).
    guard a.count == 3 || a.count == 4 else { fail("쓰는 법: act axtest <나무> [n]") }
    let expireAfter = a.count == 4 ? Int(num(3)) : Int.max
    var readCount = 0
    final class T { var role: String? = "AXGroup"; var kids: [T]? = [] }
    let chars = Array(a[2]); var pos = 0
    func parse() -> T {
        guard pos < chars.count else { fail("나무 꼴이 틀리다") }
        let c = chars[pos]; pos += 1
        let t = T()
        func number() -> Int { var n = 0; while pos < chars.count, let d = chars[pos].wholeNumberValue { n = n * 10 + d; pos += 1 }; return n }
        switch c {
        case "L": break
        case "S": t.role = "AXSecureTextField"
        case "R": t.role = nil
        case "C": t.kids = nil
        case "D": var cur = t; for _ in 0..<number() { let k = T(); cur.kids = [k]; cur = k }
        case "W": t.kids = (0..<number()).map { _ in T() }
        case "G":
            guard pos < chars.count, chars[pos] == "(" else { fail("나무 꼴이 틀리다") }
            pos += 1; var ks: [T] = []
            while pos < chars.count, chars[pos] != ")" { ks.append(parse()); if pos < chars.count, chars[pos] == "," { pos += 1 } }
            guard pos < chars.count else { fail("나무 꼴이 틀리다") }
            pos += 1; t.kids = ks
        default: fail("나무 꼴이 틀리다: \(c)")
        }
        return t
    }
    switch lookForSecureField(parse(), 0, read: { readCount += 1; return AXNode(role: $0.role, kids: $0.kids) }, expired: { readCount >= expireAfter }) {
    case .clear: print("clear")
    case .found: print("found"); exit(8)
    case .unknown: print("unknown"); exit(8)
    }
case "movetest":
    // 쓰는 법: act movetest <기대 번호> <x> <y> <너비> <높이> <"번호:x:y:너비:높이" ...>   창이 그대로인지의 판정을 본다. 신호를 보내지 않는다.
    guard a.count >= 7, let id = Int(a[2]) else { fail("쓰는 법: act movetest <번호> <x> <y> <너비> <높이> <창...>") }
    let ex = ExpectedWindow(id: id, rect: CGRect(x: num(3), y: num(4), width: num(5), height: num(6)))
    var wl: [[String: Any]] = []
    for spec in a.dropFirst(7) {
        let f = spec.split(separator: ":").compactMap { Double($0) }
        guard f.count == 5 else { fail("창 꼴이 틀리다: \(spec)") }
        wl.append(["kCGWindowNumber": Int(f[0]), "kCGWindowBounds": ["X": f[1], "Y": f[2], "Width": f[3], "Height": f[4]]])
    }
    if let why = windowMovedReason(wl, ex) { fail(why, 5) }
    print("ok")
case "covertest":
    // 쓰는 법: act covertest <x> <y> <"식별이름:layer:x:y:너비:높이" ...> ["screen:x:y:너비:높이" ...]   창은 앞에서 뒤 순서. 신호를 보내지 않는다.
    let p = CGPoint(x: num(2), y: num(3))
    var names: [Int32: String] = [:]
    var wl: [[String: Any]] = []
    var screens: [CGRect] = []
    var expectId: Int? = nil
    var bound: ExpectedWindow? = nil
    for (i, spec) in a.dropFirst(4).enumerated() {
        let f = spec.split(separator: ":").map(String.init)
        if f.count == 5, f[0] == "screen", let x = Double(f[1]), let y = Double(f[2]), let w = Double(f[3]), let h = Double(f[4]) {
            screens.append(CGRect(x: x, y: y, width: w, height: h)); continue
        }
        if f.count == 2, f[0] == "expect", let id = Int(f[1]) { expectId = id; continue }   // 기대하는 창 번호. 창 번호는 줄 선 차례(1부터)다
        // "bind:번호:x:y:너비:높이" 는 묶음 명령이 넘긴 창(번호와 위치)이다. 주면 창 묶기와 가림 판정을 같은 목록으로 함께 본다.
        if f.count == 6, f[0] == "bind", let id = Int(f[1]), let x = Double(f[2]), let y = Double(f[3]), let w = Double(f[4]), let h = Double(f[5]) {
            bound = ExpectedWindow(id: id, rect: CGRect(x: x, y: y, width: w, height: h)); continue
        }
        guard f.count == 6, let layer = Int(f[1]), let x = Double(f[2]), let y = Double(f[3]), let w = Double(f[4]), let h = Double(f[5]) else { fail("창 꼴이 틀리다: \(spec)") }
        _ = i
        let num = wl.count + 1   // 창 번호는 창이 줄 선 차례다(1부터). screen, expect, bind 는 세지 않는다
        names[Int32(num)] = f[0]
        wl.append(["kCGWindowLayer": layer, "kCGWindowOwnerPID": num, "kCGWindowNumber": num, "kCGWindowBounds": ["X": x, "Y": y, "Width": w, "Height": h]])
    }
    if let b = bound {
        if let why = windowProblem(wl, p, screens: screens, expected: b, bundleOf: { names[$0] ?? "?" }) { fail(why, 5) }
    } else if let why = coverReason(wl, p, screens: screens, expectId: expectId, bundleOf: { names[$0] ?? "?" }) { fail(why, 5) }
    print("ok")
case "lockcheck":
    // 미러링 창에 암호 칸이 있는지만 읽는다. 신호를 보내지 않는다. clear(0), found(8), unknown(8), norun(1), noaccess(9).
    // 손쉬운 사용 권한이 없으면 창 구조를 읽을 수 없다. "모름"과 가려서 알린다.
    if !AXIsProcessTrusted() { print("noaccess"); exit(9) }
    switch lookAtMirroringLock() {
    case .some(.clear): print("clear")
    case .some(.found): print("found"); exit(8)
    case .some(.unknown): print("unknown"); exit(8)
    case .none: print("norun"); exit(1)
    }
case "maclocked":
    // 맥 화면이 잠겨 있으면 1, 아니면 0, 읽지 못하면 unknown 을 찍는다. 신호를 보내지 않는다.
    if let v = macLockState() { print(v) } else { print("unknown") }
case "locktest":
    // 쓰는 법: act locktest 0|1|unknown   읽은 값을 신호를 보내도 되는지로 바꾸는 규칙을 본다. 신호를 보내지 않는다.
    print(lockedFrom(a[2] == "unknown" ? nil : Int(a[2])) ? "locked" : "open")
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
    requireMirroringAt(p)   // 자리 검사가 먼저다. 미러링 창이 없으면 여기서 끝난다
    requireNoPasswordField(sent: "누르지 않았다.")
    mouse(.mouseMoved, p); nap(200_000)
    requireNoPasswordField(sent: "마우스는 그 자리로 옮겼지만 누르지 않았다.")   // 그사이 잠금 화면이 떴는지 다시 본다(길면 2초쯤 걸린다)
    requireMirroringAt(p, moved: true)   // 맨 위 창 검사가 마지막이다. 누르는 신호 바로 앞에서 본다
    mouse(.leftMouseDown, p); nap(80_000)
    mouse(.leftMouseUp, p)
    // 경고: 이 기다림을 지우지 말 것. 프로그램이 바로 끝나면 '손 뗌' 신호가 빠져 길게 누르기가 된다(2026-11-30).
    nap(300_000)
case "press":
    let p = CGPoint(x: num(2), y: num(3))
    let ms = num(4)
    guard ms >= 100, ms <= 5000 else { fail("ms 는 100 에서 5000 사이다") }
    requireMirroringAt(p)   // 자리 검사가 먼저다. 미러링 창이 없으면 여기서 끝난다
    requireNoPasswordField(sent: "누르지 않았다.")
    mouse(.mouseMoved, p); nap(200_000)
    requireNoPasswordField(sent: "마우스는 그 자리로 옮겼지만 누르지 않았다.")
    requireMirroringAt(p, moved: true)   // 맨 위 창 검사가 마지막이다
    mouse(.leftMouseDown, p); nap(UInt32(ms * 1000))
    mouse(.leftMouseUp, p)
    nap(300_000)
case "scroll":
    let p = CGPoint(x: num(2), y: num(3))
    let dx = Int32(num(4)), dy = Int32(num(5))
    requireMirroringAt(p)   // 자리 검사가 먼저다. 미러링 창이 없으면 여기서 끝난다
    requireNoPasswordField(sent: "쓸어 넘기지 않았다.")
    mouse(.mouseMoved, p); nap(200_000)
    requireNoPasswordField(sent: "마우스는 그 자리로 옮겼지만 쓸어 넘기지 않았다.")
    requireMirroringAt(p, moved: true)   // 맨 위 창 검사가 마지막이다
    postScroll(p, dx, dy)
    nap(300_000)
case "type":
    guard a.count == 3 else { fail("쓰는 법: act type <글>") }
    let total = a[2].count
    var typed = 0
    typedTotal = total
    for ch in a[2] {
        requireMirroringFront(typed: typed, total: total)   // 긴 글을 치는 도중에 맨 앞 앱이 바뀌면 멈춘다
        let u = Array(String(ch).utf16)
        // flags 를 비운다. 사람이 Command 같은 키를 누르고 있어도 글자가 단축키가 되지 않게 한다.
        postKey(0, down: true, flags: [], unicode: u); nap(25_000)
        postKey(0, down: false, flags: [], unicode: u); nap(25_000)
        typed += 1; typedSoFar = typed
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
