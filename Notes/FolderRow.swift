//
//  FolderRow.swift
//  Notes
//
//  A folder in the note list: styled like a note row, with a chevron on the left.
//  Double-click (double-tap) the name to rename it in place.
//  Also the note name, and dragging notes onto notes, folders and the new-folder button.
//

import SwiftUI
import CoreData

struct FolderRow: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.palette) private var palette

    @ObservedObject var folder: Folder
    let isExpanded: Bool
    let font: Font
    let toggle: () -> Void
    // The folder currently being renamed, shared with the list
    @Binding var renamingID: NSManagedObjectID?

    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var isRenaming: Bool { renamingID == folder.objectID }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(palette.secondaryText)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .frame(width: 12, height: 12)
                .contentShape(Rectangle())
                .onTapGesture(perform: toggle)
                .accessibilityLabel(isExpanded ? Text("Collapse") : Text("Expand"))

            if isRenaming {
                TextField("Folder name", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onAppear {
                        draft = folder.name ?? ""
                        isFocused = true
                    }
                    .onChange(of: isFocused) { _, focused in
                        if !focused { commit() }
                    }
                #if os(macOS)
                    .onExitCommand { renamingID = nil }
                #endif
            } else {
                Text(folder.displayName)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { renamingID = folder.objectID }
                    .onTapGesture(perform: toggle)
            }
        }
        .font(font)
        .animation(.easeInOut(duration: 0.15), value: isExpanded)
    }

    private func commit() {
        guard isRenaming else { return }
        let name = draft.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty {
            folder.name = name
            viewContext.saveIfNeeded()
        }
        renamingID = nil
    }
}

// A note's name in the list. Renaming sets the note's title; an empty name goes back to the first line
struct NoteName: View {
    @Environment(\.managedObjectContext) private var viewContext

    @ObservedObject var item: Item
    // The note currently being renamed, shared with the list
    @Binding var renamingID: NSManagedObjectID?

    @State private var draft = ""
    @State private var original = ""
    @FocusState private var isFocused: Bool

    private var isRenaming: Bool { renamingID == item.objectID }

    var body: some View {
        if isRenaming {
            TextField("Title", text: $draft)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit(commit)
                .onAppear {
                    original = item.displayTitle
                    draft = original
                    isFocused = true
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused { commit() }
                }
            #if os(macOS)
                .onExitCommand { renamingID = nil }
            #endif
        } else {
            Text(item.displayTitle)
                .lineLimit(1)
        }
    }

    private func commit() {
        guard isRenaming else { return }
        let name = draft.trimmingCharacters(in: .whitespaces)
        if name != original {
            item.title = name
            viewContext.saveIfNeeded()
        }
        renamingID = nil
    }
}

// Where a dragged note lands on a row: just above it, onto it, or just below it
enum NoteDropZone {
    case above, onto, below
}

// Dragging a note in the list: onto a note, a folder or the new-folder button, or between notes to reorder.
// The drag carries the note's text, for other apps; the list keeps which note it is
@MainActor
enum NoteDrag {
    private(set) static var current: NSManagedObjectID?

    static func provider(for item: Item) -> NSItemProvider {
        current = item.objectID
        return NSItemProvider(object: item.noteText as NSString)
    }

    static func take(in context: NSManagedObjectContext) -> Item? {
        defer { current = nil }
        return current.flatMap { try? context.existingObject(with: $0) as? Item }
    }

    // Onto a note in a folder: joins the folder below it. Onto a note outside folders: the two start a
    // new folder (Pro). Above or below a note: moves there, into that note's folder or out of one
    static func drop(_ note: Item, on target: Item, zone: NoteDropZone, store: Store, in context: NSManagedObjectContext) {
        guard note != target else { return }
        switch zone {
        case .above, .below:
            withAnimation { note.place(nextTo: target, after: zone == .below, in: context) }
        case .onto where target.folder != nil:
            withAnimation { note.place(nextTo: target, after: true, in: context) }
        case .onto:
            guard store.requirePro() else { return }
            withAnimation {
                let folder = Folder.create(in: context)
                target.move(to: folder, in: context)
                note.move(to: folder, in: context)
            }
        }
    }

