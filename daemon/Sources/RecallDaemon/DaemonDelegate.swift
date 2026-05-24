// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Combine
import Foundation
import RecallCore
import RecallKit
import SwiftData

@MainActor
final class DaemonDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: CaptureCoordinator?
    private var pipeline: Pipeline?
    private var database: Database?
    private var apiServer: APIServer?
    private var apiTask: Task<Void, Error>?
    private var rulesWatcher: FileWatcher?
    private var rules: RulesEngine?
    private var recallStore: RecallStore?
    private var apiToken: String?
    private var settingsCancellables = Set<AnyCancellable>()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let locator = VaultLocator()
        try? locator.ensureExists()

        do {
            let store = try RecallStore()
            self.recallStore = store
            SampleData.seedIfEmpty(store.container)
            let projectFetch = FetchDescriptor<Project>()
            if let projects = try? store.container.mainContext.fetch(projectFetch) {
                ProjectEmbedder.shared.warmUp(projects: projects)
            }
        } catch {
            NSLog("Recall tracker store failed: %@", "\(error)")
        }

        let coordinator = CaptureCoordinator()
        self.coordinator = coordinator

        do {
            let database = try Database(url: locator.indexDatabaseURL)
            try MigrationRunner(database: database).apply(MigrationRunner.bundled())
            let vault = MarkdownVault(locator: locator)
            let indexer = Indexer(database: database)
            let loadedRules = Self.loadOrCopyInstructions(locator: locator)
            self.rules = loadedRules
            coordinator.captureIntervalSeconds = loadedRules?.config.captureIntervalSeconds ?? 10
            let pipeline = Pipeline(vault: vault, indexer: indexer, rules: loadedRules, database: database)
            self.database = database
            self.pipeline = pipeline
            coordinator.onFrame = { frame in
                Task { await pipeline.process(frame: frame) }
            }

            if let store = recallStore {
                Task {
                    await pipeline.setProposalHandler { [weak store] title, details in
                        Task { @MainActor in
                            guard let store else { return }
                            let context = store.container.mainContext
                            if let matched = ProgressMatcher.shared.findMatchingTask(
                                title: title,
                                details: details,
                                appBundle: nil,
                                in: context
                            ) {
                                store.suggestProgress(on: matched)
                                return
                            }
                            let projectFetch = FetchDescriptor<Project>()
                            let projects = (try? context.fetch(projectFetch)) ?? []
                            let active = projects.filter { $0.archivedAt == nil }
                            let suggested = ProjectEmbedder.shared
                                .suggest(for: title + " " + details, in: active)
                            store.proposeTask(title: title, details: details, project: suggested)
                        }
                    }
                }
            }

            let instructionsURL = locator.instructionsURL
            let watcher = FileWatcher(url: instructionsURL) { [weak self] in
                guard let self else { return }
                Task { @MainActor in
                    self.rules?.reload(from: instructionsURL)
                    if let interval = self.rules?.config.captureIntervalSeconds {
                        self.coordinator?.captureIntervalSeconds = interval
                    }
                }
            }
            watcher.start()
            self.rulesWatcher = watcher

            let extractor = makeExtractor()
            Task { await pipeline.setExtractor(extractor) }

            let settings = TrackerSettings.shared
            Publishers.MergeMany(
                settings.$cloudModel.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cloudKeyPresent.dropFirst().map { _ in () }.eraseToAnyPublisher()
            )
            .sink { [weak self] in self?.rebuildExtractor() }
            .store(in: &settingsCancellables)

            if let token = try? TokenStore().ensureExists() {
                self.apiToken = token
                let tracker = recallStore.map(RecallStoreTrackerService.init(store:))
                let memory = MemoryServiceImpl(
                    database: database,
                    locator: locator,
                    backendProvider: { await MainActor.run { TrackerSettings.shared.makeLLMBackend() } }
                )
                let server = APIServer(
                    config: .init(token: token),
                    database: database,
                    locator: locator,
                    tracker: tracker,
                    memory: memory
                )
                self.apiServer = server
                self.apiTask = Task { try await server.start() }
                NSLog("Recall API listening on http://127.0.0.1:7878")
                NSLog("Recall API token: %@", token)
            }
        } catch {
            NSLog("Recall daemon failed to start: %@", "\(error)")
        }

        evaluatePermissions()
    }

    func applicationDidBecomeActive(_ note: Notification) {
        evaluatePermissions()
    }

    @MainActor
    private func makeExtractor() -> any Extractor {
        let s = TrackerSettings.shared
        let local = HeuristicExtractor()
        guard let key = s.cloudKey() else { return local }
        let cloud = GeminiExtractor(model: s.cloudModel, apiKey: key)
        return RedactingCloudExtractor(cloud: cloud, local: local)
    }

    @MainActor
    private func rebuildExtractor() {
        guard let pipeline else { return }
        let extractor = makeExtractor()
        Task { await pipeline.setExtractor(extractor) }
    }

    func applicationWillTerminate(_ note: Notification) {
        rulesWatcher?.stop()
        coordinator?.stop()
        let server = apiServer
        apiTask?.cancel()
        Task { try? await server?.shutdown() }
        SingleInstance.release()
    }

    @MainActor
    private static func loadOrCopyInstructions(locator: VaultLocator) -> RulesEngine? {
        let url = locator.instructionsURL
        if !FileManager.default.fileExists(atPath: url.path) {
            if let bundledURL = RulesEngine.bundledDefaultURL {
                try? FileManager.default.copyItem(at: bundledURL, to: url)
            }
        }
        if let engine = try? RulesEngine.load(from: url) { return engine }
        return try? RulesEngine.loadBundledDefault()
    }

    private func evaluatePermissions() {
        switch PermissionsCheck.screenCapture() {
        case .granted:
            coordinator?.start()
        case .denied:
            // Terminal/Cursor permission does not cover this binary — request
            // Screen Recording for RecallDaemon specifically.
            _ = PermissionsCheck.requestScreenCapture()
            if PermissionsCheck.screenCapture() == .granted {
                coordinator?.start()
            } else {
                NSLog("Recall: Screen Recording permission required for RecallDaemon (not Terminal).")
                NSLog("Recall: Open Settings and enable RecallDaemon, or run: swift run recallctl ocr")
                if let url = PermissionsCheck.screenCaptureSettingsURL as URL? {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}
