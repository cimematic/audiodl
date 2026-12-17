import SwiftUI
import AppKit

@main
enum AudioDLMain {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.contains("--help") || arguments.contains("-h") {
            CLIRunner.printUsage()
            exit(0)
        }
        if arguments.contains("--cli") {
            CLIRunner.run(arguments: arguments)
        }
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            Snapshotter.run(outputPath: arguments[index + 1])
        }
        if let index = arguments.firstIndex(of: "--selftest"), index + 1 < arguments.count {
            SelfTester.run(outputDirectory: arguments[index + 1])
        }
        AudioDLApp.main()
    }
}

struct AudioDLApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager = DownloadManager()

    var body: some Scene {
        WindowGroup("AudioDL") {
            ContentView()
                .environmentObject(manager)
        }
        .defaultSize(width: 900, height: 680)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(after: .newItem) {
                Button("다운로드 시작") { manager.startAll() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("모두 중지") { manager.stopAll() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!manager.isRunning)
            }
            CommandGroup(replacing: .appSettings) {
                Button("설정…") { manager.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .appInfo) {
                Button("저장 폴더 열기") { manager.openOutputFolder() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
