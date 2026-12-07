// Sends one command to a running Debug build of Halo (Halo/Support/DebugHooks.swift, Docs/TESTING.md).
// Usage: swift Scripts/debug.swift open
//        swift Scripts/debug.swift settings:4
// Release builds ignore it: the hooks are not compiled in.
import Foundation

guard CommandLine.arguments.count == 2 else {
    print("usage: swift Scripts/debug.swift <command>")
    exit(1)
}
DistributedNotificationCenter.default().postNotificationName(
    .init("com.jakeflavin.halo.debug"), object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)
RunLoop.main.run(until: Date().addingTimeInterval(0.3))
