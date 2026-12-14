import SwiftUI

/// Native adaptive navigation shared by iPhone and iPad.
/// Width-class adaptation also responds to iPad multitasking windows.
struct KitchenCuratorRootView: View {
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    private var compactLayout: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }
    @EnvironmentObject private var playlistStore: PlaylistSourceStore
    @AppStorage("didOfferPlaylistSetup") private var didOfferPlaylistSetup = false
    @State private var selection: KitchenSection? = .recipes
    @State private var showPlaylistSetup = false

    // The iPad sidebar accepts an optional selection; iPhone tabs require a value.
    private var tabSelection: Binding<KitchenSection> {
        Binding(
            get: { selection ?? .recipes },
            set: { selection = $0 }
        )
    }

    var body: some View {
        Group {
            if compactLayout {
                TabView(selection: tabSelection) {
                    ForEach(KitchenSection.allCases) { section in
                        sectionContent(section)
                            .tabItem { Label(section.title, systemImage: section.symbol) }
                            .tag(section)
                    }
                }
            } else {
                NavigationSplitView {
                    List(selection: $selection) {
                        ForEach(KitchenSection.allCases) { section in
                            NavigationLink(value: section) {
                                Label(section.title, systemImage: section.symbol)
                            }
                        }
                    }
                    .listStyle(.sidebar)
                    .navigationTitle("Kitchen Curator")
                } detail: {
                    sectionContent(selection ?? .recipes)
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        .task {
            guard !didOfferPlaylistSetup else { return }
            didOfferPlaylistSetup = true
            if playlistStore.sources.isEmpty && playlistStore.errorMessage == nil {
                showPlaylistSetup = true
            }
        }
        .sheet(isPresented: $showPlaylistSetup) {
            NavigationStack {
                PlaylistSourcesView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showPlaylistSetup = false }
                        }
                    }
            }
#if os(macOS)
            .frame(minWidth: 540, minHeight: 420)
#endif
        }
    }

    @ViewBuilder
    private func sectionContent(_ section: KitchenSection) -> some View {
        NavigationStack {
            if section == .recipes {
                RecipeLibraryView()
                    .navigationTitle(section.title)
            } else if section == .playlists {
                PlaylistSourcesView()
            } else {
                ContentUnavailableView(
                    section.title,
                    systemImage: section.symbol,
                    description: Text("This feature is under development.")
                )
                .navigationTitle(section.title)
            }
        }
    }
}

enum KitchenSection: String, CaseIterable, Identifiable, Hashable {
    case recipes, playlists, cooking, shopping, planning

    var id: Self { self }

    var title: String {
        switch self {
        case .recipes: "Recipes"
        case .playlists: "Playlists"
        case .cooking: "Cooking"
        case .shopping: "Shopping"
        case .planning: "Meal Plan"
        }
    }

    var symbol: String {
        switch self {
        case .recipes: "books.vertical"
        case .playlists: "play.rectangle"
        case .cooking: "frying.pan"
        case .shopping: "cart"
        case .planning: "calendar"
        }
    }
}
