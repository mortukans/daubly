import SwiftData
import SwiftUI

@main
struct DaublyApp: App {
    @State private var store = Store()
    @State private var ads = Ads()
    @State private var settings = UserSettings()
    @State private var router = Router()
    private let storage = Storage.open()

    var body: some Scene {
        WindowGroup {
            RootView(storageFailed: storage.failed)
                .environment(store)
                .environment(ads)
                .environment(settings)
                .environment(router)
                .tint(Theme.cobalt)
                .modelContainer(storage.container)
        }
    }
}

/// Opens the database. A broken file never stops the app: it falls back to memory and says so.
struct Storage {
    let container: ModelContainer
    let failed: Bool

    static func open() -> Storage {
        let schema = Schema([Painting.self])
        let temporary = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        if !LaunchOptions.demoData,
           let container = try? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)]) {
            return Storage(container: container, failed: false)
        }
        do {
            let container = try ModelContainer(for: schema, configurations: [temporary])
            return Storage(container: container, failed: !LaunchOptions.demoData)
        } catch {
            fatalError("SwiftData cannot even open a database in memory: \(error)")
        }
    }
}
