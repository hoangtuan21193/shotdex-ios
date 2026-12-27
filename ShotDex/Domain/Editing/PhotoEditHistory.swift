import Foundation
import ShotDexKit

/// Undo and redo for Markup: whole recipes, one per finished step. The caller
/// records once when a continuous gesture begins.
struct PhotoEditHistory: Sendable {
    private(set) var undoStack: [PhotoEditRecipe] = []
    private(set) var redoStack: [PhotoEditRecipe] = []
    private let capacity: Int

    init(capacity: Int = 100) {
        self.capacity = max(1, capacity)
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    mutating func record(_ recipe: PhotoEditRecipe) {
        guard undoStack.last != recipe else { return }
        undoStack.append(recipe)
        if undoStack.count > capacity {
            undoStack.removeFirst(undoStack.count - capacity)
        }
        redoStack.removeAll(keepingCapacity: true)
    }

    mutating func undo(current: PhotoEditRecipe) -> PhotoEditRecipe? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    mutating func redo(current: PhotoEditRecipe) -> PhotoEditRecipe? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    mutating func clear() {
        undoStack.removeAll(keepingCapacity: true)
        redoStack.removeAll(keepingCapacity: true)
    }
}
