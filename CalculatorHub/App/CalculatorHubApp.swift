import SwiftUI
import SwiftData

/// Calculator Hub for iPhone: a native SwiftUI rewrite of the Android app (tgopinath/android-utility-portfolio,
/// apps/calculator-hub). Everything stays on the iPhone; only the currency converter goes online, for rates.
@main
struct CalculatorHubApp: App {
    @State private var settings = AppSettings()
    @State private var rates = RateStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .localized()
                .environment(settings)
                .environment(rates)
                .preferredColorScheme(settings.theme == .system ? nil : (settings.theme == .dark ? .dark : .light))
        }
        .modelContainer(for: AppSchema.models)
    }
}

/// A tool to open, with the inputs of a history entry when it was reopened from History.
struct ToolRoute: Hashable {
    let toolId: String
    var payload: String? = nil
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("Tools", systemImage: "square.grid.2x2") }
            NavigationStack { HistoryView() }
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var category: ToolCategory?

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        List {
            if searching {
                let hits = Catalog.all.filter { $0.matches(query) }
                if hits.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    Section("Results") { ForEach(hits) { ToolRow(tool: $0) } }
                }
            } else {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            CategoryChip(title: "All", selected: category == nil) { category = nil }
                            ForEach(Catalog.categories) { c in
                                CategoryChip(title: c.title, selected: category == c) { category = category == c ? nil : c }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                }
                if category == nil {
                    let favorites = settings.favoriteIds.compactMap(Catalog.tool)
                    if !favorites.isEmpty { Section("Favourites") { ForEach(favorites) { ToolRow(tool: $0) } } }
                    let recents = settings.recentIds.compactMap(Catalog.tool).filter { !settings.isFavorite($0.id) }
                    if !recents.isEmpty {
                        Section {
                            ForEach(recents.prefix(4)) { ToolRow(tool: $0) }
                        } header: {
                            HStack { Text("Recent"); Spacer(); Button("Clear") { settings.clearRecents() }.font(.footnote) }
                        }
                    }
                    Section("Popular") { ForEach(Catalog.all.filter(\.featured)) { ToolRow(tool: $0) } }
                }
                ForEach(category.map { [$0] } ?? Catalog.categories) { c in
                    Section(c.title) { ForEach(Catalog.all.filter { $0.category == c }) { ToolRow(tool: $0) } }
                }
            }
        }
        .navigationTitle("Calculator Hub")
        .searchable(text: $query, prompt: "Search 15 tools")
        .navigationDestination(for: ToolRoute.self) { ToolScreen(route: $0) }
    }
}

private struct CategoryChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.accentColor : Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ToolRow: View {
    let tool: ToolDefinition
    var body: some View {
        NavigationLink(value: ToolRoute(toolId: tool.id)) {
            HStack(spacing: 14) {
                Image(systemName: tool.icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.title).font(.body)
                    Text(tool.description).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Tool screen

struct ToolScreen: View {
    let route: ToolRoute
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @State private var host: ToolHost?

    var body: some View {
        Group {
            if let tool = Catalog.tool(route.toolId) {
                if let host {
                    Catalog.content(for: tool, host: host)
                        .scrollDismissesKeyboard(.interactively)
                        .navigationTitle(tool.title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button { settings.toggleFavorite(tool.id) } label: {
                                    Image(systemName: settings.isFavorite(tool.id) ? "star.fill" : "star")
                                }
                                .accessibilityLabel(settings.isFavorite(tool.id) ? "Remove from favourites" : "Add to favourites")
                            }
                            ToolbarItemGroup(placement: .keyboard) {
                                Spacer()
                                Button("Done") { hideKeyboard() }
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if let message = host.toast {
                                Text(message).font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(.regularMaterial, in: Capsule())
                                    .padding(.bottom, 16)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: host.toast)
                } else {
                    ProgressView()
                }
            } else {
                ContentUnavailableView("Tool not found", systemImage: "questionmark.circle")
            }
        }
        .onAppear {
            guard host == nil, let tool = Catalog.tool(route.toolId) else { return }
            host = ToolHost(tool: tool, restoredJSON: route.payload, context: context)
            settings.opened(tool.id)
        }
    }
}

// MARK: - History

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \HistoryEntry.createdAt, order: .reverse) private var entries: [HistoryEntry]
    @State private var query = ""
    @State private var confirmClear = false

    private var filtered: [HistoryEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter { $0.summary.lowercased().contains(q) || $0.detail.lowercased().contains(q) || (Catalog.tool($0.toolId)?.title.lowercased().contains(q) ?? false) }
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView("No history yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Results you save, and every Basic Calculator answer, appear here. Tap one to open it again."))
            } else {
                List {
                    ForEach(filtered) { entry in
                        NavigationLink(value: ToolRoute(toolId: entry.toolId, payload: entry.payload)) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.summary).font(.body).lineLimit(2)
                                Text("\(Catalog.tool(entry.toolId)?.title ?? entry.toolId) · \(entry.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { filtered[$0] }
                        items.forEach(context.delete)
                        try? context.save()
                    }
                }
                .searchable(text: $query, prompt: "Search history")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear", role: .destructive) { confirmClear = true }
                    }
                }
                .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
                    Button("Clear History", role: .destructive) {
                        try? context.delete(model: HistoryEntry.self)
                        try? context.save()
                    }
                } message: { Text("This removes every saved result from this iPhone.") }
            }
        }
        .navigationTitle("History")
        .navigationDestination(for: ToolRoute.self) { ToolScreen(route: $0) }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(RateStore.self) private var rates
    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Display") {
                LanguagePicker()
                Picker("Appearance", selection: $settings.theme) {
                    ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
                }
                Toggle("24-hour clock", isOn: $settings.use24HourClock)
            }
            Section {
                Button("Delete all data", role: .destructive) { confirmDelete = true }
            } footer: {
                Text("Removes history, favourites, saved profiles, measurements, tariffs and cached exchange rates from this iPhone.")
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                LabeledContent("Exchange rates", value: "ECB via Frankfurter")
                Text("Calculations stay on your iPhone. No ads, no account and no tracking. Results are estimates, not financial, tax or medical advice.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Delete all data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete All Data", role: .destructive) {
                try? context.delete(model: HistoryEntry.self)
                try? context.delete(model: AgeProfile.self)
                try? context.delete(model: BmiRecord.self)
                try? context.delete(model: TariffProfile.self)
                try? context.save()
                settings.resetAll()
                rates.clear()
            }
        } message: { Text("This can't be undone.") }
    }
}