    // Onto the new-folder button: a new folder with the note in it (Pro)
    static func dropInNewFolder(_ note: Item, store: Store, in context: NSManagedObjectContext) {
        guard store.requirePro() else { return }
        withAnimation {
            let folder = Folder.create(in: context)
            note.move(to: folder, in: context)
        }
    }
}

private struct NoteDropDelegate: DropDelegate {
    let context: NSManagedObjectContext
    let height: CGFloat
    let reorders: Bool
    @Binding var zone: NoteDropZone?
    let perform: (Item, NoteDropZone) -> Void

    // The top and bottom thirds of a row reorder, the middle drops onto it
    private func zone(at y: CGFloat) -> NoteDropZone {
        guard reorders, height > 0 else { return .onto }
        if y < height * 0.3 { return .above }
        if y > height * 0.7 { return .below }
        return .onto
    }

    func validateDrop(info: DropInfo) -> Bool { MainActor.assumeIsolated { NoteDrag.current != nil } }
    func dropEntered(info: DropInfo) { zone = validateDrop(info: info) ? zone(at: info.location.y) : nil }
    func dropExited(info: DropInfo) { zone = nil }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        zone = zone(at: info.location.y)
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let landed = zone(at: info.location.y)
        zone = nil
        return MainActor.assumeIsolated {
            guard let note = NoteDrag.take(in: context) else { return false }
            perform(note, landed)
            return true
        }
    }
}

// Shows where a dragged note would land: a highlight when onto the view, a line above or below it
private struct NoteDropTarget: ViewModifier {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.palette) private var palette

    let reorders: Bool
    let radius: CGFloat
    let inset: CGFloat
    let perform: (Item, NoteDropZone) -> Void
    @State private var zone: NoteDropZone?
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(palette.buttonHover)
                    .padding(inset)
                    .opacity(zone == .onto ? 1 : 0)
            )
            .overlay(alignment: zone == .below ? .bottom : .top) {
                Capsule()
                    .fill(palette.caret)
                    .frame(height: 2)
                    .offset(y: zone == .below ? -inset : inset)
                    .opacity(zone == .above || zone == .below ? 1 : 0)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onDrop(of: [.plainText], delegate: NoteDropDelegate(context: viewContext, height: height, reorders: reorders,
                                                                  zone: $zone, perform: perform))
    }
}

extension View {
    // Notes in the list can be dragged onto notes, between them, onto folders and the new-folder button
    func draggableNote(_ item: Item) -> some View {
        onDrag { NoteDrag.provider(for: item) }
    }

    // A note row: drops above, onto or below it
    func acceptsNoteDrop(radius: CGFloat = 6, inset: CGFloat = -4, perform: @escaping (Item, NoteDropZone) -> Void) -> some View {
        modifier(NoteDropTarget(reorders: true, radius: radius, inset: inset, perform: perform))
    }

    // A folder or a button: the whole view takes the drop
    func acceptsNoteDrop(radius: CGFloat = 6, inset: CGFloat = -4, perform: @escaping (Item) -> Void) -> some View {
        modifier(NoteDropTarget(reorders: false, radius: radius, inset: inset, perform: { note, _ in perform(note) }))
    }
}

// "New Folder", the first row of the note list: styled like a folder, a + where the chevron is.
// A note dropped on it starts the folder
struct NewFolderRow: View {
    @Environment(Store.self) private var store
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.palette) private var palette

    let font: Font
    let height: CGFloat

    var body: some View {
        Button {
            NotificationCenter.default.post(name: .newFolderRequested, object: nil)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 12, height: 12)
                Text(store.isPro ? String(localized: "New Folder") : String(localized: "New Folder · Pro"))
                    .font(font)
                    .lineLimit(1)
            }
            .foregroundColor(palette.secondaryText)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .acceptsNoteDrop { NoteDrag.dropInNewFolder($0, store: store, in: viewContext) }
    }
}
