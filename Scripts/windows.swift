// Lists the windows of one process for diagnostics: windows <pid>
import CoreGraphics
let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
for w in l where w["kCGWindowOwnerPID"] as? Int == Int(CommandLine.arguments[1]) {
    let b = w["kCGWindowBounds"] as! [String: Any]
    print(w["kCGWindowNumber"]!, "layer", w["kCGWindowLayer"]!, "x", b["X"]!, "y", b["Y"]!, "w", b["Width"]!, "h", b["Height"]!, "onscreen", w["kCGWindowIsOnscreen"] ?? 0)
}
let on = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]
print("ordinary windows on screen:", on.filter { $0["kCGWindowLayer"] as? Int == 0 }.count, " menu bar:", on.contains { $0["kCGWindowLayer"] as? Int == 24 && $0["kCGWindowOwnerName"] as? String == "Window Server" })
