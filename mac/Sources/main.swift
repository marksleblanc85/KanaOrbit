import AppKit

let args = CommandLine.arguments, mode = args.count > 1 ? args[1] : "", folder = args.count > 2 ? args[2] : "."
let app = NSApplication.shared
switch mode {
case "--test": exit(SelfTest.run(folder))
case "--icon":
    for n in [16, 32, 128, 256, 512] {
        try! Artwork.icon(n).write(to: URL(fileURLWithPath: "\(folder)/icon_\(n)x\(n).png"))
        try! Artwork.icon(n * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(n)x\(n)@2x.png"))
    }
case "--live":
    app.setActivationPolicy(.regular)
    let live = LiveTest(folder)
    app.delegate = live
    app.run()
default:
    // Starting the app again replaces the running copy, so updating is just opening the new one.
    if let id = Bundle.main.bundleIdentifier {
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: id) where other != .current { other.terminate() }
    }
    app.setActivationPolicy(.accessory)
    let main = App()
    app.delegate = main
    app.run()
}
