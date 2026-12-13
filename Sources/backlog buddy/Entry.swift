import BacklogBuddyCore
import SwiftUI
import Foundation

@main
enum Entry {
    static func main() {
        #if DEBUG
        if CloudKitSchemaView.requested {
            SchemaApp.main()
            return
        }
        #endif
        // No Resume: macOS would restore the window from saved state (and photograph it after every
        // change to save that state). Saved state from a run without a restorable window reopens
        // nothing, so the app would start with no window. `MainWindowSetup` saves the frame instead.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        BacklogBuddyApp.main()
    }
}

#if DEBUG
private struct SchemaApp: App {
    var body: some Scene {
        Window("CloudKit Development Schema", id: "schema") {
            CloudKitSchemaView().frame(width: 480, height: 220)
        }
    }
}
#endif
