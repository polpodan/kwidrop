pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ki18n

// Un volet : une barre d'onglets et la zone où s'affichent ses terminaux.
// L'écran partagé en compte deux. La logique (création, fermeture, déplacement
// des onglets) est dans Main, joint par « app ».
Item {
    id: pane

    required property var app
    required property int paneIndex
    /// Volet qui a le focus (celui que visent les raccourcis).
    property bool active: false
    /// Affiche le bouton du menu principal (un seul volet le porte).
    property bool showMainMenuButton: true
    /// Mise en évidence du volet actif, utile seulement en écran partagé.
    property bool highlightActive: false

    property color terminalBackground
    property color terminalForeground
    property real backgroundOpacity: 1
    property real barRadius: 0

    /// Onglets du volet : { tabId, customTitle }.
    readonly property ListModel tabs: ListModel {}
    property int currentTabId: -1
    /// Onglet dont le titre est en cours de modification (-1 : aucun).
    property int editingTabId: -1
    readonly property alias terminalArea: area

    readonly property bool barOnTop: DropDown.tabBarPosition === "top"

    function indexOfTab(tabId: int): int {
        for (let i = 0; i < tabs.count; ++i) {
            if (tabs.get(i).tabId === tabId) {
                return i;
            }
        }
        return -1;
    }

    function currentIndex(): int {
        return indexOfTab(currentTabId);
    }

    function tabIdAt(index: int): int {
        return index >= 0 && index < tabs.count ? tabs.get(index).tabId : -1;
    }

    function titleOf(tabId: int): string {
        const index = indexOfTab(tabId);
        const custom = index >= 0 ? tabs.get(index).customTitle : "";
        if (custom) {
            return custom;
        }
        const term = app.terminalFor(tabId);
        return term ? term.autoTitle : "";
    }

    onCurrentTabIdChanged: Qt.callLater(() => {
        const index = pane.currentIndex();
        if (index >= 0) {
            tabList.positionViewAtIndex(index, ListView.Contain);
        }
    })

    // Fond du terminal légèrement teinté vers le texte, pour détacher la barre.
    readonly property color barColor: Qt.alpha(Kirigami.ColorUtils.tintWithAlpha(terminalBackground, terminalForeground, 0.06),
                                               Math.min(1, backgroundOpacity + 0.05))

    Item {
        id: area
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: pane.barOnTop && bar.visible ? bar.bottom : parent.top
        anchors.bottom: !pane.barOnTop && bar.visible ? bar.top : parent.bottom
    }

    Rectangle {
        id: bar

        visible: !DropDown.autoHideTabBar || pane.tabs.count > 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: pane.barOnTop ? parent.top : undefined
        anchors.bottom: pane.barOnTop ? undefined : parent.bottom
        height: visible ? Math.round(Kirigami.Units.gridUnit * 2.2) : 0
        radius: pane.barRadius
        color: pane.barColor

        // Icônes et libellés en accord avec le terminal.
        Kirigami.Theme.inherit: false
        Kirigami.Theme.backgroundColor: pane.terminalBackground
        Kirigami.Theme.textColor: pane.terminalForeground

        // Filet entre le terminal et la barre.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: pane.barOnTop ? undefined : parent.top
            anchors.bottom: pane.barOnTop ? parent.bottom : undefined
            height: pane.highlightActive && pane.active ? 2 : 1
            color: pane.highlightActive && pane.active ? Kirigami.Theme.highlightColor : Qt.alpha(pane.terminalForeground, 0.12)
            visible: pane.barRadius === 0 || (pane.highlightActive && pane.active)
        }

        // La molette fait défiler les onglets quand ils débordent.
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                const max = Math.max(0, tabList.contentWidth - tabList.width);
                tabList.contentX = Math.max(0, Math.min(max, tabList.contentX - delta));
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.smallSpacing
            anchors.rightMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            ListView {
                id: tabList

                // Largeur commune quand les onglets se partagent la barre.
                readonly property real minTabWidth: Kirigami.Units.gridUnit * 7
                readonly property real naturalMaxWidth: Kirigami.Units.gridUnit * 13
                readonly property real expandedWidth: count > 0 ? Math.max(minTabWidth, (width - spacing * (count - 1)) / count) : 0

                Layout.fillWidth: true
                Layout.fillHeight: true
                orientation: ListView.Horizontal
                spacing: 2
                clip: true
                interactive: false
                model: pane.tabs

                displaced: Transition {
                    NumberAnimation { properties: "x"; duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
                }
                move: Transition {
                    NumberAnimation { properties: "x"; duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
                }

                delegate: Item {
                    id: tabDelegate

                    required property int index
                    required property int tabId
                    required property string customTitle

                    readonly property var terminal: pane.app.terminalFor(tabId)
                    readonly property string title: customTitle || (terminal ? terminal.autoTitle : "")
                    readonly property bool current: tabId === pane.currentTabId
                    readonly property bool hovered: tabHover.hovered
                    readonly property bool editing: pane.editingTabId === tabId
                    // Alt+1 … Alt+9, puis Alt+0 pour le dixième.
                    readonly property string shortcutHint: index < 9 ? "Alt+" + (index + 1) : index === 9 ? "Alt+0" : ""

                    y: (ListView.view.height - height) / 2
                    height: ListView.view.height - Kirigami.Units.smallSpacing * 2
                    width: DropDown.tabExpand ? tabList.expandedWidth
                        : Math.max(tabList.minTabWidth, Math.min(tabList.naturalMaxWidth, titleLabel.implicitWidth + Kirigami.Units.gridUnit * 4))

                    // Séparateur discret entre deux onglets inactifs, comme dans libadwaita.
                    Rectangle {
                        x: -1 - tabList.spacing / 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1
                        height: parent.height * 0.5
                        color: Qt.alpha(pane.terminalForeground, 0.15)
                        visible: tabDelegate.index > 0 && !tabDelegate.current && !tabDelegate.hovered
                            && pane.tabIdAt(tabDelegate.index - 1) !== pane.currentTabId
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Kirigami.Units.cornerRadius
                        color: tabDelegate.current
                            ? Qt.alpha(pane.terminalForeground, pane.active || !pane.highlightActive ? 0.14 : 0.09)
                            : tabDelegate.hovered || dragHandler.active ? Qt.alpha(pane.terminalForeground, 0.07) : "transparent"
                        Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                    }

                    HoverHandler { id: tabHover }

                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        onTapped: pane.app.selectTab(pane, tabDelegate.tabId)
                        onDoubleTapped: pane.editingTabId = tabDelegate.tabId
                    }
                    TapHandler {
                        // Clic du milieu : fermer, comme dans les navigateurs.
                        acceptedButtons: Qt.MiddleButton
                        onTapped: pane.app.closeTab(tabDelegate.tabId)
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: pane.app.openTabMenu(pane, tabDelegate.tabId)
                    }

                    // Glisser un onglet le déplace dans la barre.
                    DragHandler {
                        id: dragHandler
                        target: null
                        yAxis.enabled: false
                        enabled: !tabDelegate.editing
                        onActiveChanged: if (active) pane.app.selectTab(pane, tabDelegate.tabId)
                        onCentroidChanged: {
                            if (!active) {
                                return;
                            }
                            const p = tabList.contentItem.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y);
                            const target = tabList.indexAt(p.x, tabDelegate.y + tabDelegate.height / 2);
                            if (target >= 0 && target !== tabDelegate.index) {
                                pane.app.moveTabTo(pane, tabDelegate.tabId, target);
                            }
                        }
                    }

                    Controls.ToolTip.visible: tabHover.hovered && titleLabel.truncated && !tabDelegate.editing
                    Controls.ToolTip.text: title
                    Controls.ToolTip.delay: Kirigami.Units.toolTipDelay

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                        anchors.rightMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing
                        visible: !tabDelegate.editing

                        // Occupe la même place que le bouton de fermeture, pour centrer le titre.
                        Item {
                            implicitWidth: closeButton.implicitWidth
                            implicitHeight: 1

                            // Programme en cours (autre que le shell) dans un onglet inactif.
                            Rectangle {
                                anchors.centerIn: parent
                                width: Kirigami.Units.smallSpacing * 1.5
                                height: width
                                radius: width / 2
                                color: Kirigami.Theme.highlightColor
                                visible: !tabDelegate.current && tabDelegate.terminal !== null && tabDelegate.terminal.busy
                            }
                        }

                        Controls.Label {
                            id: titleLabel
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: tabDelegate.title
                            elide: Text.ElideRight
                            color: tabDelegate.current ? pane.terminalForeground : Qt.alpha(pane.terminalForeground, 0.7)
                        }

                        Item {
                            implicitWidth: closeButton.implicitWidth
                            implicitHeight: closeButton.implicitHeight

                            Controls.Label {
                                anchors.centerIn: parent
                                text: tabDelegate.shortcutHint
                                visible: DropDown.tabShowShortcuts && !closeButton.visible && text.length > 0
                                font: Kirigami.Theme.smallFont
                                color: Qt.alpha(pane.terminalForeground, 0.45)
                            }

                            Controls.ToolButton {
                                id: closeButton
                                anchors.centerIn: parent
                                visible: tabDelegate.hovered || tabDelegate.current
                                implicitWidth: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 2
                                implicitHeight: implicitWidth
                                padding: 0
                                icon.name: "window-close-symbolic"
                                icon.width: Kirigami.Units.iconSizes.small
                                icon.height: Kirigami.Units.iconSizes.small
                                Controls.ToolTip.visible: hovered
                                Controls.ToolTip.text: KI18n.i18nc("@info:tooltip", "Close Tab")
                                Controls.ToolTip.delay: Kirigami.Units.toolTipDelay
                                onClicked: pane.app.closeTab(tabDelegate.tabId)
                            }
                        }
                    }

                    // Renommage en place (double-clic ou menu de l'onglet).
                    Loader {
                        anchors.fill: parent
                        anchors.margins: 2
                        active: tabDelegate.editing
                        sourceComponent: Controls.TextField {
                            id: titleField
                            property bool done: false

                            function finish(accept: bool): void {
                                if (done) {
                                    return;
                                }
                                done = true;
                                if (accept) {
                                    pane.app.setCustomTitle(tabDelegate.tabId, text.trim());
                                }
                                pane.editingTabId = -1;
                                pane.app.focusCurrentTerminal();
                            }

                            text: tabDelegate.customTitle || tabDelegate.title
                            horizontalAlignment: Text.AlignHCenter
                            placeholderText: tabDelegate.terminal ? tabDelegate.terminal.autoTitle : ""
                            Component.onCompleted: {
                                forceActiveFocus();
                                selectAll();
                            }
                            onAccepted: finish(true)
                            Keys.onEscapePressed: finish(false)
                            onActiveFocusChanged: if (!activeFocus) finish(true)
                        }
                    }
                }
            }

            Controls.ToolButton {
                icon.name: "list-add"
                display: Controls.AbstractButton.IconOnly
                text: KI18n.i18nc("@action:button", "New Tab")
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: KI18n.i18nc("@info:tooltip", "New Tab (Ctrl+Shift+T)")
                Controls.ToolTip.delay: Kirigami.Units.toolTipDelay
                onClicked: pane.app.newTabIn(pane)
            }

            // Liste des onglets du volet, utile quand ils ne tiennent pas tous.
            Controls.ToolButton {
                id: switcherButton
                icon.name: "view-list-details"
                display: Controls.AbstractButton.IconOnly
                text: KI18n.i18nc("@action:button", "All Tabs")
                down: switcherMenu.visible
                Controls.ToolTip.visible: hovered && !switcherMenu.visible
                Controls.ToolTip.text: text
                Controls.ToolTip.delay: Kirigami.Units.toolTipDelay
                onPressed: {
                    if (switcherMenu.visible) {
                        switcherMenu.close();
                    } else {
                        switcherMenu.popup(switcherButton, 0, pane.barOnTop ? switcherButton.height : -switcherMenu.implicitHeight);
                    }
                }

                Controls.Menu {
                    id: switcherMenu

                    Instantiator {
                        model: pane.tabs
                        delegate: Controls.MenuItem {
                            required property int index
                            required property int tabId
                            required property string customTitle
                            readonly property var terminal: pane.app.terminalFor(tabId)

                            text: customTitle || (terminal ? terminal.autoTitle : "")
                            checkable: true
                            checked: tabId === pane.currentTabId
                            onTriggered: pane.app.selectTab(pane, tabId)
                        }
                        onObjectAdded: (index, object) => switcherMenu.insertItem(index, object)
                        onObjectRemoved: (index, object) => switcherMenu.removeItem(object)
                    }
                }
            }

            Controls.ToolButton {
                id: mainMenuButton
                visible: pane.showMainMenuButton
                icon.name: "open-menu-symbolic"
                display: Controls.AbstractButton.IconOnly
                text: KI18n.i18nc("@action:button", "Main Menu")
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: text
                Controls.ToolTip.delay: Kirigami.Units.toolTipDelay
                onPressed: pane.app.openMainMenu(mainMenuButton, pane.barOnTop)
            }
        }
    }
}
