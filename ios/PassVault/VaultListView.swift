import SwiftUI
import VaultCore

struct RecordList: View {
    @EnvironmentObject var model: VaultModel
    @State private var query = ""
    @State private var searchOpen = false
    @FocusState private var searchFocused: Bool
    @State private var favorites = false
    @State private var folder: String?
    @State private var kind: String?
    @State private var tab: VaultTab = .passwords
    /// The entry open beside the list (wide screens) or over it (narrow screens). It outlives width changes, so folding
    /// or unfolding the phone keeps the entry and any unsaved edits; it goes away with the list when the vault locks.
    @StateObject private var pane = EntryPaneModel()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    /// An iPad, an unfolded foldable iPhone, or an iPhone in landscape: details and editors open in a pane beside the list
    /// instead of over it. Turning the phone moves the open entry and any unsaved edits between the pane and full screen.
    private var wide: Bool { EntryPaneLayout.showsSidePane(regularWidth: sizeClass == .regular, compactHeight: heightClass == .compact) }
    /// A phone in landscape: the tabs sit above the side pane, leaving the short list column its rows.
    private var tabsBeside: Bool { EntryPaneLayout.tabsInSidePane(regularWidth: sizeClass == .regular, compactHeight: heightClass == .compact) }
    /// Vault health takes the list's place beside the pane: a wide screen in landscape (see EntryPaneLayout.healthBesidePane).
    private func healthBeside(landscape: Bool) -> Bool {
        EntryPaneLayout.healthBesidePane(regularWidth: sizeClass == .regular, compactHeight: heightClass == .compact, landscape: landscape)
    }
    /// An unfolded foldable iPhone held upright (status bar across the top): the logo and the list's buttons go in the
    /// navigation bar, which iOS lays out in the status bar's row as it does the pane's, instead of a header below that
    /// row. Turned sideways the status bar runs down the side and the list's own header already starts at the top, where
    /// the taller navigation bar would push everything down, so it keeps the header below.
    private var headerInBar: Bool { wide && heightClass != .compact && UIDevice.current.userInterfaceIdiom == .phone && !windowLandscape }
    @State private var pendingDeletion: Set<String>?
    @State private var reordering = false
    let openFileEncryption: () -> Void
    let openSettings: () -> Void
    /// What the Vault health sheet shows; the group to open travels with it so the sheet never reads stale state.
    @State private var healthTarget: HealthTarget?
    /// The list column's width, so the header in the foldable's bar can span it (the bar sizes its items to fit).
    @State private var listColumnWidth: CGFloat = 0
    /// The window is wider than tall. Measured ignoring the keyboard, which would otherwise make an upright iPad typing
    /// in an editor look like one in landscape and move Vault health out of its sheet.
    @State private var windowLandscape = false
    /// Groups the person opened or closed in Vault health's report, kept here so turning the device (which moves the
    /// report between its sheet and the list's place) keeps them.
    @State private var healthFlipped: Set<String> = []
    /// Ids picked by tapping an entry's icon; any selection turns the header into the selection bar.
    @State private var selected = Set<String>()
    init(initialSelection: Set<String> = [], openFileEncryption: @escaping () -> Void = {}, openSettings: @escaping () -> Void) {
        _selected = State(initialValue: initialSelection)
        self.openFileEncryption = openFileEncryption
        self.openSettings = openSettings
    }
    @State private var confirmDelete = false
    @State private var grouping = false
    private var showTotp: Bool { tab == .totp }
    private var filter: VaultListFilter { VaultListFilter(tab: tab, query: query, favorites: favorites, folder: folder, kind: kind) }
    var body: some View {
        content(landscape: windowLandscape)
            .background(GeometryReader { window in
                Color.clear
                    .onAppear { windowLandscape = window.size.width > window.size.height }
                    .onChange(of: window.size) { _, size in windowLandscape = size.width > size.height }
            }.ignoresSafeArea(.keyboard))
    }
    private func content(landscape: Bool) -> some View {
        let snapshot = VaultListSnapshot(records: model.records, filter: filter)
        let healthInline = healthTarget != nil && healthBeside(landscape: landscape)
        let visibleSelected = snapshot.selection(from: selected)
        let selecting = !visibleSelected.isEmpty
        // Before any sheet reacts to a new width or orientation (see EntryPaneModel.wide).
        pane.wide = wide
        pane.healthSheet = healthTarget != nil && !healthInline
        return HStack(spacing: 0) {
            Group {
                if healthInline, let target = healthTarget {
                    HealthView(focus: target.focus, pane: pane, beside: true, close: closeHealth, flipped: $healthFlipped)
                } else {
                    listColumn(snapshot, visibleSelected: visibleSelected, selecting: selecting)
                }
            }
            .frame(minWidth: wide ? 320 : nil, maxWidth: wide ? 420 : .infinity)
            .background(GeometryReader { column in
                Color.clear.onAppear { listColumnWidth = column.size.width }.onChange(of: column.size.width) { _, width in listColumnWidth = width }
            })
            if wide {
                Divider().ignoresSafeArea()
                VStack(spacing: 0) {
                    if tabsBeside && !healthInline { tabBar.padding(.horizontal, 16).padding(.vertical, 8) }
                    if healthInline { EntryPaneView(pane: pane, hint: L.main_no_entry_selected_health) }
                    else { EntryPaneView(pane: pane) }
                }
            }
        }
        .background(Color.aBackground)
        .onChange(of: model.records.map(\.id)) { _, ids in pane.state.keepOnly(Set(ids)) }
        // The buttons decide; the binding's setter does nothing, so Discard works whichever order SwiftUI runs the button and the dismissal in.
        // Over Vault health's sheet the report asks instead (an alert here would be hidden behind it).
        .alert(L.ios_discard_title, isPresented: Binding(get: { pane.state.pending != nil && !pane.healthSheet }, set: { _ in })) {
            Button(L.ios_discard, role: .destructive) { pane.discardChanges() }
            Button(L.ios_keep_editing, role: .cancel) { pane.keepEditing() }
        } message: { Text(L.ios_unsaved_changes_body) }
    }
    private func listColumn(_ snapshot: VaultListSnapshot, visibleSelected: Set<String>, selecting: Bool) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                if selecting { selectionBar(snapshot, selected: visibleSelected) } else if !headerInBar { vaultToolbar }
                listControls(snapshot)
                VStack(alignment: .leading, spacing: 8) {
                    if !selecting { notices }
                    recordSummary(snapshot, selecting: selecting)
                }.padding(.horizontal, 16).padding(.bottom, 8)
                List {
                    if snapshot.total == 0 { emptyState.listRowBackground(Color.clear) }
                    ForEach(snapshot.visible) { record in
                        let isSelected = visibleSelected.contains(record.id)
                        let isOpen = wide && !selecting && pane.state.viewing == record.id
                        let selection = RowSelection(selecting: selecting, isSelected: isSelected) { toggle(record) }
                        Group {
                            if record.isTotp { TotpRow(record: record, selection: selection) }
                            else { VaultEntryRow(record: record, selection: selection) }
                        }
                        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, record.showsExpiryBadge ? 32 : 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? Color.accentColor.opacity(0.18) : Color.aCard, in: RoundedRectangle(cornerRadius: 16))
                        // The entry shown in the side pane.
                        .overlay { if isOpen { RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor, lineWidth: 2) } }
                        .accessibilityAddTraits(isOpen ? .isSelected : [])
                        .overlay(alignment: .bottomTrailing) { ExpiryBadge(record: record).padding(.trailing, 12).padding(.bottom, 8) }
                        .contentShape(RoundedRectangle(cornerRadius: 16))
                        .onTapGesture {
                            if selecting { toggle(record) } else { pane.open(record.id) }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(.isButton)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }.onDelete { offsets in pendingDeletion = Set(offsets.map { snapshot.visible[$0].id }) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .contentMargins(.top, 0, for: .scrollContent)
                .contentMargins(.bottom, 88, for: .scrollContent)
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in
                    if searchOpen { searchFocused = false; searchOpen = false }
                })
            }
            .background(Color.aBackground)
            .overlay(alignment: .bottomTrailing) {
                if !selecting {
                    addEntryButton.buttonStyle(.borderedProminent).foregroundStyle(Color.aOnPrimary)
                        .buttonBorderShape(.roundedRectangle(radius: 16)).controlSize(.large).padding(16)
                }
            }
            .modifier(BarHeaderToolbar(shown: headerInBar && !selecting, header: barHeader))
            .onChange(of: searchOpen) { _, open in if open { searchFocused = true } }
            .onChange(of: tab) { _, _ in query = ""; folder = nil; kind = nil; selected = [] }
            .onChange(of: snapshot.ids) { _, _ in selected = snapshot.selection(from: selected) }
            .sensoryFeedback(.selection, trigger: selected)
            .onChange(of: snapshot.folders) { _, names in if let folder, !names.contains(folder) { self.folder = nil } }
            .onChange(of: snapshot.kinds) { _, names in if let kind, !names.contains(kind) { self.kind = nil } }
            // Narrow screens: the open entry full screen, a new entry's editor as a sheet, as before the side pane existed.
            .fullScreenCover(item: narrowDetail) { item in
                if let record = model.records.first(where: { $0.id == item.id }) { OpenEntryDetail(pane: pane, record: record, inPane: false) }
            }
            .sheet(item: pane.narrowNewEditor) { item in item.view(done: { pane.editorDone($0) }) }
            .sheet(isPresented: $grouping) { GroupAssignSheet(records: model.records, ids: visibleSelected) { selected = [] } }
            .confirmationDialog(deleteTitle(visibleSelected), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L.main_delete, role: .destructive) {
                    let ids = VaultListSnapshot(records: model.records, filter: filter).selection(from: selected)
                    selected = []; saveDeletion(ids)
                }
            } message: { Text(deletionMessage(visibleSelected)) }
            .sheet(isPresented: $reordering) { TotpReorderView(codes: model.records.filter(\.isTotp).sorted(by: TotpOrder.less)) }
            .confirmationDialog(L.main_delete_this_entry, isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible) {
                Button(L.main_delete, role: .destructive) { let ids = pendingDeletion ?? []; pendingDeletion = nil; saveDeletion(ids) }
            } message: { Text(deletionMessage(pendingDeletion ?? [])) }
            .sheet(item: healthSheet) { HealthView(focus: $0.focus, pane: pane, close: closeHealth, flipped: $healthFlipped) }
            .fullScreenCover(item: $model.sending) { TransferSendView(payload: $0) }
        }
    }
    /// The open entry's details, presented over the list on a narrow screen. Closing them closes the entry; a change to a
    /// wide screen also takes them away, but keeps the entry open for the side pane.
    private var narrowDetail: Binding<OpenEntryItem?> {
        Binding(get: {
            // Over Vault health's sheet the report shows the entry instead.
            guard !wide, !pane.healthSheet else { return nil }
            switch pane.state.presentation {
            case .detail(let id), .detailAndEditor(let id): return OpenEntryItem(id: id)
            case .none, .newEditor: return nil
            }
        }, set: { item in if item == nil && !pane.wide && !pane.healthSheet { pane.state.close() } })
    }
    /// Vault health over the list, upright. In landscape on a wide screen it sits in the list's place instead; turning the
    /// device takes the sheet away without closing the report.
    private var healthSheet: Binding<HealthTarget?> {
        Binding(get: { pane.healthSheet ? healthTarget : nil }, set: { item in if item == nil && pane.healthSheet { closeHealth() } })
    }
    /// Closes Vault health. Which entry it opened is forgotten, so a later report never shows an entry the list opened.
    private func closeHealth() { healthTarget = nil; pane.fromHealth = nil; healthFlipped = [] }
    private func listControls(_ snapshot: VaultListSnapshot) -> some View {
        return VStack(spacing: 8) {
            if !tabsBeside { tabBar }
            if searchOpen {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.aOnSurfaceVariant)
                    TextField(L.ios_search_placeholder, text: $query).font(.system(size: 15)).focused($searchFocused).submitLabel(.search)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel(L.main_clear_search) }
                }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 20))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    VaultFilterChip(title: L.main_favorites, icon: favorites ? "star.fill" : "star", selected: favorites) { favorites.toggle() }
                    if tab == .passwords {
                        if snapshot.kinds.contains("card") { VaultFilterChip(title: L.rec_filter_cards, icon: "creditcard", selected: kind == "card") { kind = kind == "card" ? nil : "card" } }
                        if snapshot.kinds.contains("note") { VaultFilterChip(title: L.app_label_notes, icon: "note.text", selected: kind == "note") { kind = kind == "note" ? nil : "note" } }
                        ForEach(snapshot.folders, id: \.self) { name in
                            VaultFilterChip(title: name, icon: "folder", selected: folder == name, tint: groupColor(name), alwaysOutlined: true) { folder = folder == name ? nil : name }
                                .accessibilityIdentifier("folder.\(name)")
                        }
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 16).padding(.bottom, 4)
    }
    private func tabIcon(_ tab: VaultTab) -> String {
        switch tab { case .passwords: "key"; case .seed: "wallet.bifold"; case .totp: "number" }
    }
    /// Three joined buttons, each with its icon before the label, like Android's segmented row.
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Array(VaultTab.allCases.enumerated()), id: \.element) { index, item in
                if index > 0 { Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 1) }
                Button { if tab != item { tab = item } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tabIcon(item)).font(.system(size: 13))
                        Text(item.title).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.aOnSurface)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(tab == item ? Color.accentColor.opacity(0.2) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab.\(item.rawValue)")
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
        .frame(height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.secondary.opacity(0.5), lineWidth: 1))
    }
    private func toggle(_ record: VaultRecord) {
        if !selected.insert(record.id).inserted { selected.remove(record.id) }
    }
    private func deleteTitle(_ ids: Set<String>) -> String {
        ids.count == 1 ? L.main_delete_title_one(ids.count) : L.main_delete_title_many(ids.count)
    }
    private func deletionMessage(_ ids: Set<String>) -> String {
        let doomed = model.records.filter { ids.contains($0.id) }
        if doomed.contains(where: \.isFileKey) { return L.files_delete_body_keys }
        let codes = doomed.filter(\.isTotp).count
        if codes > 0 { return L.ios_delete_includes_totp(codes) }
        let seeds = doomed.filter(\.isSeed).count
        if seeds == 0 { return L.main_delete_body }
        return seeds == 1 ? L.main_delete_body_seed_one(seeds) : L.main_delete_body_seed_many(seeds)
    }
    /// Replaces the header while entries are selected: cancel, count, select all, group (passwords only) and delete.
    private func selectionBar(_ snapshot: VaultListSnapshot, selected visibleSelected: Set<String>) -> some View {
        return HStack(spacing: 0) {
            Button { selected = [] } label: { Label(L.main_cancel_selection, systemImage: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }
            Text(L.main_selected_count(visibleSelected.count)).font(.title3).lineLimit(1).padding(.leading, 4)
            Spacer(minLength: 0)
            Button {
                selected = snapshot.togglingAll(selected)
            } label: { Label(L.main_select_all, systemImage: "checklist").frame(width: 44, height: 44).contentShape(Rectangle()) }
            if tab == .passwords {
                Button { grouping = true } label: { Label(L.main_change_group_selected, systemImage: "folder").frame(width: 44, height: 44).contentShape(Rectangle()) }
            }
            Button { confirmDelete = true } label: { Label(L.main_delete_selected, systemImage: "trash").frame(width: 44, height: 44).contentShape(Rectangle()) }
        }
        .labelStyle(.iconOnly).font(.title3).buttonStyle(.plain).foregroundStyle(Color.aOnSurface)
        .padding(.horizontal, 16).frame(minHeight: 56)
        .background(Color.accentColor.opacity(0.18))
    }
    @ViewBuilder private func recordSummary(_ snapshot: VaultListSnapshot, selecting: Bool) -> some View {
        if snapshot.total > 0 {
            HStack {
                Text((showTotp ? L.totp_count : tab == .seed ? L.main_count_of_seeds : L.main_count_of_entries)(snapshot.visible.count, snapshot.total))
                    .font(.caption).foregroundStyle(Color.aOnSurfaceVariant)
                Spacer()
                if showTotp && snapshot.total > 1 && !selecting {
                    Button {
                        searchOpen = false; searchFocused = false; reordering = true
                    } label: { Label(L.totp_reorder, systemImage: "arrow.up.arrow.down") }
                    .font(.callout.weight(.medium)).accessibilityIdentifier("totp-reorder-button")
                }
            }.frame(minHeight: 24)
        }
    }
    /// Backup and expiry notices on a tinted background, like Android's AttentionBanner and SlimNotice.
    @ViewBuilder private var notices: some View {
        if model.backupDue {
            VStack(alignment: .leading, spacing: 4) {
                Label(model.lastBackup.map { L.backup_banner_due(backupAge($0), BackupReminder.changedSince(model.records, lastBackup: model.backupSnapshotAt)) }
                      ?? L.backup_banner_never, systemImage: "externaldrive.badge.exclamationmark").font(.footnote)
                HStack { Button(L.backup_now, action: openSettings); Spacer(); Button(L.ios_later) { model.snoozeBackup() }.foregroundStyle(Color.aOnSurfaceVariant) }.buttonStyle(.borderless).font(.footnote)
            }
            .foregroundStyle(Color.noticeText)
            .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.noticeBackground, in: RoundedRectangle(cornerRadius: 16))
        }
        let expiring = model.records.filter { $0.needsNotice() }.count
        if expiring > 0 {
            Button { healthTarget = HealthTarget(focus: "expiring") } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.exclamationmark").font(.system(size: 15))
                    Text(L.health_banner_expiring(expiring)).font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.health_review).font(.footnote.weight(.medium)).foregroundStyle(Color.accentColor)
                }
                .foregroundStyle(Color.aOnSurface).padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.noticeBackground, in: RoundedRectangle(cornerRadius: 12)).contentShape(RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain)
        }
    }
    @ViewBuilder private var emptyState: some View {
        if tab == .seed {
            ContentUnavailableView(L.main_no_seed_phrases, systemImage: "wallet.bifold", description: Text(L.main_empty_seed_body))
        } else if showTotp {
            ContentUnavailableView(L.totp_empty_title, systemImage: "number", description: Text(L.ios_totp_empty_short))
        } else {
            ContentUnavailableView(L.main_peace_of_mind, systemImage: "key", description: Text(L.main_empty_login_body))
        }
    }
    private func saveDeletion(_ ids: Set<String>) {
        let updated = model.records.filter { !ids.contains($0.id) }
        model.run { try $0.save(updated); return updated }
    }
    /// The header in the navigation bar (an unfolded foldable iPhone), which iOS lays out in the status bar's row.
    /// The bar's centre item, given the column's width less room for the bar's margins, so the logo sits on the left and
    /// the buttons on the right as in the header below the status bar. Left to itself the centre item is sized to fit and
    /// centred; a leading item this wide is folded into iOS 26's overflow menu instead.
    private var barHeader: some View { headerRow.frame(width: listColumnWidth > 40 ? listColumnWidth - 40 : nil) }

    /// A plain header keeps the wordmark out of iOS's automatic toolbar button backgrounds.
    private var vaultToolbar: some View {
        headerRow
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            // The app's background, as the list and Android's top bar have; the system one is pure black in dark mode.
            .background(Color.aBackground)
    }

    /// The controls live below the status bar, or in the bar on an unfolded foldable.
    private var headerRow: some View {
        HStack(spacing: 8) {
            // Five buttons leave a narrow column (320 points: an iPhone SE with Display Zoom) too little room for the name: a
            // smaller one, or none, rather than "Pas…". Laid out before the spacer, so it gets all the room the buttons leave.
            ViewThatFits(in: .horizontal) {
                WordMark().font(.title2.bold()).accessibilityLabel(Text(verbatim: "PassVault"))
                WordMark().font(.title3.bold()).accessibilityLabel(Text(verbatim: "PassVault"))
                Color.clear.frame(width: 0, height: 0)
            }
            .lineLimit(1)
            .layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Button { searchOpen.toggle() } label: {
                    Label(L.main_search, systemImage: "magnifyingglass")
                        .foregroundStyle(query.isEmpty ? Color.primary : Color.accentColor)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Button { healthTarget = HealthTarget(focus: nil) } label: {
                    Label(L.health_title, systemImage: "checkmark.shield").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Button(action: openFileEncryption) {
                    Label(L.files_title, systemImage: "lock.doc").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("vault.fileEncryption")
                Button { model.lock() } label: {
                    Label(L.main_lock_vault, systemImage: "lock").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Button(action: openSettings) {
                    Label(L.main_settings, systemImage: "gearshape").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("vault.settings")
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .buttonStyle(.plain)
            .foregroundStyle(Color.aOnSurface)
        }
    }

    private var addEntryButton: some View {
        Group {
            if tab == .seed {
                Button {
                    var record = VaultRecord(); record.type = "seed"; record.fields = []; pane.create(record)
                } label: { Label(L.main_new_seed_phrase, systemImage: "plus") }
            } else if showTotp {
                Button {
                    var record = VaultRecord(); record.type = "totp"; record.fields = []; pane.create(record)
                } label: {
                    Label(L.totp_add, systemImage: "qrcode.viewfinder")
                }
            } else {
                // Login, Payment card, Secure note from top to bottom; fixed order keeps iOS from flipping it when the menu opens upward.
                Menu {
                    Button(L.rec_new_login, systemImage: "key") { pane.create(VaultRecord()) }
                    Button(L.rec_new_card, systemImage: "creditcard") { pane.create(VaultRecord.new(type: "card")) }
                    Button(L.rec_new_note, systemImage: "note.text") { pane.create(VaultRecord.new(type: "note")) }
                } label: {
                    Label(L.main_new_entry, systemImage: "plus")
                }.menuOrder(.fixed)
            }
        }
    }
}

private struct VaultFilterChip: View {
    @ScaledMetric(relativeTo: .subheadline) private var fontSize = 13.0
    let title: String
    let icon: String
    let selected: Bool
    var tint: Color = .accentColor
    /// Folder chips keep their group color on the border even when not selected, as on Android and in each entry's tag.
    var alwaysOutlined = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(Color.aOnSurface).padding(.horizontal, 10).frame(minHeight: 32)
                .background(selected ? tint.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected || alwaysOutlined ? tint : Color.secondary.opacity(0.5), lineWidth: selected ? 2 : 1))
                .padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(selected ? L.main_on : L.main_off)
    }
}

extension VaultRecord {
    /// Expired or due soon: the list shows a badge at the row's bottom right.
    var showsExpiryBadge: Bool { [.expired, .soon].contains(expiryState()) }
}

/// What a list row needs to take part in multi-select: tapping its icon toggles it, and while anything is selected the icon is a check circle.
struct RowSelection {
    let selecting: Bool
    let isSelected: Bool
    let toggle: () -> Void
}

/// The row's leading 44pt control: the entry's icon (tap to select), or the selection circle while selecting.
struct RowLeading: View {
    let record: VaultRecord
    var selection: RowSelection?
    @ViewBuilder private var listAvatar: some View {
        if record.isSeed { IconBadge(symbol: "wallet.bifold", size: 44, tint: .noticeText, container: .noticeBackground) }
        else { RecordAvatar(record: record, size: 44) }
    }
    var body: some View {
        if let selection {
            Button(action: selection.toggle) {
                Group {
                    if selection.selecting {
                        Image(systemName: selection.isSelected ? "checkmark.circle.fill" : "circle").font(.system(size: 28))
                            .foregroundStyle(selection.isSelected ? Color.accentColor : Color.secondary)
                    } else { listAvatar }
                }.frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(selection.selecting ? (selection.isSelected ? L.main_selected : L.main_not_selected) : L.main_select)
        } else {
            listAvatar.frame(width: 44, height: 44)
        }
    }
}

/// Material's titleMedium/bodyMedium sizes, weights and line heights, scaled for Accessibility.
struct VaultEntryRow: View {
    let record: VaultRecord
    var selection: RowSelection?
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var titleSize = 15.0
    @ScaledMetric(relativeTo: .subheadline) private var subtitleSize = 13.0
    @ScaledMetric(relativeTo: .body) private var titleHeight = 22.0
    @ScaledMetric(relativeTo: .subheadline) private var subtitleHeight = 18.0
    private var subtitle: String {
        if record.isTotp { return record.totp?.account ?? "" }
        if record.isSeed { return record.privateKey == nil ? L.main_word_count(record.seedWords.count) : L.main_private_key }
        if record.isCard { return record.cardSummary }
        if record.isNote { return record.fields.first { $0.kind == .note && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }?.value.components(separatedBy: .newlines).first ?? "" }
        return record.fields.first { $0.kind == .username && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }?.value ?? record.website
    }
    var body: some View {
        HStack(spacing: 16) {
            RowLeading(record: record, selection: selection)
            VStack(alignment: .leading, spacing: 0) {
                Text(record.name.isEmpty ? L.ios_untitled_record : record.name)
                    .font(.system(size: titleSize, weight: .medium)).foregroundStyle(Color.aOnSurface)
                    .lineLimit(textSize.isAccessibilitySize ? 2 : 1).frame(minHeight: titleHeight, alignment: .leading)
                if !subtitle.isEmpty { Text(verbatim: subtitle).font(.system(size: subtitleSize)).foregroundStyle(Color.aOnSurfaceVariant).lineLimit(textSize.isAccessibilitySize ? 2 : 1).frame(minHeight: subtitleHeight, alignment: .leading) }
                if VaultTab.passwords.contains(record) && !VaultListFilter.folderName(record).isEmpty {
                    GroupTag(name: VaultListFilter.folderName(record)).padding(.top, 4)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if record.favorite { Image(systemName: "star.fill").font(.system(size: 18)).foregroundStyle(Color.favoriteStar).accessibilityLabel(L.main_favorites) }
            if let selection, !selection.selecting, !record.isTotp {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
    }
}

/// Stages a single group assignment for the visible selection; Cancel discards it and Apply commits it.
struct GroupAssignSheet: View {
    @EnvironmentObject var model: VaultModel
    @Environment(\.dismiss) private var dismiss
    let done: () -> Void
    @State private var newGroup = ""
    @State private var assignment: VaultGroupAssignment
    init(records: [VaultRecord], ids: Set<String>, done: @escaping () -> Void) {
        self.done = done
        _assignment = State(initialValue: VaultGroupAssignment(records: records, ids: ids))
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(L.main_new_group, text: $newGroup).font(.system(size: 15)).submitLabel(.done).onSubmit(addNew)
                        Button(L.files_import_action, action: addNew).disabled(newGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                Section {
                    ForEach(assignment.names, id: \.self) { name in
                        let membership = assignment.membership(name)
                        Button { assignment.assign(membership == true ? "" : name) } label: {
                            HStack {
                                GroupTag(name: name)
                                Spacer()
                                Image(systemName: membership == true ? "checkmark.square.fill" : membership == nil ? "minus.square.fill" : "square")
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(assignment.count == 1 ? L.main_group_title_one(assignment.count) : L.main_group_title_many(assignment.count)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.main_cancel) { dismiss() }.disabled(model.busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.main_apply, action: apply).disabled(model.busy || (!assignment.hasChanges && newGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                }
            }
            .disabled(model.busy)
        }.interactiveDismissDisabled(model.busy)
    }
    private func addNew() { assignment.add(newGroup); newGroup = "" }
    private func apply() {
        if !newGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { addNew() }
        guard assignment.hasChanges else { dismiss(); return }
        let updated = assignment.applying(to: model.records, now: VaultTimestamp.format())
        model.run({ try $0.save(updated); return updated }, done: { done(); dismiss() })
    }
}

struct HealthTarget: Identifiable {
    let id = UUID()
    let focus: String?
}

extension Color {
    /// Android's tertiaryContainer / onTertiaryContainer (see Theme.kt), light and dark, so the list notices match the Android app.
    static let noticeBackground = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0x24 / 255, green: 0x50 / 255, blue: 0x24 / 255, alpha: 1) : UIColor(red: 0xBC / 255, green: 0xF0 / 255, blue: 0xB4 / 255, alpha: 1) })
    static let noticeText = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0xBC / 255, green: 0xF0 / 255, blue: 0xB4 / 255, alpha: 1) : UIColor(red: 0x00, green: 0x22 / 255, blue: 0x04 / 255, alpha: 1) })
}

extension Color {
    /// The favourite star on every screen (same amber as Android), in light and dark.
    static let favoriteStar = Color(red: 1.0, green: 0.757, blue: 0.027)
}

/// The navigation bar of the list column: hidden, or (an unfolded foldable iPhone) showing the list's header as one flat
/// item. Separate bar items each got a glass platter on iOS 26, and the narrow column then hid Lock and Settings in an
/// overflow menu. Only the iOS 26 SDK (Swift 6.2) has the switch for the platter; CI's older Xcode builds the plain item.
/// Kept out of the list column's long modifier chain, which the compiler could not type-check in time with it inside.
private struct BarHeaderToolbar<Header: View>: ViewModifier {
    let shown: Bool
    let header: Header
    func body(content: Content) -> some View {
        content
            .toolbar(shown ? .visible : .hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if shown {
                    #if compiler(>=6.2)
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .principal) { header }.sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .principal) { header }
                    }
                    #else
                    ToolbarItem(placement: .principal) { header }
                    #endif
                }
            }
    }
}
