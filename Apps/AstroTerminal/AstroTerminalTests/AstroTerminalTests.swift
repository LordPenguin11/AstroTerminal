import Testing
import AstroTerminalUI
import AstroKit

@MainActor
struct AstroTerminalTests {

    // cr-30 — replace empty Xcode template stub with a real smoke test.
    //
    // `AppComposition.bootstrap()` is the composition root. It must construct
    // an `AppEnvironment` whose `registry.commands` contains the 8 TerminalFeature
    // commands (/help, /config get/set/list, /tab new/close/list, /theme).
    // If this drifts, the rest of the app silently breaks.
    @Test func bootstrap_registers_terminal_feature_commands() async {
        let env = AppComposition.bootstrap()
        #expect(env.registry.commands.count == 8)
    }
}
