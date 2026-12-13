import UIKit

/// The menu bar iPadOS shows beside a hardware keyboard, and the shortcuts a keyboard reaches on any device: the
/// rooms, a new chat or poster, and what the composer can do. Every item lands on the split view, the root of the
/// window, which answers only where the action means something.
@MainActor
enum AppCommands {
    static let goMenu = UIMenu.Identifier("com.guitaripod.Pixie.go")
    static let chatMenu = UIMenu.Identifier("com.guitaripod.Pixie.chat")

    static func build(into builder: UIMenuBuilder) {
        guard builder.system == .main else { return }
        insertFile(into: builder)
        insertGo(into: builder)
        insertChat(into: builder)
        insertSettings(into: builder)
    }

    /// Keeps the standard groups Pixie has nothing behind out of the menu bar, and the sidebar's own toggle in it.
    static func configureMainMenu() {
        guard #available(iOS 26.0, *) else { return }
        let configuration = UIMainMenuSystem.Configuration()
        configuration.newScenePreference = .removed
        configuration.documentPreference = .removed
        configuration.printingPreference = .removed
        configuration.findingPreference = .removed
        configuration.toolbarPreference = .removed
        configuration.inspectorPreference = .removed
        configuration.textFormattingPreference = .removed
        configuration.sidebarPreference = .included
        UIMainMenuSystem.shared.setBuildConfiguration(configuration)
    }

    private static func insertFile(into builder: UIMenuBuilder) {
        let items = UIMenu(options: .displayInline, children: [
            command(String(localized: "New Chat"), #selector(MainSplitViewController.commandNewChat(_:)), "n"),
            command(String(localized: "Movie Poster"), #selector(MainSplitViewController.commandShowPoster(_:)), "p", [.command, .shift]),
        ])
        if builder.menu(for: .file) != nil {
            builder.insertChild(items, atStartOfMenu: .file)
        } else {
            builder.insertSibling(UIMenu(title: String(localized: "File"), children: items.children), afterMenu: .application)
        }
    }

    private static func insertGo(into builder: UIMenuBuilder) {
        let roomItems: [UIMenuElement] = [
            command(SidebarSection.chat.title, #selector(MainSplitViewController.commandShowChat(_:)), "1"),
            command(SidebarSection.gallery.title, #selector(MainSplitViewController.commandShowGallery(_:)), "2"),
            command(SidebarSection.credits.title, #selector(MainSplitViewController.commandShowEdits(_:)), "3"),
            command(SidebarSection.settings.title, #selector(MainSplitViewController.commandShowSettings(_:)), "4"),
        ]
        let galleryAlias = command(String(localized: "Gallery"), #selector(MainSplitViewController.commandShowGallery(_:)), "g", alias: "gallery-alias")
        galleryAlias.attributes = .hidden
        let go = UIMenu(
            title: String(localized: "Go"),
            identifier: goMenu,
            children: [
                UIMenu(options: .displayInline, children: roomItems),
                UIMenu(options: .displayInline, children: [
                    command(String(localized: "Toggle Sidebar"), #selector(MainSplitViewController.commandToggleSidebar(_:)), "\\"),
                    galleryAlias,
                ]),
            ]
        )
        if builder.menu(for: .view) != nil {
            builder.insertSibling(go, afterMenu: .view)
        } else if builder.menu(for: .application) != nil {
            builder.insertSibling(go, afterMenu: .application)
        }
    }

    private static func insertChat(into builder: UIMenuBuilder) {
        let chat = UIMenu(
            title: String(localized: "Chat"),
            identifier: chatMenu,
            children: [
                UIMenu(options: .displayInline, children: [
                    command(String(localized: "Generate"), #selector(MainSplitViewController.commandGenerate(_:)), "\r"),
                    command(String(localized: "Focus Prompt"), #selector(MainSplitViewController.commandFocusPrompt(_:)), "l"),
                ]),
                UIMenu(options: .displayInline, children: [
                    command(String(localized: "Save Latest Image"), #selector(MainSplitViewController.commandSaveImage(_:)), "s"),
                ]),
            ]
        )
        if builder.menu(for: goMenu) != nil {
            builder.insertSibling(chat, afterMenu: goMenu)
        } else if builder.menu(for: .view) != nil {
            builder.insertSibling(chat, afterMenu: .view)
        }
    }

    private static func insertSettings(into builder: UIMenuBuilder) {
        let settings = UIMenu(options: .displayInline, children: [
            command(String(localized: "Settings…"), #selector(MainSplitViewController.commandShowSettings(_:)), ",", alias: "settings-menu"),
        ])
        if builder.menu(for: .preferences) != nil {
            builder.replace(menu: .preferences, with: settings)
        } else if builder.menu(for: .about) != nil {
            builder.insertSibling(settings, afterMenu: .about)
        }
    }

    /// A key command for the menu bar. UIKit raises while building the menu when two commands share an action and
    /// property list, so a second command for the same action passes its own `alias` as the property list.
    private static func command(
        _ title: String,
        _ action: Selector,
        _ input: String,
        _ modifiers: UIKeyModifierFlags = .command,
        alias: String? = nil
    ) -> UIKeyCommand {
        UIKeyCommand(title: title, action: action, input: input, modifierFlags: modifiers, propertyList: alias)
    }
}
