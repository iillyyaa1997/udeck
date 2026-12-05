import AppKit
import UDeckCore
import UDeckKit

switch LaunchArguments.read(Array(CommandLine.arguments.dropFirst())) {
case .run:
    break
case .version:
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? UDeckRelease.version)
    exit(0)
case .unknown(let word):
    FileHandle.standardError.write(Data("uDeck: no option \(word). It opens with none; --version says which it is\n".utf8))
    exit(64)
}

// An accessory application: present, but not in the Dock and not in the window
// cycler. The panel is a floating panel rather than a window, so there is
// nothing here for either to show.
let application = NSApplication.shared
guard OnlyCopy.enter(UDeckPaths.fromEnvironment().root) else { exit(0) }
Drafts.shared.keep(in: UDeckPaths.fromEnvironment().root)
FeedLogWriter.shared.keep(in: UDeckPaths.fromEnvironment().root)
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
