import Foundation

/// Debug-only launch switches.
///
/// These exist so a screen can be reached from the command line without
/// scripting taps — `xcrun simctl launch <device> com.strums.app -openPlayer`
/// lands straight on the player. Useful for screenshots and for reproducing a
/// bug on a screen that is several navigations deep.
///
/// Compiled out of release builds entirely, so a shipped app cannot be talked
/// into a debug route by its launch arguments.
enum LaunchOptions {
    static var opensPlayerDirectly: Bool {
        #if DEBUG
        CommandLine.arguments.contains("-openPlayer")
        #else
        false
        #endif
    }

    static var opensTunerDirectly: Bool {
        #if DEBUG
        CommandLine.arguments.contains("-openTuner")
        #else
        false
        #endif
    }
}
