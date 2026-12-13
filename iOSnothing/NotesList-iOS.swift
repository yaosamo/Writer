//
//  List.swift
//  Notes
//
//  Created by Yaroslav Samoylov on 12/23/21.
//

import SwiftUI
import CoreData



struct NotesList: View {

    // Managed Object from Coredata
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.undoManager) private var undoManager
    @Environment(\.palette) private var palette
    @Environment(Store.self) private var store
    @FetchRequest(sortDescriptors:
                    [NSSortDescriptor(key: "orderIndex", ascending: true)],
                  animation: .default)

    var items: FetchedResults<Item>

    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "orderIndex", ascending: true)],
                  animation: .default)
    private var folders: FetchedResults<Folder>

    @Environment(\.horizontalSizeClass) private var sizeClass
    // Wide layout (iPad, unfolded foldable): selected note and list visibility
    @State private var selection: NSManagedObjectID?
    @State private var listVisible = true
    @State private var collapsedFolders: Set<NSManagedObjectID> = []
    @State private var renamingFolderID: NSManagedObjectID?
    @State private var renamingNoteID: NSManagedObjectID?

    private var unfiledItems: [Item] {
        items.filter { $0.folder == nil }
    }

    private func items(in folder: Folder) -> [Item] {
        items.filter { $0.folder == folder }
    }

    private var isWide: Bool { sizeClass == .regular }

    private var selectedItem: Item? {
        items.first { $0.objectID == selection }
    }

    var body: some View {
        Group {
            if isWide {
                wideLayout
            } else {
                NavigationView { noteList }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .newNoteRequested)) { _ in
            withAnimation {
                Item.create(in: viewContext, undoManager: undoManager)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .newFolderRequested)) { _ in
            if store.requirePro() {
                withAnimation {
                    Folder.create(in: viewContext)
                }
            }
        }
        // New folders appear in the list ready to be named
        .onReceive(NotificationCenter.default.publisher(for: .folderCreated)) { notification in
            renamingFolderID = notification.object as? NSManagedObjectID
        }
        // Wide layout: open new notes, and keep a valid selection
        .onReceive(NotificationCenter.default.publisher(for: .noteCreated)) { notification in
            selection = notification.object as? NSManagedObjectID
        }
        .onChange(of: items.count) {
            if selectedItem == nil { selection = items.first?.objectID }
        }
        .onAppear {
            if selection == nil { selection = items.first?.objectID }
        }
    }

    // Editor on the left, notes on the right, like the Mac
    private var wideLayout: some View {
        HStack(spacing: 0) {
            Group {
                if let item = selectedItem {
                    EditorView(item: item, showsBack: false)
                        .id(item.objectID)
                } else {
                    EmptyStateView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                CircleIconButton(systemName: "sidebar.right", label: String(localized: "Show or hide notes"), iconsize: 16) {
                    withAnimation(.smooth(duration: 0.3)) { listVisible.toggle() }
                }
                .padding(.trailing, 16)
                .padding(.top, 8)
            }

            if listVisible {
                noteList
                    .frame(width: 340)
                    .background(palette.buttonBackground.opacity(0.6))
                    .transition(.move(edge: .trailing))
            }
        }
        .background(palette.background)
    }

    // A plain stack rather than a List: a List keeps drags that start in its rows to itself,
    // so notes couldn't be dropped onto other notes or folders
    private var noteList: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    NewFolderRow(font: .system(size: 18, weight: Font.Weight.thin, design: .monospaced), height: rowHeight)

                    ForEach(folders) { folder in
                        let isExpanded = !collapsedFolders.contains(folder.objectID)
                        FolderRow(folder: folder,
                                  isExpanded: isExpanded,
                                  font: .system(size: 18, weight: Font.Weight.thin, design: .monospaced),
                                  toggle: { toggle(folder) },
                                  renamingID: $renamingFolderID)
                            .foregroundColor(palette.text)
                            .frame(minHeight: rowHeight)
                            .contentShape(Rectangle())
                            .acceptsNoteDrop { note in
                                withAnimation { note.move(to: folder, in: viewContext) }
                            }
                            .contextMenu {
                                Button("Rename") {
                                    renamingFolderID = folder.objectID
                                }
                                Button("Delete Folder", role: .destructive) {
                                    withAnimation {
                                        folder.deleteKeepingNotes(in: viewContext)
                                    }
                                }
                            }

                        if isExpanded {
                            ForEach(items(in: folder)) { item in
                                noteRow(item)
                            }
                        }
                    }

                    // Notes outside folders, below the folders
                    ForEach(unfiledItems) { item in
                        noteRow(item)
                    }
                }
                .padding(.leading, 32)
                .padding(.trailing, 16)
                .padding(.top, 44)
                // Clear of the buttons at the bottom
                .padding(.bottom, 88)
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if items.isEmpty && folders.isEmpty {
                    EmptyStateView()
                }
            }
            HStack(spacing: 8) {
                SyncStatusView()
                    .padding(.leading, 32)
                Spacer()
                MoreMenu()
                NewNoteButton(iconsize: 16)
                    .padding([.trailing], 8)
            }
        } //ztack new
        .background(isWide ? Color.clear : palette.background)
    }

    private let rowHeight: CGFloat = 47

    @ViewBuilder
    private func noteRowLink(_ item: Item) -> some View {
        if renamingNoteID == item.objectID {
            NoteName(item: item, renamingID: $renamingNoteID)
                .font(.system(size: 18, weight: Font.Weight.thin, design: .monospaced))
                .foregroundColor(palette.text)
                .padding(.horizontal, isWide ? 8 : 0)
        } else if isWide {
            // Wide layout: rows select the note shown in the editor beside the list
            Button {
                selection = item.objectID
            } label: {
                Text(item.displayTitle)
                    .font(.system(size: 18, weight: Font.Weight.thin, design: .monospaced))
                    .foregroundColor(palette.text)
                    .lineLimit(1)
                    .padding([.top, .bottom], 8)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(item.objectID == selection ? palette.buttonHover : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(destination: EditorView(item: item)) {
                Text(item.displayTitle)
                    .font(.system(size: 18, weight: Font.Weight.thin, design: .monospaced))
                    .foregroundColor(palette.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .navigationBarHidden(true)
        }
    }

    private func noteRow(_ item: Item) -> some View {
        noteRowLink(item)
            // Notes in a folder line up with its name. Set from the note, not the row's place: a row
            // keeps its view when a drop moves the note into or out of a folder
            .padding(.leading, item.folder == nil ? 0 : 18)
            .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
            .contentShape(Rectangle())
            .draggableNote(item)
            .acceptsNoteDrop { NoteDrag.drop($0, on: item, zone: $1, store: store, in: viewContext) }
            .contextMenu {
                Button("Rename") {
                    renamingNoteID = item.objectID
                }
                Menu("Move to") {
                    // Creates a folder, moves the note into it, then the folder name is edited inline
                    Button(store.isPro ? String(localized: "New Folder") : String(localized: "New Folder · Pro")) {
                        if store.requirePro() {
                            withAnimation {
                                let folder = Folder.create(in: viewContext)
                                item.move(to: folder, in: viewContext)
                            }
                        }
                    }
                    if item.folder != nil || !folders.isEmpty {
                        Divider()
                    }
                    if item.folder != nil {
                        Button("No folder") {
                            withAnimation { item.move(to: nil, in: viewContext) }
                        }
                    }
                    ForEach(folders) { folder in
                        Button(folder.displayName) {
                            withAnimation { item.move(to: folder, in: viewContext) }
                        }
                        .disabled(item.folder == folder)
                    }
                }
                Button("Delete", role: .destructive) {
                    withAnimation { item.delete(in: viewContext, undoManager: undoManager) }
                }
            }
    }

    private func toggle(_ folder: Folder) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if collapsedFolders.contains(folder.objectID) {
                collapsedFolders.remove(folder.objectID)
            } else {
                collapsedFolders.insert(folder.objectID)
            }
        }
    }
}


struct NotesList_Previews : PreviewProvider {
    static var previews: some View {
        ForEach(["iPhone SE (2nd generation)", "iPhone XS Max"], id: \.self) { deviceName in
            NotesList().environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
                .environment(SyncMonitor(container: PersistenceController.preview.container))
                .environment(Store.shared)
                .previewDevice(PreviewDevice(rawValue: deviceName))
        }
    }
}
