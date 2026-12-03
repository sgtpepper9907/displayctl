// displayctl — soft-disconnect / reconnect external displays on macOS without unplugging.
// Uses the private CoreGraphics call CGSConfigureDisplayEnabled (same mechanism BetterDisplay uses).
//
//   displayctl list                 show displays (online + ones disabled by this tool)
//   displayctl off <name|id>        disable a display (layout reflows, monitor loses signal)
//   displayctl on  <name|id|all>    re-enable a display previously disabled
//   displayctl toggle <name|id>     flip state

import AppKit
import CoreGraphics
import Foundation

typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

let stateURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".displayctl-disabled.json")

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

func loadState() -> [String: String] {  // id -> name
    guard let d = try? Data(contentsOf: stateURL),
          let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
    return m
}

func saveState(_ s: [String: String]) {
    if let d = try? JSONEncoder().encode(s) { try? d.write(to: stateURL) }
}

func onlineDisplays() -> [(id: CGDirectDisplayID, name: String, main: Bool)] {
    var names: [CGDirectDisplayID: String] = [:]
    for s in NSScreen.screens {
        if let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            names[n.uint32Value] = s.localizedName
        }
    }
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetOnlineDisplayList(count, &ids, &count)
    return ids.map { ($0, names[$0] ?? "Display \($0)", CGDisplayIsMain($0) != 0) }
}

func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) {
    guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
          let sym = dlsym(h, "CGSConfigureDisplayEnabled") else {
        fail("CGSConfigureDisplayEnabled not available on this macOS version")
    }
    let fn = unsafeBitCast(sym, to: ConfigureEnabledFn.self)
    var cfg: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&cfg) == .success else { fail("CGBeginDisplayConfiguration failed") }
    let err = fn(cfg, id, enabled)
    guard err == .success else { CGCancelDisplayConfiguration(cfg); fail("CGSConfigureDisplayEnabled error \(err.rawValue)") }
    let c = CGCompleteDisplayConfiguration(cfg, .permanently)
    guard c == .success else { fail("CGCompleteDisplayConfiguration error \(c.rawValue)") }
}

// Resolve a name (case-insensitive substring) or numeric id against a list.
func resolve(_ q: String, in list: [(id: CGDirectDisplayID, name: String)]) -> (id: CGDirectDisplayID, name: String) {
    if let n = UInt32(q), let m = list.first(where: { $0.id == n }) { return m }
    let hits = list.filter { $0.name.lowercased().contains(q.lowercased()) }
    if hits.count == 1 { return hits[0] }
    if hits.isEmpty { fail("No display matches '\(q)'. Run: displayctl list") }
    fail("'\(q)' is ambiguous: " + hits.map { "\($0.name) [\($0.id)]" }.joined(separator: ", "))
}

// macOS reassigns display IDs across reboots/reconnects, so saved entries can go stale.
// Any saved ID that is currently online cannot be a display we disabled — drop it.
func prunedState() -> [String: String] {
    let state = loadState()
    let online = Set(onlineDisplays().map { String($0.id) })
    let pruned = state.filter { !online.contains($0.key) }
    if pruned.count != state.count { saveState(pruned) }
    return pruned
}

func cmdList() {
    let state = prunedState()
    func pad(_ s: String, _ n: Int) -> String { s.padding(toLength: max(n, s.count), withPad: " ", startingAt: 0) }
    let online = onlineDisplays()
    for d in online {
        print(pad(String(d.id), 10) + " " + pad(d.name, 24) + " online" + (d.main ? "  (main)" : ""))
    }
    for (id, name) in state.sorted(by: { $0.key < $1.key }) where !online.contains(where: { String($0.id) == id }) {
        print(pad(id, 10) + " " + pad(name, 24) + " DISABLED")
    }
}

func cmdOff(_ q: String) {
    let online = onlineDisplays()
    if online.count < 2 { fail("Refusing to disable the only active display (clamshell mode would leave you blind).") }
    let d = resolve(q, in: online.map { ($0.id, $0.name) })
    var state = prunedState().filter { $0.value != d.name }  // replace stale entries for this display
    state[String(d.id)] = d.name
    saveState(state)
    setEnabled(d.id, false)
    print("Disabled \(d.name) [\(d.id)]. Re-enable with: displayctl on \"\(d.name)\"")
}

func cmdOn(_ q: String) {
    var state = prunedState()
    let disabled = state.compactMap { k, v in UInt32(k).map { (id: $0, name: v) } }
    let targets: [(id: CGDirectDisplayID, name: String)]
    if q == "all" {
        targets = disabled
    } else if let n = UInt32(q) {
        targets = [resolve(String(n), in: disabled)]
    } else {
        // Same-named matches are the same physical display under old IDs; try them all.
        let hits = disabled.filter { $0.name.lowercased().contains(q.lowercased()) }
        if Set(hits.map { $0.name }).count > 1 {
            fail("'\(q)' is ambiguous: " + hits.map { "\($0.name) [\($0.id)]" }.joined(separator: ", "))
        }
        targets = hits.isEmpty ? [resolve(q, in: disabled)] : hits
    }
    if targets.isEmpty { print("Nothing to re-enable."); return }
    for d in targets {
        setEnabled(d.id, true)
        state.removeValue(forKey: String(d.id))
        print("Enabled \(d.name) [\(d.id)]")
    }
    saveState(state)
}

let args = Array(CommandLine.arguments.dropFirst())
switch (args.first, args.count) {
case ("list"?, _), (nil, _): cmdList()
case ("off"?, 2): cmdOff(args[1])
case ("on"?, 2): cmdOn(args[1])
case ("toggle"?, 2):
    let disabled = prunedState().compactMap { k, v in UInt32(k).map { (id: $0, name: v) } }
    let q = args[1]
    let isDisabled = disabled.contains { String($0.id) == q || $0.name.lowercased().contains(q.lowercased()) }
    isDisabled ? cmdOn(q) : cmdOff(q)
default:
    fail("usage: displayctl list | off <name|id> | on <name|id|all> | toggle <name|id>")
}
