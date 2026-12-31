pragma ComponentBehavior: Bound

import QtQml
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ki18n
import Qt.labs.platform as Platform
import org.kde.kwi.terminal 1.0 as Kwi

Controls.ApplicationWindow {
    id: root

    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint

    // Couleurs du terminal actif : la bordure et les barres d'onglets suivent le
    // jeu de couleurs. Pour « system », même règle que la barre de défilement de
    // Kwi : on reprend le thème Plasma.
    readonly property bool usesSystemColors: DropDown.colorScheme === "system" || !activeView
    readonly property color terminalBackground: usesSystemColors ? Kirigami.Theme.backgroundColor : activeView.backgroundColor
    readonly property color terminalForeground: usesSystemColors ? Kirigami.Theme.textColor : activeView.foregroundColor

    // --- Animation d'ouverture et de fermeture -------------------------------
    // La fenêtre a toujours sa taille finale ; seule la « carte » qu'elle contient
    // est animée, pour que le terminal ne soit jamais redimensionné (pas de
    // reformatage du texte ni de SIGWINCH à chaque image).
    //  - « slide »  : la carte glisse depuis le bord choisi (façon Yakuake) ;
    //  - « island » : une pastille apparaît contre le bord puis s'étire en carte
    //                 arrondie (façon île dynamique), le contenu apparaissant ensuite.
    // Chaque animation est un seul mouvement continu : enchaîner des étapes qui
    // s'arrêtent puis repartent donne une impression de rebond.
    readonly property bool island: DropDown.animationStyle === "island"
    readonly property string edge: DropDown.screenEdge
    readonly property bool horizontalEdge: edge === "top" || edge === "bottom"

    readonly property real islandRadius: Kirigami.Units.gridUnit
    readonly property real islandPadding: Kirigami.Units.smallSpacing * 2

    // Dimensions de la carte exprimées par rapport au bord : « along » le long
    // du bord, « depth » perpendiculairement. Valeurs pleines = fenêtre.
    readonly property real fullAlong: horizontalEdge ? width : height
    readonly property real fullDepth: horizontalEdge ? height : width
    // Pastille de départ et d'arrivée : fine contre le bord, allongée le long de celui-ci.
    readonly property real pillThickness: Kirigami.Units.gridUnit * 2
    readonly property real pillLength: Math.min(Kirigami.Units.gridUnit * 12, fullAlong)
    readonly property real pillScale: 0.55

    property real cardAlong: fullAlong
    property real cardDepth: fullDepth
    readonly property real cardWidth: horizontalEdge ? cardAlong : cardDepth
    readonly property real cardHeight: horizontalEdge ? cardDepth : cardAlong
    // Toujours le plus grand arrondi possible, plafonné : la pastille est donc
    // une gélule et la carte ouverte a des coins de islandRadius, sans saut.
    readonly property real cardRadius: island ? Math.min(islandRadius, cardWidth / 2, cardHeight / 2) : 0
    property real cardOpacity: 1
    property real contentOpacity: 1
    property real slideOffset: 1 // 0 : en place ; 1 : entièrement hors de la fenêtre
    readonly property bool animating: openSlideAnim.running || closeSlideAnim.running
        || openIslandAnim.running || closeIslandAnim.running

    // Durées calées sur celles de Plasma (0 si les animations sont désactivées).
    readonly property int animUnit: Kirigami.Units.longDuration

    // État de repos (ouvert ou fermé) du style courant, sans animation.
    function applyRestingState(open: bool): void {
        cardAlong = Qt.binding(() => root.fullAlong);
        cardDepth = Qt.binding(() => root.fullDepth);
        contentOpacity = open ? 1 : 0;
        if (island) {
            slideOffset = 0;
            cardOpacity = open ? 1 : 0;
            if (!open) {
                cardAlong = pillLength * pillScale;
                cardDepth = pillThickness * pillScale;
            }
        } else {
            cardOpacity = 1;
            contentOpacity = 1;
            slideOffset = open ? 0 : 1;
        }
        updateBlurShape();
    }

    function stopAnimations(): void {
        openSlideAnim.stop();
        closeSlideAnim.stop();
        openIslandAnim.stop();
        closeIslandAnim.stop();
    }

    function animateOpen(): void {
        stopAnimations();
        if (!island) {
            openSlideAnim.start();
            return;
        }
        if (cardOpacity <= 0) {
            applyRestingState(false); // repart de la pastille, au bon bord
        }
        openIslandAnim.start();
    }

    function animateClose(): void {
        stopAnimations();
        if (island) {
            closeIslandAnim.start();
        } else {
            closeSlideAnim.start();
        }
    }

    // Flou d'arrière-plan limité à la carte. Il est coupé pendant les animations :
    // le redéfinir à chaque image oblige KWin à recréer le flou et fait saccader.
    function updateBlurShape(): void {
        if (animating || cardOpacity <= 0) {
            DropDown.setVisibleShape(Qt.rect(0, 0, 0, 0), 0);
        } else {
            DropDown.setVisibleShape(Qt.rect(card.x, card.y, card.width, card.height), cardRadius);
        }
    }
    onAnimatingChanged: updateBlurShape()
    onWidthChanged: if (!animating) Qt.callLater(updateBlurShape)
    onHeightChanged: if (!animating) Qt.callLater(updateBlurShape)

    // Changement de style ou de bord dans les préférences (fenêtre ouverte).
    onIslandChanged: if (!animating) applyRestingState(DropDown.open)
    onEdgeChanged: if (!animating) applyRestingState(DropDown.open)

    SequentialAnimation {
        id: openSlideAnim
        NumberAnimation {
            target: root; property: "slideOffset"; to: 0
            duration: root.animUnit * 1.2; easing.type: Easing.OutQuint
        }
    }

    SequentialAnimation {
        id: closeSlideAnim
        NumberAnimation {
            target: root; property: "slideOffset"; to: 1
            duration: root.animUnit; easing.type: Easing.InCubic
        }
        ScriptAction { script: DropDown.finishHide() }
    }

    SequentialAnimation {
        id: openIslandAnim

        ParallelAnimation {
            // La pastille apparaît…
            NumberAnimation {
                target: root; property: "cardOpacity"; to: 1
                duration: root.animUnit * 0.3; easing.type: Easing.OutQuad
            }
            // … s'allonge le long du bord…
            NumberAnimation {
                target: root; property: "cardAlong"; to: root.fullAlong
                duration: root.animUnit * 1.5; easing.type: Easing.OutQuint
            }
            // … et se déploie en profondeur avec un léger décalage, sans jamais s'arrêter.
            SequentialAnimation {
                PauseAnimation { duration: root.animUnit * 0.12 }
                NumberAnimation {
                    target: root; property: "cardDepth"; to: root.fullDepth
                    duration: root.animUnit * 1.5; easing.type: Easing.OutQuint
                }
            }
            SequentialAnimation {
                PauseAnimation { duration: root.animUnit * 0.5 }
                NumberAnimation {
                    target: root; property: "contentOpacity"; to: 1
                    duration: root.animUnit * 0.8; easing.type: Easing.OutCubic
                }
            }
        }
        ScriptAction { script: root.applyRestingState(true) }
    }

    SequentialAnimation {
        id: closeIslandAnim

        ParallelAnimation {
            NumberAnimation {
                target: root; property: "contentOpacity"; to: 0
                duration: root.animUnit * 0.35; easing.type: Easing.OutQuad
            }
            // La carte se replie vers le bord en une seule courbe, la profondeur
            // un peu plus vite que la longueur, jusqu'à une petite pastille…
            NumberAnimation {
                target: root; property: "cardDepth"; to: root.pillThickness * root.pillScale
                duration: root.animUnit * 1.05; easing.type: Easing.InOutCubic
            }
            NumberAnimation {
                target: root; property: "cardAlong"; to: root.pillLength * root.pillScale
                duration: root.animUnit * 1.25; easing.type: Easing.InOutCubic
            }
            // … qui s'estompe pendant qu'elle rétrécit encore.
            SequentialAnimation {
                PauseAnimation { duration: root.animUnit * 0.8 }
                NumberAnimation {
                    target: root; property: "cardOpacity"; to: 0
                    duration: root.animUnit * 0.45; easing.type: Easing.InQuad
                }
            }
        }
        ScriptAction { script: DropDown.finishHide() }
    }

    // --- Onglets et volets ----------------------------------------------------
    // Chaque onglet a un identifiant stable (tabId). Son terminal (TerminalTab)
    // est créé dynamiquement et rangé dans « terminals » ; le modèle du volet
    // (TerminalPane.tabs) ne contient que { tabId, customTitle }. Déplacer un
    // onglet d'un volet à l'autre re-parente le terminal sans toucher à sa session.
    property int nextTabId: 1
    // Objet JS simple : un onglet n'entre dans un modèle qu'une fois son terminal
    // créé, les liaisons n'ont donc pas à suivre les modifications de cet objet.
    property var terminals: ({})
    /// « none », « leftRight » (côte à côte) ou « topBottom » (superposés).
    property string splitLayout: "none"
    property real splitRatio: 0.5
    property int activePaneIndex: 0
    readonly property bool split: splitLayout !== "none"
    readonly property TerminalPane activePane: split && activePaneIndex === 1 ? pane2 : pane1
    readonly property TerminalPane otherPane: activePane === pane1 ? pane2 : pane1
    readonly property TerminalTab activeTerminal: terminalFor(activePane.currentTabId)
    readonly property var activeView: activeTerminal ? activeTerminal.view : null
    readonly property int tabCount: pane1.tabs.count + pane2.tabs.count

    function terminalFor(tabId: int): TerminalTab {
        return terminals[tabId] ?? null;
    }

    function paneOfTab(tabId: int): TerminalPane {
        if (pane1.indexOfTab(tabId) >= 0) {
            return pane1;
        }
        if (pane2.indexOfTab(tabId) >= 0) {
            return pane2;
        }
        return null;
    }

    function focusCurrentTerminal(): void {
        // Ne pas voler le focus au champ de renommage d'un onglet.
        if (pane1.editingTabId >= 0 || pane2.editingTabId >= 0) {
            return;
        }
        if (activeTerminal) {
            activeTerminal.focusView();
        }
    }

    function workingDirOf(pane: TerminalPane): string {
        const term = pane ? terminalFor(pane.currentTabId) : null;
        return term && term.workingDirectory ? term.workingDirectory : DropDown.homeDir;
    }

    function busyTabCount(): int {
        let busy = 0;
        for (const id in terminals) {
            if (terminals[id].busy) {
                ++busy;
            }
        }
        return busy;
    }

    // Crée l'onglet et son terminal, sans le sélectionner. Renvoie son tabId.
    function createTab(pane: TerminalPane, dir: string, customTitle: string, position: int): int {
        const tabId = nextTabId++;
        const term = terminalComponent.createObject(pane.terminalArea, {
            tabId: tabId,
            initialDir: dir && dir.length > 0 ? dir : DropDown.homeDir,
            pane: pane
        });
        if (!term) {
            return -1;
        }
        terminals[tabId] = term;
        term.exited.connect(() => root.removeTab(tabId));
        term.focused.connect(() => root.activatePane(term.pane));
        term.menuRequested.connect(() => root.openTerminalMenu(term));
        term.pasteApprovalRequested.connect((origin, text) => pasteDialog.ask(origin, text));
        const index = position < 0 || position > pane.tabs.count ? pane.tabs.count : position;
        pane.tabs.insert(index, { tabId: tabId, customTitle: customTitle });
        return tabId;
    }

    function addTab(pane: TerminalPane, dir: string, position: int): void {
        const tabId = createTab(pane, dir, "", position);
        if (tabId >= 0) {
            selectTab(pane, tabId);
        }
        scheduleSessionSave();
    }

    function newTabIn(pane: TerminalPane): void {
        addTab(pane, workingDirOf(pane), -1);
    }

    function selectTab(pane: TerminalPane, tabId: int): void {
        if (pane.indexOfTab(tabId) < 0) {
            return;
        }
        pane.currentTabId = tabId;
        activatePane(pane);
        Qt.callLater(focusCurrentTerminal);
    }

    function activatePane(pane: TerminalPane): void {
        if (pane) {
            activePaneIndex = pane.paneIndex;
        }
    }

    // Ferme l'onglet, après confirmation si un programme y tourne encore.
    function closeTab(tabId: int): void {
        const term = terminalFor(tabId);
        if (!term) {
            return;
        }
        if (DropDown.confirmCloseRunning && term.busy) {
            confirmCloseDialog.tabId = tabId;
            confirmCloseDialog.command = term.foregroundCommand;
            confirmCloseDialog.open();
            return;
        }
        removeTab(tabId);
    }

    function removeTab(tabId: int): void {
        const pane = paneOfTab(tabId);
        const term = terminalFor(tabId);
        if (!pane) {
            return;
        }
        const index = pane.indexOfTab(tabId);
        const wasCurrent = pane.currentTabId === tabId;
        if (pane.editingTabId === tabId) {
            pane.editingTabId = -1;
        }
        pane.tabs.remove(index);
        delete terminals[tabId];
        if (term) {
            term.destroy();
        }
        if (wasCurrent) {
            pane.currentTabId = pane.tabIdAt(Math.min(index, pane.tabs.count - 1));
        }
        if (pane.tabs.count === 0) {
            if (split) {
                // Le volet vidé disparaît.
                setSplitLayout("none");
            } else {
                // Comme Yakuake : fermer le dernier onglet rétracte la fenêtre
                // et en prépare un neuf pour la prochaine ouverture.
                DropDown.hideWindow();
                addTab(pane1, DropDown.homeDir, -1);
                return;
            }
        }
        Qt.callLater(focusCurrentTerminal);
        scheduleSessionSave();
    }

    // Déplacement dans le même volet (glisser-déposer, raccourcis).
    function moveTabTo(pane: TerminalPane, tabId: int, index: int): void {
        const from = pane.indexOfTab(tabId);
        const to = Math.max(0, Math.min(pane.tabs.count - 1, index));
        if (from >= 0 && from !== to) {
            pane.tabs.move(from, to, 1);
            scheduleSessionSave();
        }
    }

    function moveCurrentTab(delta: int): void {
        const pane = activePane;
        moveTabTo(pane, pane.currentTabId, pane.currentIndex() + delta);
    }

    // Transfert d'un onglet vers l'autre volet : le terminal est re-parenté.
    function transferTab(tabId: int, target: TerminalPane): void {
        const source = paneOfTab(tabId);
        const term = terminalFor(tabId);
        if (!source || !term || source === target) {
            return;
        }
        const index = source.indexOfTab(tabId);
        const customTitle = source.tabs.get(index).customTitle;
        const wasCurrent = source.currentTabId === tabId;
        source.tabs.remove(index);
        if (wasCurrent) {
            source.currentTabId = source.tabIdAt(Math.min(index, source.tabs.count - 1));
        }
        term.pane = target;
        term.parent = target.terminalArea;
        target.tabs.append({ tabId: tabId, customTitle: customTitle });
        target.currentTabId = tabId;
    }

    function moveTabToOtherPane(tabId: int): void {
        const source = paneOfTab(tabId);
        if (!source) {
            return;
        }
        if (!split) {
            // Un seul volet : on partage l'écran et l'onglet part dans le nouveau.
            if (source.tabs.count < 2) {
                return;
            }
            splitLayout = lastSplitLayout;
            transferTab(tabId, pane2);
            selectTab(pane2, tabId);
            scheduleSessionSave();
            return;
        }
        const target = source === pane1 ? pane2 : pane1;
        transferTab(tabId, target);
        if (source.tabs.count === 0) {
            setSplitLayout("none");
        } else {
            selectTab(target, tabId);
        }
        scheduleSessionSave();
    }

    property string lastSplitLayout: "leftRight"

    function setSplitLayout(layout: string): void {
        if (layout === splitLayout) {
            return;
        }
        if (layout === "none") {
            // Les onglets du second volet rejoignent le premier.
            const keep = activePaneIndex === 1 ? pane2.currentTabId : pane1.currentTabId;
            while (pane2.tabs.count > 0) {
                transferTab(pane2.tabIdAt(0), pane1);
            }
            if (keep >= 0 && pane1.indexOfTab(keep) >= 0) {
                pane1.currentTabId = keep;
            }
            splitLayout = "none";
            activePaneIndex = 0;
        } else {
            const wasSplit = split;
            splitLayout = layout;
            lastSplitLayout = layout;
            // Partager l'écran ouvre un nouveau terminal à côté, dans le même dossier.
            if (!wasSplit && pane2.tabs.count === 0) {
                addTab(pane2, workingDirOf(pane1), -1);
            }
        }
        Qt.callLater(focusCurrentTerminal);
        scheduleSessionSave();
    }

    function focusOtherPane(): void {
        if (split) {
            activePaneIndex = 1 - activePaneIndex;
            Qt.callLater(focusCurrentTerminal);
        }
    }

    function selectTabNumber(number: int): void {
        const tabId = activePane.tabIdAt(number);
        if (tabId >= 0) {
            selectTab(activePane, tabId);
        }
    }

    function nextTab(): void {
        const pane = activePane;
        if (pane.tabs.count > 1) {
            selectTab(pane, pane.tabIdAt((pane.currentIndex() + 1) % pane.tabs.count));
        }
    }

    function prevTab(): void {
        const pane = activePane;
        if (pane.tabs.count > 1) {
            selectTab(pane, pane.tabIdAt((pane.currentIndex() - 1 + pane.tabs.count) % pane.tabs.count));
        }
    }

    function renameTab(tabId: int): void {
        const pane = paneOfTab(tabId);
        if (pane) {
            selectTab(pane, tabId);
            pane.editingTabId = tabId;
        }
    }

    function setCustomTitle(tabId: int, text: string): void {
        const pane = paneOfTab(tabId);
        const term = terminalFor(tabId);
        if (!pane || !term) {
            return;
        }
        const index = pane.indexOfTab(tabId);
        // Valider le titre automatique tel quel ne doit pas le figer.
        const unchanged = text === term.autoTitle && !pane.tabs.get(index).customTitle;
        pane.tabs.setProperty(index, "customTitle", unchanged ? "" : text);
        scheduleSessionSave();
    }

    // Les flèches qui s'éloignent du bord d'ancrage agrandissent, les autres réduisent.
    function resizeTowards(direction: string): void {
        const away = ({ top: "down", bottom: "up", left: "right", right: "left" })[edge];
        const toward = ({ top: "up", bottom: "down", left: "left", right: "right" })[edge];
        if (direction === away) {
            DropDown.adjustDepth(5);
        } else if (direction === toward) {
            DropDown.adjustDepth(-5);
        }
    }

    // --- Session ----------------------------------------------------------------
    property bool sessionReady: false

    function sessionData(): var {
        const panes = [pane1, pane2].map(pane => {
            const tabs = [];
            for (let i = 0; i < pane.tabs.count; ++i) {
                const term = terminalFor(pane.tabIdAt(i));
                tabs.push({ dir: term ? term.workingDirectory : "", title: pane.tabs.get(i).customTitle });
            }
            return { current: pane.currentIndex(), tabs: tabs };
        });
        return { version: 1, layout: splitLayout, ratio: splitRatio, activePane: activePaneIndex, panes: panes };
    }

    function saveSessionNow(): void {
        if (sessionReady && DropDown.restoreSession) {
            DropDown.saveSession(JSON.stringify(sessionData()));
        }
    }

    function scheduleSessionSave(): void {
        if (sessionReady) {
            sessionSaveTimer.restart();
        }
    }

    function restoreSessionState(): bool {
        if (!DropDown.restoreSession) {
            return false;
        }
        let data = null;
        try {
            data = JSON.parse(DropDown.loadSession());
        } catch (e) {
            return false;
        }
        if (!data || !Array.isArray(data.panes)) {
            return false;
        }
        const panes = [pane1, pane2];
        for (let p = 0; p < 2 && p < data.panes.length; ++p) {
            const saved = data.panes[p];
            if (!saved || !Array.isArray(saved.tabs)) {
                continue;
            }
            const ids = [];
            for (const tab of saved.tabs) {
                // Un dossier disparu entre-temps ferait échouer le shell.
                const dir = tab && DropDown.isDirectory(tab.dir) ? tab.dir : DropDown.homeDir;
                const title = tab && typeof tab.title === "string" ? tab.title : "";
                const id = createTab(panes[p], dir, title, -1);
                if (id >= 0) {
                    ids.push(id);
                }
            }
            if (ids.length > 0) {
                const current = Number.isInteger(saved.current) ? saved.current : 0;
                panes[p].currentTabId = ids[Math.max(0, Math.min(ids.length - 1, current))];
            }
        }
        if (pane1.tabs.count + pane2.tabs.count === 0) {
            return false;
        }
        const layout = ["leftRight", "topBottom"].includes(data.layout) ? data.layout : "none";
        if (pane1.tabs.count > 0 && pane2.tabs.count > 0 && layout !== "none") {
            splitLayout = layout;
            lastSplitLayout = layout;
            activePaneIndex = data.activePane === 1 ? 1 : 0;
        } else {
            // Un seul volet occupé : tout revient dans le premier.
            splitLayout = "leftRight";
            setSplitLayout("none");
        }
        if (typeof data.ratio === "number" && data.ratio > 0) {
            splitRatio = Math.max(0.15, Math.min(0.85, data.ratio));
        }
        return true;
    }

    Timer {
        id: sessionSaveTimer
        interval: 1000
        onTriggered: root.saveSessionNow()
    }

    // Les dossiers courants changent sans que KwiDrop en soit averti en détail :
    // on enregistre régulièrement (rien n'est écrit si rien n'a changé).
    Timer {
        interval: 10000
        repeat: true
        running: root.sessionReady && DropDown.restoreSession
        onTriggered: root.saveSessionNow()
    }

    Connections {
        target: Qt.application
        function onAboutToQuit(): void {
            root.saveSessionNow();
        }
    }

    Component.onCompleted: {
        applyRestingState(false);
        if (!restoreSessionState()) {
            addTab(pane1, DropDown.homeDir, -1);
        }
        sessionReady = true;
        saveSessionNow();
    }

    Connections {
        target: DropDown
        function onWindowShown(): void {
            root.menuBarReady = true;
            root.animateOpen();
            Qt.callLater(root.focusCurrentTerminal);
        }
        function onHideRequested(): void {
            root.animateClose();
        }
        function onSettingsRequested(): void {
            settingsDialog.open();
        }
        function onQuitRequested(): void {
            const busy = DropDown.confirmCloseRunning ? root.busyTabCount() : 0;
            if (busy === 0) {
                root.saveSessionNow();
                DropDown.quit();
                return;
            }
            confirmQuitDialog.busyCount = busy;
            DropDown.showWindow();
            confirmQuitDialog.open();
        }
    }

    // Un volet de l'écran partagé.
    component Pane: TerminalPane {
        app: root
        active: root.activePaneIndex === paneIndex && (paneIndex === 0 || root.split)
        highlightActive: root.split
        terminalBackground: root.terminalBackground
        terminalForeground: root.terminalForeground
        backgroundOpacity: DropDown.effectiveBackgroundOpacity
        barRadius: root.island ? Math.max(0, root.islandRadius - root.islandPadding) : 0
    }

    Component {
        id: terminalComponent
        TerminalTab {}
    }

    // --- Actions --------------------------------------------------------------
    // Partagées par les raccourcis clavier, les menus et le menu global.
    function withView(action: var): void {
        if (activeView) {
            action(activeView);
        }
    }
    function newTab(): void { newTabIn(activePane); }
    function closeCurrentTab(): void { closeTab(activePane.currentTabId); }
    function copy(): void { withView(view => view.copy()); }
    function paste(): void { withView(view => view.paste()); }
    function selectAll(): void { withView(view => view.selectAll()); }
    function clearScrollback(): void {
        if (activeTerminal) {
            activeTerminal.session.clearScrollback();
        }
    }
    function resetTerminal(): void {
        if (activeTerminal) {
            activeTerminal.session.resetTerminal();
        }
    }
    function resetAndClear(): void {
        if (activeTerminal) {
            activeTerminal.resetAndClear();
        }
    }
    function zoomIn(): void { withView(view => view.zoomIn()); }
    function zoomOut(): void { withView(view => view.zoomOut()); }
    function resetZoom(): void { withView(view => view.resetZoom()); }

    // En mode menu global, les éléments du menu enregistrent eux-mêmes leurs
    // raccourcis : un Shortcut de même séquence rendrait les deux ambigus (et
    // aucun ne se déclencherait). Ces Shortcut sont donc désactivés dans ce mode.
    readonly property bool shortcutsInMenu: DropDown.globalMenuActive

    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+T"
        onActivated: root.newTab()
    }
    Shortcut {
        // Raccourci de ddterm.
        sequence: "Ctrl+Shift+N"
        onActivated: root.newTab()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+W"
        onActivated: root.closeCurrentTab()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Tab"
        onActivated: root.nextTab()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+Tab"
        onActivated: root.prevTab()
    }
    Shortcut {
        sequence: "Ctrl+PgDown"
        onActivated: root.nextTab()
    }
    Shortcut {
        sequence: "Ctrl+PgUp"
        onActivated: root.prevTab()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+PgDown"
        onActivated: root.moveCurrentTab(1)
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+PgUp"
        onActivated: root.moveCurrentTab(-1)
    }
    // Alt+1 … Alt+9, Alt+0 : aller à l'onglet N du volet actif.
    Instantiator {
        model: 10
        delegate: Shortcut {
            required property int index
            sequence: "Alt+" + ((index + 1) % 10)
            onActivated: root.selectTabNumber(index)
        }
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+O"
        onActivated: root.focusOtherPane()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+C"
        onActivated: root.copy()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+Shift+V"
        onActivated: root.paste()
    }
    Shortcut {
        // StandardKey.ZoomIn vaut Ctrl++ ; Ctrl+= évite d'avoir à presser Maj
        // sur les claviers où « + » est en position haute (toujours actif : il
        // ne figure pas dans le menu).
        sequences: root.shortcutsInMenu ? ["Ctrl+="] : [StandardKey.ZoomIn, "Ctrl+="]
        onActivated: root.zoomIn()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequences: [StandardKey.ZoomOut]
        onActivated: root.zoomOut()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "Ctrl+0"
        onActivated: root.resetZoom()
    }
    Shortcut {
        enabled: !root.shortcutsInMenu
        sequence: "F11"
        onActivated: DropDown.maximized = !DropDown.maximized
    }
    Shortcut {
        sequence: "Alt+Shift+Up"
        onActivated: root.resizeTowards("up")
    }
    Shortcut {
        sequence: "Alt+Shift+Down"
        onActivated: root.resizeTowards("down")
    }
    Shortcut {
        sequence: "Alt+Shift+Left"
        onActivated: root.resizeTowards("left")
    }
    Shortcut {
        sequence: "Alt+Shift+Right"
        onActivated: root.resizeTowards("right")
    }
    Shortcut {
        // Seulement depuis le terminal : Échap ferme aussi menus, dialogues et renommage.
        enabled: DropDown.hideOnEscape && root.activeView !== null && root.activeView.activeFocus
        sequence: "Escape"
        onActivated: DropDown.hideWindow()
    }

    // --- Menus de la fenêtre -----------------------------------------------------
    // Éléments réutilisés dans plusieurs menus.
    component MaximizeItem: Controls.MenuItem {
        text: KI18n.i18nc("@option:check", "Maximize")
        icon.name: "view-fullscreen"
        checkable: true
        checked: DropDown.maximized
        onToggled: DropDown.maximized = checked
    }
    component TransparencyItem: Controls.MenuItem {
        text: KI18n.i18nc("@option:check", "Transparent Background")
        icon.name: "contrast"
        checkable: true
        checked: DropDown.transparentBackground
        onToggled: DropDown.transparentBackground = checked
    }
    component KeepOpenItem: Controls.MenuItem {
        text: KI18n.i18nc("@option:check", "Keep Open When Focus Is Lost")
        icon.name: "pin"
        checkable: true
        checked: DropDown.keepOpen
        onToggled: DropDown.keepOpen = checked
    }
    component ScrollbarItem: Controls.MenuItem {
        text: KI18n.i18nc("@option:check", "Show Scrollbar")
        checkable: true
        checked: DropDown.showScrollBar
        onToggled: DropDown.showScrollBar = checked
    }
    component LayoutMenu: Controls.Menu {
        title: KI18n.i18nc("@title:menu", "Layout")
        icon.name: "view-split-left-right"

        Controls.MenuItem {
            text: KI18n.i18nc("@option:radio", "No Split")
            icon.name: "view-left-close"
            checkable: true
            checked: !root.split
            onTriggered: root.setSplitLayout("none")
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@option:radio", "Split Left/Right")
            icon.name: "view-split-left-right"
            checkable: true
            checked: root.splitLayout === "leftRight"
            onTriggered: root.setSplitLayout("leftRight")
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@option:radio", "Split Top/Bottom")
            icon.name: "view-split-top-bottom"
            checkable: true
            checked: root.splitLayout === "topBottom"
            onTriggered: root.setSplitLayout("topBottom")
        }
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Move Tab to Other Pane")
            icon.name: "tab-detach"
            enabled: root.split || pane1.tabs.count > 1
            onTriggered: root.moveTabToOtherPane(root.activePane.currentTabId)
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Focus Other Pane")
            icon.name: "go-next-view"
            enabled: root.split
            onTriggered: root.focusOtherPane()
        }
    }

    // Menu principal (bouton à droite de la barre d'onglets).
    Controls.Menu {
        id: mainMenu

        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "New Tab")
            icon.name: "tab-new"
            onTriggered: root.newTab()
        }
        LayoutMenu {}
        Controls.MenuSeparator {}
        MaximizeItem {}
        TransparencyItem {}
        KeepOpenItem {}
        ScrollbarItem {}
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Preferences…")
            icon.name: "configure"
            onTriggered: settingsDialog.open()
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Retract")
            icon.name: ({ top: "go-up", bottom: "go-down", left: "go-previous", right: "go-next" })[root.edge] ?? "go-up"
            onTriggered: DropDown.hideWindow()
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Quit KwiDrop")
            icon.name: "application-exit"
            onTriggered: DropDown.requestQuit()
        }

        onClosed: Qt.callLater(root.focusCurrentTerminal)
    }

    function openMainMenu(button: Item, below: bool): void {
        if (mainMenu.visible) {
            mainMenu.close();
            return;
        }
        mainMenu.popup(button, button.width - mainMenu.implicitWidth, below ? button.height : -mainMenu.implicitHeight);
    }

    // Menu d'un onglet (clic droit sur l'onglet).
    Controls.Menu {
        id: tabMenu

        property int tabId: -1
        property TerminalPane pane: null
        readonly property int index: pane ? pane.indexOfTab(tabId) : -1

        function hasCustomTitle(): bool {
            return pane !== null && index >= 0 && pane.tabs.get(index).customTitle.length > 0;
        }

        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Rename Tab…")
            icon.name: "edit-rename"
            onTriggered: root.renameTab(tabMenu.tabId)
        }
        Controls.MenuItem {
            id: resetTitleItem
            text: KI18n.i18nc("@action:inmenu", "Use Automatic Title")
            icon.name: "edit-undo"
            onTriggered: root.setCustomTitle(tabMenu.tabId, "")
        }
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "New Tab Before This One")
            icon.name: "tab-new"
            onTriggered: root.addTab(tabMenu.pane, root.workingDirOf(tabMenu.pane), tabMenu.index)
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "New Tab After This One")
            icon.name: "tab-new"
            onTriggered: root.addTab(tabMenu.pane, root.workingDirOf(tabMenu.pane), tabMenu.index + 1)
        }
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Move Tab Left")
            icon.name: "go-previous"
            enabled: tabMenu.index > 0
            onTriggered: root.moveTabTo(tabMenu.pane, tabMenu.tabId, tabMenu.index - 1)
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Move Tab Right")
            icon.name: "go-next"
            enabled: tabMenu.pane !== null && tabMenu.index < tabMenu.pane.tabs.count - 1
            onTriggered: root.moveTabTo(tabMenu.pane, tabMenu.tabId, tabMenu.index + 1)
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Move Tab to Other Pane")
            icon.name: "tab-detach"
            enabled: root.split || pane1.tabs.count > 1
            onTriggered: root.moveTabToOtherPane(tabMenu.tabId)
        }
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Close Tab")
            icon.name: "tab-close"
            onTriggered: root.closeTab(tabMenu.tabId)
        }

        onAboutToShow: resetTitleItem.enabled = hasCustomTitle()
        onClosed: Qt.callLater(root.focusCurrentTerminal)
    }

    function openTabMenu(pane: TerminalPane, tabId: int): void {
        selectTab(pane, tabId);
        tabMenu.pane = pane;
        tabMenu.tabId = tabId;
        tabMenu.popup();
    }

    // Menu contextuel du terminal.
    Controls.Menu {
        id: terminalMenu

        property TerminalTab terminal: null
        // Lien survolé au moment du clic droit.
        property url link
        readonly property bool hasLink: link.toString().length > 0

        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Open Link")
            icon.name: "internet-services"
            visible: terminalMenu.hasLink
            height: visible ? implicitHeight : 0
            onTriggered: DropDown.openUrl(terminalMenu.link)
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Copy Link Address")
            icon.name: "edit-copy"
            visible: terminalMenu.hasLink
            height: visible ? implicitHeight : 0
            onTriggered: terminalMenu.terminal.view.copyLink(terminalMenu.link)
        }
        Controls.MenuSeparator {
            visible: terminalMenu.hasLink
            height: visible ? implicitHeight : 0
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Copy")
            icon.name: "edit-copy"
            enabled: terminalMenu.terminal !== null && terminalMenu.terminal.view.hasSelection
            onTriggered: terminalMenu.terminal.view.copy()
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Paste")
            icon.name: "edit-paste"
            onTriggered: terminalMenu.terminal.view.paste()
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Select All")
            icon.name: "edit-select-all"
            onTriggered: terminalMenu.terminal.view.selectAll()
        }
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Clear Scrollback")
            icon.name: "edit-clear-history"
            onTriggered: terminalMenu.terminal.session.clearScrollback()
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Reset")
            icon.name: "view-refresh"
            onTriggered: terminalMenu.terminal.session.resetTerminal()
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Reset and Clear")
            icon.name: "edit-clear-all"
            onTriggered: terminalMenu.terminal.resetAndClear()
        }
        Controls.MenuSeparator {}
        Controls.Menu {
            title: KI18n.i18nc("@title:menu", "Zoom")
            icon.name: "zoom"

            Controls.MenuItem {
                text: KI18n.i18nc("@action:inmenu", "Zoom In")
                icon.name: "zoom-in"
                onTriggered: terminalMenu.terminal.view.zoomIn()
            }
            Controls.MenuItem {
                text: KI18n.i18nc("@action:inmenu", "Zoom Out")
                icon.name: "zoom-out"
                onTriggered: terminalMenu.terminal.view.zoomOut()
            }
            Controls.MenuItem {
                text: KI18n.i18nc("@action:inmenu", "Reset Zoom")
                icon.name: "zoom-original"
                onTriggered: terminalMenu.terminal.view.resetZoom()
            }
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "New Tab")
            icon.name: "tab-new"
            onTriggered: root.newTabIn(terminalMenu.terminal.pane)
        }
        LayoutMenu {}
        Controls.Menu {
            title: KI18n.i18nc("@title:menu", "Window")
            icon.name: "window"

            MaximizeItem {}
            TransparencyItem {}
            KeepOpenItem {}
            ScrollbarItem {}
        }
        Controls.MenuSeparator {}
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Close Tab")
            icon.name: "tab-close"
            onTriggered: root.closeTab(terminalMenu.terminal.tabId)
        }
        Controls.MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Preferences…")
            icon.name: "configure"
            onTriggered: settingsDialog.open()
        }

        onClosed: Qt.callLater(root.focusCurrentTerminal)
    }

    function openTerminalMenu(term: TerminalTab): void {
        terminalMenu.terminal = term;
        terminalMenu.link = term.view.hoveredLink;
        terminalMenu.popup();
    }

    // --- Menu global -----------------------------------------------------------
    // Exporté vers l'applet « Menu global » de Plasma par l'intégration KDE de Qt.
    // Créé seulement en mode menu global (fenêtre d'application normale), et
    // seulement après le premier affichage : la barre de menus native crée la
    // fenêtre plateforme (winId) dès qu'on la lui associe, donc avant que DropDown
    // ait réglé sa transparence et ses drapeaux, ce qui donne une fenêtre noire.
    property bool menuBarReady: false

    Instantiator {
        active: DropDown.globalMenuActive && root.menuBarReady

        delegate: Platform.MenuBar {
            window: root

            Platform.Menu {
                title: KI18n.i18nc("@title:menu", "&File")

                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "New Tab")
                    icon.name: "tab-new"
                    shortcut: "Ctrl+Shift+T"
                    onTriggered: root.newTab()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Close Tab")
                    icon.name: "tab-close"
                    shortcut: "Ctrl+Shift+W"
                    onTriggered: root.closeCurrentTab()
                }
                Platform.MenuSeparator {}
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Retract")
                    icon.name: "go-up"
                    onTriggered: DropDown.hideWindow()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Quit KwiDrop")
                    icon.name: "application-exit"
                    onTriggered: DropDown.requestQuit()
                }
            }

            Platform.Menu {
                title: KI18n.i18nc("@title:menu", "&Edit")

                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Copy")
                    icon.name: "edit-copy"
                    shortcut: "Ctrl+Shift+C"
                    enabled: root.activeView ? root.activeView.hasSelection : false
                    onTriggered: root.copy()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Paste")
                    icon.name: "edit-paste"
                    shortcut: "Ctrl+Shift+V"
                    onTriggered: root.paste()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Select All")
                    icon.name: "edit-select-all"
                    onTriggered: root.selectAll()
                }
                Platform.MenuSeparator {}
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Clear Scrollback")
                    icon.name: "edit-clear-history"
                    onTriggered: root.clearScrollback()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Reset")
                    icon.name: "view-refresh"
                    onTriggered: root.resetTerminal()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Reset and Clear")
                    icon.name: "edit-clear-all"
                    onTriggered: root.resetAndClear()
                }
            }

            Platform.Menu {
                title: KI18n.i18nc("@title:menu", "&View")

                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Zoom In")
                    icon.name: "zoom-in"
                    shortcut: StandardKey.ZoomIn
                    onTriggered: root.zoomIn()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Zoom Out")
                    icon.name: "zoom-out"
                    shortcut: StandardKey.ZoomOut
                    onTriggered: root.zoomOut()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Reset Zoom")
                    icon.name: "zoom-original"
                    shortcut: "Ctrl+0"
                    onTriggered: root.resetZoom()
                }
                Platform.MenuSeparator {}
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:radio", "No Split")
                    checkable: true
                    checked: !root.split
                    onTriggered: root.setSplitLayout("none")
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:radio", "Split Left/Right")
                    checkable: true
                    checked: root.splitLayout === "leftRight"
                    onTriggered: root.setSplitLayout("leftRight")
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:radio", "Split Top/Bottom")
                    checkable: true
                    checked: root.splitLayout === "topBottom"
                    onTriggered: root.setSplitLayout("topBottom")
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Focus Other Pane")
                    shortcut: "Ctrl+Shift+O"
                    enabled: root.split
                    onTriggered: root.focusOtherPane()
                }
                Platform.MenuSeparator {}
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:check", "Maximize")
                    shortcut: "F11"
                    checkable: true
                    checked: DropDown.maximized
                    onTriggered: DropDown.maximized = checked
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:check", "Transparent Background")
                    checkable: true
                    checked: DropDown.transparentBackground
                    onTriggered: DropDown.transparentBackground = checked
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:check", "Show Scrollbar")
                    checkable: true
                    checked: DropDown.showScrollBar
                    onTriggered: DropDown.showScrollBar = checked
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@option:check", "Keep Open When Focus Is Lost")
                    checkable: true
                    checked: DropDown.keepOpen
                    onTriggered: DropDown.keepOpen = checked
                }
            }

            Platform.Menu {
                id: tabsMenu
                title: KI18n.i18nc("@title:menu", "&Tabs")

                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Next Tab")
                    icon.name: "go-next-view"
                    shortcut: "Ctrl+Tab"
                    enabled: root.activePane.tabs.count > 1
                    onTriggered: root.nextTab()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Previous Tab")
                    icon.name: "go-previous-view"
                    shortcut: "Ctrl+Shift+Tab"
                    enabled: root.activePane.tabs.count > 1
                    onTriggered: root.prevTab()
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Move Tab Left")
                    shortcut: "Ctrl+Shift+PgUp"
                    onTriggered: root.moveCurrentTab(-1)
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Move Tab Right")
                    shortcut: "Ctrl+Shift+PgDown"
                    onTriggered: root.moveCurrentTab(1)
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Move Tab to Other Pane")
                    enabled: root.split || pane1.tabs.count > 1
                    onTriggered: root.moveTabToOtherPane(root.activePane.currentTabId)
                }
                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Rename Tab…")
                    icon.name: "edit-rename"
                    onTriggered: root.renameTab(root.activePane.currentTabId)
                }
                Platform.MenuSeparator {}

                // Un élément par onglet du volet actif, coché pour l'onglet courant.
                Instantiator {
                    // Après les 7 éléments fixes ci-dessus.
                    readonly property int firstIndex: 7

                    model: root.activePane.tabs
                    delegate: Platform.MenuItem {
                        required property int tabId
                        required property string customTitle
                        readonly property TerminalTab terminal: root.terminalFor(tabId)

                        text: customTitle || (terminal ? terminal.autoTitle : "")
                        checkable: true
                        checked: tabId === root.activePane.currentTabId
                        onTriggered: root.selectTab(root.activePane, tabId)
                    }
                    onObjectAdded: (index, object) => tabsMenu.insertItem(firstIndex + index, object)
                    onObjectRemoved: (index, object) => tabsMenu.removeItem(object)
                }
            }

            Platform.Menu {
                title: KI18n.i18nc("@title:menu", "&Settings")

                Platform.MenuItem {
                    text: KI18n.i18nc("@action:inmenu", "Configure KwiDrop…")
                    icon.name: "configure"
                    onTriggered: settingsDialog.open()
                }
            }
        }
    }

    SettingsDialog {
        id: settingsDialog
        onClosed: Qt.callLater(root.focusCurrentTerminal)
    }

    component ConfirmDialog: Controls.Dialog {
        id: confirm
        property string message
        property string acceptText

        modal: true
        anchors.centerIn: Controls.Overlay.overlay
        width: Math.min(480, parent ? parent.width - 40 : 480)
        standardButtons: Controls.Dialog.Ok | Controls.Dialog.Cancel
        Component.onCompleted: standardButton(Controls.Dialog.Ok).text = acceptText

        Controls.Label {
            width: confirm.availableWidth
            text: confirm.message
            wrapMode: Text.Wrap
        }
    }

    ConfirmDialog {
        id: confirmCloseDialog
        onClosed: Qt.callLater(root.focusCurrentTerminal)
        property int tabId: -1
        property string command

        title: KI18n.i18nc("@title:dialog", "Close Tab?")
        acceptText: KI18n.i18nc("@action:button", "Close Tab")
        message: command.length > 0
            ? KI18n.i18nc("@info %1 is a program name", "“%1” is still running in this tab. Closing the tab will stop it.", command)
            : KI18n.i18nc("@info", "A program is still running in this tab. Closing the tab will stop it.")
        onAccepted: root.removeTab(tabId)
    }

    ConfirmDialog {
        id: confirmQuitDialog
        onClosed: Qt.callLater(root.focusCurrentTerminal)
        property int busyCount: 0

        title: KI18n.i18nc("@title:dialog", "Quit KwiDrop?")
        acceptText: KI18n.i18nc("@action:button", "Quit")
        message: KI18n.i18ncp("@info", "A program is still running in one tab. Quitting will stop it.",
            "Programs are still running in %1 tabs. Quitting will stop them.", busyCount)
        onAccepted: {
            root.saveSessionNow();
            DropDown.quit();
        }
    }

    Controls.Dialog {
        id: pasteDialog

        // Propriété objet typée : la référence repasse à null si l'onglet est fermé entre-temps.
        property Kwi.Session origin: null
        property string pasteText

        function ask(session: Kwi.Session, text: string): void {
            origin = session;
            pasteText = text;
            open();
        }

        title: KI18n.i18nc("@title:dialog", "Paste Multiple Lines?")
        modal: true
        anchors.centerIn: Controls.Overlay.overlay
        width: Math.min(620, root.width - 40)
        standardButtons: Controls.Dialog.Ok | Controls.Dialog.Cancel
        Component.onCompleted: standardButton(Controls.Dialog.Ok).text = KI18n.i18nc("@action:button", "Paste")

        onAccepted: {
            if (origin) {
                origin.pasteApprovedText(pasteText);
            }
        }
        onClosed: {
            origin = null;
            pasteText = "";
            Qt.callLater(root.focusCurrentTerminal);
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: Kirigami.Units.smallSpacing

            Controls.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: KI18n.i18ncp("@info", "The text to paste contains %1 line. Each line break may run a command.",
                    "The text to paste contains %1 lines. Each line break may run a command.",
                    pasteDialog.pasteText.replace(/\n+$/, "").split("\n").length)
            }

            Controls.ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(220, previewArea.implicitHeight + 8)

                Controls.TextArea {
                    id: previewArea
                    readOnly: true
                    text: pasteDialog.pasteText
                    font.family: "monospace"
                    wrapMode: TextEdit.NoWrap
                }
            }
        }
    }

    Item {
        id: card

        readonly property real radius: root.cardRadius

        // Collée au bord choisi, centrée le long de celui-ci ; décalée hors de la
        // fenêtre selon slideOffset (style « slide »).
        x: (root.edge === "left" ? 0 : root.edge === "right" ? root.width - width : (root.width - width) / 2)
            + (root.edge === "left" ? -root.slideOffset * root.width : root.edge === "right" ? root.slideOffset * root.width : 0)
        y: (root.edge === "top" ? 0 : root.edge === "bottom" ? root.height - height : (root.height - height) / 2)
            + (root.edge === "top" ? -root.slideOffset * root.height : root.edge === "bottom" ? root.slideOffset * root.height : 0)
        width: root.cardWidth
        height: root.cardHeight
        opacity: root.cardOpacity
        clip: true

        // Fond de l'île : la carte arrondie porte le fond du terminal, qui est
        // alors peint transparent (voir TerminalTab.view.backgroundOpacity).
        Rectangle {
            anchors.fill: parent
            visible: root.island
            radius: card.radius
            color: Qt.alpha(root.terminalBackground, DropDown.effectiveBackgroundOpacity)
        }

        // Le contenu garde la taille de la fenêtre et reste immobile pendant que
        // l'île s'étire ; en mode « slide », il suit la carte.
        Item {
            x: root.island ? -card.x : 0
            y: root.island ? -card.y : 0
            width: root.width
            height: root.height
            opacity: root.contentOpacity
            visible: opacity > 0

            Controls.SplitView {
                id: splitView

                anchors.fill: parent
                anchors.margins: root.island ? root.islandPadding : 0
                orientation: root.splitLayout === "topBottom" ? Qt.Vertical : Qt.Horizontal

                // Mémorise la proportion après un glissement de la poignée, puis
                // rétablit la liaison pour suivre les changements de taille.
                onResizingChanged: {
                    if (resizing) {
                        return;
                    }
                    const total = orientation === Qt.Horizontal ? width : height;
                    const first = orientation === Qt.Horizontal ? pane1.width : pane1.height;
                    if (total > 0) {
                        root.splitRatio = Math.max(0.15, Math.min(0.85, first / total));
                    }
                    pane1.bindPreferredSize();
                    root.scheduleSessionSave();
                }

                handle: Item {
                    id: splitHandle
                    readonly property bool highlighted: Controls.SplitHandle.pressed || Controls.SplitHandle.hovered
                    implicitWidth: Kirigami.Units.smallSpacing * 1.5
                    implicitHeight: Kirigami.Units.smallSpacing * 1.5

                    Rectangle {
                        anchors.centerIn: parent
                        width: splitView.orientation === Qt.Horizontal ? 1 : parent.width
                        height: splitView.orientation === Qt.Horizontal ? parent.height : 1
                        color: splitHandle.highlighted ? Kirigami.Theme.highlightColor : Qt.alpha(root.terminalForeground, 0.15)
                    }
                }

                Pane {
                    id: pane1
                    paneIndex: 0
                    showMainMenuButton: !root.split
                    Controls.SplitView.fillWidth: !root.split
                    Controls.SplitView.fillHeight: !root.split
                    Controls.SplitView.minimumWidth: Kirigami.Units.gridUnit * 10
                    Controls.SplitView.minimumHeight: Kirigami.Units.gridUnit * 6
                    Controls.SplitView.preferredWidth: splitView.width * root.splitRatio
                    Controls.SplitView.preferredHeight: splitView.height * root.splitRatio

                    // SplitView remplace la taille préférée quand on tire la poignée.
                    function bindPreferredSize(): void {
                        Controls.SplitView.preferredWidth = Qt.binding(() => splitView.width * root.splitRatio);
                        Controls.SplitView.preferredHeight = Qt.binding(() => splitView.height * root.splitRatio);
                    }
                }

                Pane {
                    id: pane2
                    paneIndex: 1
                    visible: root.split
                    showMainMenuButton: root.split
                    Controls.SplitView.fillWidth: root.split
                    Controls.SplitView.fillHeight: root.split
                    Controls.SplitView.minimumWidth: Kirigami.Units.gridUnit * 10
                    Controls.SplitView.minimumHeight: Kirigami.Units.gridUnit * 6
                }
            }
        }

        // Poignée de redimensionnement, sur le bord opposé au bord d'ancrage.
        MouseArea {
            id: resizeHandle

            readonly property real thickness: Kirigami.Units.smallSpacing * 1.5
            property real pressPosition: 0

            visible: !root.animating && root.cardOpacity > 0 && root.slideOffset === 0
            x: root.edge === "left" ? parent.width - thickness : 0
            y: root.edge === "top" ? parent.height - thickness : 0
            width: root.horizontalEdge ? parent.width : thickness
            height: root.horizontalEdge ? thickness : parent.height
            hoverEnabled: true
            preventStealing: true
            cursorShape: root.horizontalEdge ? Qt.SizeVerCursor : Qt.SizeHorCursor

            onPressed: mouse => pressPosition = root.horizontalEdge ? mouse.y : mouse.x
            onPositionChanged: mouse => {
                if (!pressed) {
                    return;
                }
                // Décalage par rapport au point saisi : la poignée suit la fenêtre
                // une fois redimensionnée, le calcul ne cumule donc pas d'erreur.
                const offset = (root.horizontalEdge ? mouse.y : mouse.x) - pressPosition;
                const outward = root.edge === "top" || root.edge === "left" ? offset : -offset;
                if (Math.abs(outward) >= 1) {
                    DropDown.setDepthPixels((root.horizontalEdge ? root.height : root.width) + outward);
                }
            }
            onReleased: Qt.callLater(root.focusCurrentTerminal)

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: height / 2
                color: Kirigami.Theme.highlightColor
                opacity: resizeHandle.pressed ? 0.8 : resizeHandle.containsMouse ? 0.5 : 0
                Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
            }
        }

        // Bordure, par-dessus le contenu.
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            radius: card.radius
            border.color: Qt.alpha(root.terminalForeground, root.island ? 0.18 : 0.12)
            border.width: 1
        }
    }
}
