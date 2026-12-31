pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ki18n

// Préférences, en pages listées dans une barre latérale.
Controls.Dialog {
    id: dialog

    title: KI18n.i18nc("@title:window", "KwiDrop Preferences")
    modal: true
    standardButtons: Controls.Dialog.Close
    anchors.centerIn: Controls.Overlay.overlay
    width: Math.min(Kirigami.Units.gridUnit * 44, parent ? parent.width - 40 : 800)
    height: Math.min(Kirigami.Units.gridUnit * 28, parent ? parent.height - 40 : 520)
    padding: 0
    topPadding: 0

    // Les thèmes créés dans Kwi pendant que KwiDrop tourne apparaissent sans redémarrage.
    onAboutToShow: DropDown.reloadColorSchemes()
    // Valider une police tapée sans avoir appuyé sur Entrée.
    onAboutToHide: fontCombo.apply()

    readonly property var pages: [
        { title: KI18n.i18nc("@title:group preferences page", "Window"), icon: "window" },
        { title: KI18n.i18nc("@title:group preferences page", "Size"), icon: "transform-scale" },
        { title: KI18n.i18nc("@title:group preferences page", "Tabs"), icon: "tab-new" },
        { title: KI18n.i18nc("@title:group preferences page", "Appearance"), icon: "preferences-desktop-color" },
        { title: KI18n.i18nc("@title:group preferences page", "Text"), icon: "preferences-desktop-font" },
        { title: KI18n.i18nc("@title:group preferences page", "Behavior"), icon: "preferences-system" },
        { title: KI18n.i18nc("@title:group preferences page", "Shortcuts"), icon: "preferences-desktop-keyboard" }
    ]

    component Page: Controls.ScrollView {
        default property alias content: form.data
        clip: true

        Kirigami.FormLayout {
            id: form
            width: parent.width
        }
    }

    component Hint: Controls.Label {
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
        wrapMode: Text.Wrap
        font: Kirigami.Theme.smallFont
        opacity: 0.8
    }

    component PercentSlider: RowLayout {
        id: percentRow
        property real from
        property real value
        signal moved(real value)

        Controls.Slider {
            from: percentRow.from
            to: 100
            stepSize: 1
            value: percentRow.value
            onMoved: percentRow.moved(value)
        }
        Controls.Label {
            text: KI18n.i18nc("@label percentage", "%1%", Math.round(percentRow.value))
            Layout.minimumWidth: Kirigami.Units.gridUnit * 2.5
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        ListView {
            id: sidebar
            Layout.fillHeight: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 10
            model: dialog.pages
            currentIndex: 0
            clip: true
            keyNavigationEnabled: true

            delegate: Controls.ItemDelegate {
                required property int index
                required property var modelData

                width: ListView.view.width
                text: modelData.title
                icon.name: modelData.icon
                highlighted: ListView.isCurrentItem
                onClicked: sidebar.currentIndex = index
            }
        }

        Kirigami.Separator {
            Layout.fillHeight: true
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Kirigami.Units.largeSpacing
            currentIndex: sidebar.currentIndex

            // Fenêtre
            Page {
                Controls.ComboBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Animation:")
                    model: [
                        { text: KI18n.i18nc("@item:inlistbox animation style", "Drop-down (like Yakuake)"), value: "slide" },
                        { text: KI18n.i18nc("@item:inlistbox animation style", "Dynamic island"), value: "island" }
                    ]
                    textRole: "text"
                    currentIndex: DropDown.animationStyle === "island" ? 1 : 0
                    onActivated: index => DropDown.animationStyle = model[index].value
                }

                Controls.ComboBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Screen edge:")
                    model: [
                        { text: KI18n.i18nc("@item:inlistbox screen edge", "Top"), value: "top" },
                        { text: KI18n.i18nc("@item:inlistbox screen edge", "Bottom"), value: "bottom" },
                        { text: KI18n.i18nc("@item:inlistbox screen edge", "Left"), value: "left" },
                        { text: KI18n.i18nc("@item:inlistbox screen edge", "Right"), value: "right" }
                    ]
                    textRole: "text"
                    currentIndex: Math.max(0, ["top", "bottom", "left", "right"].indexOf(DropDown.screenEdge))
                    onActivated: index => DropDown.screenEdge = model[index].value
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Screen:")
                    text: KI18n.i18nc("@option:check", "Open on the active screen")
                    checked: DropDown.followActiveScreen
                    onToggled: DropDown.followActiveScreen = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Panels:")
                    text: KI18n.i18nc("@option:check", "Do not cover panels and docks")
                    checked: DropDown.avoidPanels
                    onToggled: DropDown.avoidPanels = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Focus:")
                    text: KI18n.i18nc("@option:check", "Keep open when focus is lost")
                    checked: DropDown.keepOpen
                    onToggled: DropDown.keepOpen = checked
                }

                Controls.CheckBox {
                    text: KI18n.i18nc("@option:check", "Retract with the Escape key")
                    checked: DropDown.hideOnEscape
                    onToggled: DropDown.hideOnEscape = checked
                }

                Kirigami.Separator {
                    Kirigami.FormData.isSection: true
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Global menu:")
                    text: KI18n.i18nc("@option:check", "Show the menu in the global menu")
                    checked: DropDown.globalMenu
                    onToggled: DropDown.globalMenu = checked
                }

                Hint {
                    text: KI18n.i18nc("@info", "KwiDrop then uses a regular application window, which appears in the task manager while it is open.")
                }

                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    visible: DropDown.globalMenu !== DropDown.globalMenuActive
                    type: Kirigami.MessageType.Information
                    text: KI18n.i18nc("@info", "This change takes effect the next time KwiDrop starts.")
                }

                Controls.Label {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Global shortcut:")
                    Layout.fillWidth: true
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 22
                    wrapMode: Text.Wrap
                    text: KI18n.i18nc("@info", "F12 by default. Change it in System Settings → Keyboard → Shortcuts → KwiDrop.")
                }
            }

            // Taille
            Page {
                PercentSlider {
                    Kirigami.FormData.label: KI18n.i18nc("@label:slider", "Width:")
                    from: 30 // DropDownController::MinWidthPercent
                    value: DropDown.widthPercent
                    onMoved: value => DropDown.widthPercent = value
                }

                PercentSlider {
                    Kirigami.FormData.label: KI18n.i18nc("@label:slider", "Height:")
                    from: 20 // DropDownController::MinHeightPercent
                    value: DropDown.heightPercent
                    onMoved: value => DropDown.heightPercent = value
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Maximize:")
                    text: KI18n.i18nc("@option:check", "Fill the whole available area (F11)")
                    checked: DropDown.maximized
                    onToggled: DropDown.maximized = checked
                }

                Hint {
                    text: KI18n.i18nc("@info", "You can also drag the edge of the window, or use Alt+Shift and the arrow keys.")
                }
            }

            // Onglets
            Page {
                Controls.ComboBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Tab bar:")
                    model: [
                        { text: KI18n.i18nc("@item:inlistbox tab bar position", "Bottom"), value: "bottom" },
                        { text: KI18n.i18nc("@item:inlistbox tab bar position", "Top"), value: "top" }
                    ]
                    textRole: "text"
                    currentIndex: DropDown.tabBarPosition === "top" ? 1 : 0
                    onActivated: index => DropDown.tabBarPosition = model[index].value
                }

                Controls.CheckBox {
                    text: KI18n.i18nc("@option:check", "Hide when there is only one tab")
                    checked: DropDown.autoHideTabBar
                    onToggled: DropDown.autoHideTabBar = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Tabs:")
                    text: KI18n.i18nc("@option:check", "Expand tabs to fill the tab bar")
                    checked: DropDown.tabExpand
                    onToggled: DropDown.tabExpand = checked
                }

                Controls.CheckBox {
                    text: KI18n.i18nc("@option:check", "Show keyboard shortcuts (Alt+1…) in tabs")
                    checked: DropDown.tabShowShortcuts
                    onToggled: DropDown.tabShowShortcuts = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Session:")
                    text: KI18n.i18nc("@option:check", "Restore tabs at startup")
                    checked: DropDown.restoreSession
                    onToggled: DropDown.restoreSession = checked
                }

                Hint {
                    text: KI18n.i18nc("@info", "Folders, custom titles and split layout are restored; running programs are not.")
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Closing:")
                    text: KI18n.i18nc("@option:check", "Confirm when a program is still running")
                    checked: DropDown.confirmCloseRunning
                    onToggled: DropDown.confirmCloseRunning = checked
                }
            }

            // Apparence
            Page {
                Controls.ComboBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Color scheme:")
                    model: DropDown.availableColorSchemes
                    textRole: "label"
                    currentIndex: {
                        const list = DropDown.availableColorSchemes;
                        for (let i = 0; i < list.length; ++i) {
                            if (list[i].value === DropDown.colorScheme) {
                                return i;
                            }
                        }
                        return 0;
                    }
                    onActivated: index => DropDown.colorScheme = DropDown.availableColorSchemes[index].value
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Background:")
                    text: KI18n.i18nc("@option:check", "Transparent background")
                    checked: DropDown.transparentBackground
                    onToggled: DropDown.transparentBackground = checked
                }

                RowLayout {
                    Kirigami.FormData.label: KI18n.i18nc("@label:slider", "Background opacity:")
                    enabled: DropDown.transparentBackground
                    Controls.Slider {
                        from: 0.2 // DropDownController::MinBackgroundOpacity
                        to: 1.0
                        stepSize: 0.05
                        value: DropDown.backgroundOpacity
                        onMoved: DropDown.backgroundOpacity = value
                    }
                    Controls.Label {
                        text: KI18n.i18nc("@label percentage", "%1%", Math.round(DropDown.backgroundOpacity * 100))
                        Layout.minimumWidth: Kirigami.Units.gridUnit * 2.5
                    }
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Background blur:")
                    enabled: DropDown.transparentBackground
                    text: KI18n.i18nc("@option:check", "Blur behind (when opacity is below 100%)")
                    checked: DropDown.backgroundBlur
                    onToggled: DropDown.backgroundBlur = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Scrollbar:")
                    text: KI18n.i18nc("@option:check", "Show to the right of the terminal")
                    checked: DropDown.showScrollBar
                    onToggled: DropDown.showScrollBar = checked
                }
            }

            // Texte
            Page {
                RowLayout {
                    Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Font:")

                    Controls.ComboBox {
                        id: fontCombo

                        function apply(): void {
                            DropDown.fontFamily = editText;
                        }

                        Layout.fillWidth: true
                        editable: true
                        model: DropDown.monospaceFontFamilies
                        editText: DropDown.fontFamily
                        currentIndex: find(DropDown.fontFamily)
                        onActivated: index => DropDown.fontFamily = textAt(index)
                        onAccepted: apply()

                        Controls.ToolTip.visible: hovered && editText.length === 0
                        Controls.ToolTip.text: KI18n.i18nc("@info:tooltip", "Empty: the system fixed-width font")
                    }

                    Controls.ToolButton {
                        icon.name: "edit-clear"
                        enabled: DropDown.fontFamily.length > 0
                        Controls.ToolTip.visible: hovered
                        Controls.ToolTip.text: KI18n.i18nc("@info:tooltip", "Use the system font")
                        onClicked: DropDown.fontFamily = ""
                    }
                }

                Controls.SpinBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label:spinbox", "Font size:")
                    // La première valeur (5) représente « Auto » ; les tailles
                    // réelles vont de 6 à 48 pt, comme côté C++.
                    readonly property int autoValue: 5
                    from: autoValue
                    to: 48
                    value: DropDown.fontPointSize > 0 ? Math.round(DropDown.fontPointSize) : autoValue
                    textFromValue: value => value === autoValue ? KI18n.i18nc("@item:inlistbox automatic font size", "Auto") : KI18n.i18nc("@item:inlistbox font size in points", "%1 pt", value)
                    valueFromText: text => text === KI18n.i18nc("@item:inlistbox automatic font size", "Auto") ? autoValue : parseInt(text)
                    onValueModified: DropDown.fontPointSize = value === autoValue ? 0 : value
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Bold text:")
                    text: KI18n.i18nc("@option:check", "Use bold font")
                    checked: DropDown.boldFontEnabled
                    onToggled: DropDown.boldFontEnabled = checked
                }

                Controls.CheckBox {
                    text: KI18n.i18nc("@option:check", "Use bright colors for bold text")
                    checked: DropDown.boldIsBright
                    onToggled: DropDown.boldIsBright = checked
                }

                Controls.ComboBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Cursor style:")
                    model: [
                        { text: KI18n.i18nc("@item:inlistbox cursor style", "Block"), value: "block" },
                        { text: KI18n.i18nc("@item:inlistbox cursor style", "Beam"), value: "beam" },
                        { text: KI18n.i18nc("@item:inlistbox cursor style", "Underline"), value: "underline" }
                    ]
                    textRole: "text"
                    currentIndex: DropDown.cursorStyle === "beam" ? 1 : (DropDown.cursorStyle === "underline" ? 2 : 0)
                    onActivated: index => DropDown.cursorStyle = model[index].value
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Blinking:")
                    text: KI18n.i18nc("@option:check", "Blink the cursor")
                    checked: DropDown.cursorBlinking
                    onToggled: DropDown.cursorBlinking = checked
                }
            }

            // Comportement
            Page {
                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Selection:")
                    text: KI18n.i18nc("@option:check", "Copy selected text automatically")
                    checked: DropDown.copyOnSelect
                    onToggled: DropDown.copyOnSelect = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Pasting:")
                    text: KI18n.i18nc("@option:check", "Confirm before pasting multiple lines")
                    checked: DropDown.confirmMultilinePaste
                    onToggled: DropDown.confirmMultilinePaste = checked
                }

                Controls.CheckBox {
                    Kirigami.FormData.label: KI18n.i18nc("@label", "Links:")
                    text: KI18n.i18nc("@option:check", "Require Ctrl+click to open links")
                    checked: DropDown.requireCtrlForLinks
                    onToggled: DropDown.requireCtrlForLinks = checked
                }
            }

            // Raccourcis (aide-mémoire)
            Controls.ScrollView {
                clip: true
                contentWidth: availableWidth

                GridLayout {
                    width: parent.width
                    columns: 2
                    columnSpacing: Kirigami.Units.largeSpacing * 2
                    rowSpacing: Kirigami.Units.smallSpacing

                    Repeater {
                        model: [
                            [KI18n.i18nc("@label shortcut", "Show or retract KwiDrop"), KI18n.i18nc("@label shortcut keys", "F12 (global)")],
                            [KI18n.i18nc("@label shortcut", "New tab"), "Ctrl+Shift+T, Ctrl+Shift+N"],
                            [KI18n.i18nc("@label shortcut", "Close tab"), "Ctrl+Shift+W"],
                            [KI18n.i18nc("@label shortcut", "Next / previous tab"), "Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+PgDown, Ctrl+PgUp"],
                            [KI18n.i18nc("@label shortcut", "Go to tab 1…10"), "Alt+1 … Alt+0"],
                            [KI18n.i18nc("@label shortcut", "Move tab"), "Ctrl+Shift+PgUp, Ctrl+Shift+PgDown"],
                            [KI18n.i18nc("@label shortcut", "Rename tab"), KI18n.i18nc("@label shortcut keys", "Double-click the tab")],
                            [KI18n.i18nc("@label shortcut", "Focus other pane"), "Ctrl+Shift+O"],
                            [KI18n.i18nc("@label shortcut", "Copy / paste"), "Ctrl+Shift+C, Ctrl+Shift+V"],
                            [KI18n.i18nc("@label shortcut", "Zoom"), "Ctrl++, Ctrl+-, Ctrl+0"],
                            [KI18n.i18nc("@label shortcut", "Maximize"), "F11"],
                            [KI18n.i18nc("@label shortcut", "Resize the window"), KI18n.i18nc("@label shortcut keys", "Alt+Shift+arrow keys")],
                            [KI18n.i18nc("@label shortcut", "Retract"), KI18n.i18nc("@label shortcut keys", "Escape (if enabled)")]
                        ]

                        delegate: RowLayout {
                            id: shortcutRow
                            required property var modelData
                            Layout.columnSpan: 2
                            Layout.fillWidth: true

                            Controls.Label {
                                Layout.fillWidth: true
                                text: shortcutRow.modelData[0]
                                wrapMode: Text.Wrap
                            }
                            Controls.Label {
                                text: shortcutRow.modelData[1]
                                opacity: 0.75
                                horizontalAlignment: Text.AlignRight
                            }
                        }
                    }
                }
            }
        }
    }
}
