pragma ComponentBehavior: Bound

import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.ki18n
import org.kde.kwi.terminal 1.0 as Kwi

// Un terminal, c'est-à-dire le contenu d'un onglet. Créé dynamiquement par Main
// et simplement re-parenté quand l'onglet change de volet : la session (et le
// programme qui y tourne) survit donc au déplacement.
Kwi.Terminal {
    id: term

    required property int tabId
    required property string initialDir
    /// Volet (TerminalPane) qui affiche ce terminal.
    property TerminalPane pane: null

    readonly property bool failed: termSession.state === Kwi.Session.Failed
    readonly property bool busy: termSession.busy
    readonly property string foregroundCommand: termSession.foregroundCommandName
    readonly property string workingDirectory: termSession.workingDirectory || initialDir
    /// Titre automatique : titre fourni par le programme, sinon son nom.
    readonly property string autoTitle: {
        if (failed) {
            return KI18n.i18nc("@title:tab", "Error");
        }
        if (termSession.hasApplicationTitle && termSession.applicationTitle) {
            return termSession.applicationTitle;
        }
        return termSession.launchedProgramName || KI18n.i18nc("@title:tab default tab title", "Terminal");
    }

    /// Le shell s'est terminé normalement : l'onglet doit être fermé.
    signal exited
    /// Le terminal a reçu le focus clavier.
    signal focused
    signal menuRequested
    signal pasteApprovalRequested(Kwi.Session origin, string text)

    anchors.fill: parent
    visible: pane !== null && pane.currentTabId === tabId

    showScrollBar: DropDown.showScrollBar
    view.colorScheme: DropDown.colorScheme
    // Dans l'île, c'est la carte arrondie qui porte le fond.
    view.backgroundOpacity: DropDown.animationStyle === "island" ? 0 : DropDown.effectiveBackgroundOpacity
    view.fontFamily: DropDown.fontFamily
    view.fontPointSize: DropDown.fontPointSize
    view.boldFontEnabled: DropDown.boldFontEnabled
    view.boldIsBright: DropDown.boldIsBright
    view.cursorStyle: DropDown.cursorStyle
    view.cursorBlinking: DropDown.cursorBlinking
    view.copyOnSelect: DropDown.copyOnSelect
    view.confirmMultilinePaste: DropDown.confirmMultilinePaste
    view.requireCtrlForLinks: DropDown.requireCtrlForLinks

    function focusView(): void {
        view.forceActiveFocus();
    }

    function resetAndClear(): void {
        termSession.resetTerminal();
        termSession.clearScrollback();
    }

    session: Kwi.Session {
        id: termSession
        initialDirectory: term.initialDir

        Component.onCompleted: start()

        onFinishedChanged: {
            // En cas d'échec au lancement, l'onglet reste ouvert pour afficher
            // l'erreur : le fermer en recréerait un qui échouerait à son tour.
            if (finished && !term.failed) {
                // Différé : on ne détruit pas le terminal depuis son propre signal.
                Qt.callLater(term.exited);
            }
        }
    }

    Connections {
        target: term.view
        function onActiveFocusChanged(): void {
            if (term.view.activeFocus) {
                term.focused();
            }
        }
    }

    onLinkActivated: url => DropDown.openUrl(url)
    onContextMenuRequested: menuRequested()
    onMultilinePasteRequested: (origin, text) => pasteApprovalRequested(origin, text)

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: term.failed
        icon.name: "dialog-error"
        text: KI18n.i18nc("@info", "Could not start the shell")
        explanation: termSession.errorString
        helpfulAction: Kirigami.Action {
            icon.name: "tab-close"
            text: KI18n.i18nc("@action:button", "Close Tab")
            onTriggered: term.exited()
        }
    }
}
