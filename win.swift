// 화면에 떠 있는 iPhone 미러링 창을 찾아 "창번호 x y 너비 높이" 를 찍는다. 없으면 종료값 1.
// 앱 이름 글자가 아니라 식별 이름(com.apple.ScreenContinuity)으로 찾는다. 언어 설정과 상관없다.
import AppKit
import CoreGraphics
import Foundation
let mirroringBundle = "com.apple.ScreenContinuity"
let wl = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in wl {
    let pid = (w["kCGWindowOwnerPID"] as? NSNumber)?.int32Value ?? 0
    guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == mirroringBundle else { continue }
    let b = w["kCGWindowBounds"] as? [String: Any] ?? [:]
    let width = (b["Width"] as? NSNumber)?.intValue ?? 0
    let height = (b["Height"] as? NSNumber)?.intValue ?? 0
    let layer = (w["kCGWindowLayer"] as? NSNumber)?.intValue ?? -1
    // 폰 화면 창은 세로로 길다. '시작하기' 안내 창과 메뉴 막대 조각은 건너뛴다.
    if layer == 0 && height > 400 && height > width * 3 / 2 {
        let x = (b["X"] as? NSNumber)?.intValue ?? 0
        let y = (b["Y"] as? NSNumber)?.intValue ?? 0
        print(w["kCGWindowNumber"] ?? 0, x, y, width, height)
        exit(0)
    }
}
exit(1)
