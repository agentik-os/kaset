import DiggerKit
import Foundation

@MainActor
enum KasetDiggerHelperMain {
    static var server: HelperServer?

    static func start() {
        do {
            try HelperEnvironment.prepareDirectories()
        } catch {
            HelperEnvironment.logger.error("Could not create the Kaset DIGGER folder")
            exit(1)
        }
        guard let token = HelperEnvironment.makeToken() else {
            HelperEnvironment.logger.error("Could not generate a token")
            exit(1)
        }
        let server = HelperServer(token: token)
        do {
            try server.start()
        } catch {
            HelperEnvironment.logger.error("Could not start the loopback listener")
            exit(1)
        }
        Self.server = server
    }
}

MainActor.assumeIsolated {
    KasetDiggerHelperMain.start()
}

RunLoop.main.run()
