import AppKit

struct NativeMenuItem {
    let title: String
    let isSelected: Bool
    let action: () -> Void
}

final class NativeMenuItemTarget: NSObject {
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    @objc func run() {
        action()
    }
}

@MainActor
func presentNativeMenu(items: [NativeMenuItem]) {
    let menu = NSMenu()
    menu.autoenablesItems = false

    for itemModel in items {
        let target = NativeMenuItemTarget(action: itemModel.action)
        let item = NSMenuItem(
            title: itemModel.title,
            action: #selector(NativeMenuItemTarget.run),
            keyEquivalent: ""
        )
        item.target = target
        item.representedObject = target
        item.state = itemModel.isSelected ? .on : .off
        item.isEnabled = true
        menu.addItem(item)
    }

    guard let event = NSApp.currentEvent,
          let window = event.window,
          let contentView = window.contentView else {
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return
    }
    let location = contentView.convert(event.locationInWindow, from: nil)
    menu.popUp(positioning: nil, at: location, in: contentView)
}
