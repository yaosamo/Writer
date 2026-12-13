//
//  Item+Helpers.swift
//  Notes
//
//  Shared note operations for the macOS and iOS targets.
//

import CoreData
import os

let emptyNotePlaceholder = String(localized: "Free your mind", comment: "Placeholder in an empty note")

extension Logger {
    static let persistence = Logger(subsystem: "com.yaosamo.NothingWriter", category: "Persistence")
}

extension Notification.Name {
    // Posted with the new note's objectID so the list can select it
    static let noteCreated = Notification.Name("noteCreated")
    // Posted with the new folder's objectID so the list can ask for its name
    static let folderCreated = Notification.Name("folderCreated")
}

extension NSManagedObjectContext {
    // Saves pending changes; logs failures instead of crashing or silently dropping them
    func saveIfNeeded() {
        guard hasChanges else { return }
        do {
            try save()
        } catch {
            Logger.persistence.error("Save failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension Item {

    // Non-optional bindings for editors; every attribute is optional so synced records may lack them
    var titleText: String {
        get { title ?? "" }
        set { title = newValue }
    }

    var noteText: String {
        get { note ?? "" }
        set { note = newValue }
    }

    // Title shown in the list: explicit title, otherwise the note's first line
    var displayTitle: String {
        if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty {
            return title
        }
        let firstLine = noteText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !ImageToken.isTokenLine($0) } ?? ""
        return firstLine.isEmpty ? String(localized: "Untitled", comment: "Note with no text") : firstLine
    }

    // Creates an empty note above the other notes in the same folder (nil = unfiled).
    // With an undo manager, undo removes the new note again
    @discardableResult
    static func create(in context: NSManagedObjectContext, folder: Folder? = nil, undoManager: UndoManager? = nil) -> Item {
        let request = NSFetchRequest<Item>(entityName: "Item")
        request.predicate = folder.map { NSPredicate(format: "folder == %@", $0) } ?? NSPredicate(format: "folder == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "orderIndex", ascending: true)]
        let existing = (try? context.fetch(request)) ?? []

        var topIndex = existing.first?.orderIndex ?? 0
        if topIndex == Int16.min {
            renumber(existing)
            topIndex = 0
        }

        let item = Item(context: context)
        item.id = UUID()
        item.date = Date()
        item.title = ""
        item.note = ""
        item.orderIndex = topIndex - 1
        item.folder = folder
        context.saveIfNeeded()

        // Undoing runs delete(in:undoManager:), which registers the redo that restores the note
        undoManager?.registerUndo(withTarget: item) { [weak undoManager] item in
            item.delete(in: context, undoManager: undoManager)
        }
        undoManager?.setActionName(String(localized: "New Note"))

        NotificationCenter.default.post(name: .noteCreated, object: item.objectID)
        return item
    }

    // Persists a drag-and-drop reorder of the list
    static func reorder(_ items: [Item], from source: IndexSet, to destination: Int, in context: NSManagedObjectContext) {
        var revised = items
        revised.move(fromOffsets: source, toOffset: destination)
        renumber(revised)
        context.saveIfNeeded()
    }

    // Moves the note into a folder (nil = unfiled), placing it at the top
    func move(to folder: Folder?, in context: NSManagedObjectContext) {
        guard self.folder != folder else { return }
        let request = NSFetchRequest<Item>(entityName: "Item")
        request.predicate = folder.map { NSPredicate(format: "folder == %@", $0) } ?? NSPredicate(format: "folder == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "orderIndex", ascending: true)]
        let topIndex = (try? context.fetch(request).first?.orderIndex) ?? 0
        self.folder = folder
        orderIndex = topIndex == Int16.min ? topIndex : topIndex - 1
        context.saveIfNeeded()
    }

    // Drag and drop: puts the note just above or below another, in that note's folder
    func place(nextTo target: Item, after: Bool, in context: NSManagedObjectContext) {
        guard target != self else { return }
        let request = NSFetchRequest<Item>(entityName: "Item")
        request.predicate = target.folder.map { NSPredicate(format: "folder == %@", $0) } ?? NSPredicate(format: "folder == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "orderIndex", ascending: true)]
        var group = ((try? context.fetch(request)) ?? []).filter { $0 != self }
        guard let index = group.firstIndex(of: target) else { return }
        group.insert(self, at: after ? index + 1 : index)
        folder = target.folder
        Item.renumber(group)
        context.saveIfNeeded()
    }

    // Writes 0...n order indexes, touching only notes whose index changed to keep CloudKit uploads small
    private static func renumber(_ items: [Item]) {
        for (index, item) in items.enumerated() {
            let newIndex = Int16(clamping: index)
            if item.orderIndex != newIndex {
                item.orderIndex = newIndex
            }
        }
    }

    // Deletes the note and registers undo (and redo) with the given undo manager
    func delete(in context: NSManagedObjectContext, undoManager: UndoManager?) {
        let id = id, date = date, title = title, note = note, orderIndex = orderIndex, folder = folder
        let images = attachmentList.map(\.snapshot)
        context.delete(self)
        context.saveIfNeeded()

        undoManager?.registerUndo(withTarget: context) { [weak undoManager] context in
            let restored = Item(context: context)
            restored.id = id
            restored.date = date
            restored.title = title
            restored.note = note
            restored.orderIndex = orderIndex
            restored.folder = folder?.isDeleted == false ? folder : nil
            images.forEach { Attachment.restore($0, for: restored, in: context) }
            context.saveIfNeeded()
            undoManager?.registerUndo(withTarget: restored) { $0.delete(in: context, undoManager: undoManager) }
        }
        undoManager?.setActionName(String(localized: "Delete Note"))
    }
}

extension Folder {

    var displayName: String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? String(localized: "Untitled folder") : trimmed
    }

    // Creates a folder above the existing ones, at the top of the list
    @discardableResult
    static func create(in context: NSManagedObjectContext, name: String = String(localized: "New folder", comment: "Default name of a new folder")) -> Folder {
        let request = NSFetchRequest<Folder>(entityName: "Folder")
        request.sortDescriptors = [NSSortDescriptor(key: "orderIndex", ascending: true)]
        request.fetchLimit = 1
        let firstIndex = (try? context.fetch(request).first?.orderIndex) ?? 1

        let folder = Folder(context: context)
        folder.id = UUID()
        folder.name = name
        folder.orderIndex = firstIndex == Int16.min ? firstIndex : firstIndex - 1
        context.saveIfNeeded()

        NotificationCenter.default.post(name: .folderCreated, object: folder.objectID)
        return folder
    }

    // Deletes the folder but keeps its notes: they move back to the unfiled list
    func deleteKeepingNotes(in context: NSManagedObjectContext) {
        for case let note as Item in notes ?? [] {
            note.move(to: nil, in: context)
        }
        context.delete(self)
        context.saveIfNeeded()
    }
}
