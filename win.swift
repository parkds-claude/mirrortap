// 화면에 떠 있는 iPhone 미러링 창을 찾아 "창번호 x y 너비 높이 배율" 을 찍는다. 없으면 종료값 1.
// 배율은 그 창이 놓인 화면의 것이다(레티나 2, 일반 화면 1). 그림 좌표 = 창 좌표 x 배율.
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
    // 폰 화면 창은 길쭉하다(세로든 가로든 긴 변이 짧은 변의 1.5배 이상). '시작하기' 안내 창은 거의 정사각형이고,
    // 메뉴 막대 조각은 짧은 변이 200 보다 작다. 둘은 건너뛴다.
    let long = max(width, height), short = min(width, height)
    if layer == 0 && short >= 200 && long * 2 >= short * 3 {
        let x = (b["X"] as? NSNumber)?.intValue ?? 0
        let y = (b["Y"] as? NSNumber)?.intValue ?? 0
        // 창 가운데가 놓인 화면의 배율을 읽는다. NSScreen 은 원점이 왼쪽 아래라서 y 를 뒤집는다.
        let mainH = NSScreen.screens.first?.frame.height ?? 0
        let center = NSPoint(x: Double(x) + Double(width) / 2, y: mainH - (Double(y) + Double(height) / 2))
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
        let scale = Int((screen?.backingScaleFactor ?? 2).rounded())
        print(w["kCGWindowNumber"] ?? 0, x, y, width, height, max(scale, 1))
        exit(0)
    }
}
exit(1)
