import AppKit

@main
struct ClipboardSnapshotTest {
    static func main() {
        let board = NSPasteboard(name: NSPasteboard.Name("WritingPolish.test.\(UUID().uuidString)"))
        let item = NSPasteboardItem()
        let image = Data([0, 1, 2, 3])
        item.setString("original", forType: .string)
        item.setData(image, forType: .png)
        board.writeObjects([item])
        let snapshot = ClipboardSnapshot.replace(on: board, with: "suggestion")
        precondition(board.string(forType: .string) == "suggestion")
        snapshot.restore(on: board)
        precondition(board.string(forType: .string) == "original")
        precondition(board.data(forType: .png) == image)

        let second = ClipboardSnapshot.replace(on: board, with: "another suggestion")
        board.clearContents()
        board.setString("new user copy", forType: .string)
        second.restore(on: board)
        precondition(board.string(forType: .string) == "new user copy")
        print("Clipboard snapshot checks passed")
    }
}
