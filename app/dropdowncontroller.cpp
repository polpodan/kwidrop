#include "dropdowncontroller.h"
#include "workareatracker.h"

#include <KConfig>
#include <KConfigGroup>
#include <KGlobalAccel>
#include <KLocalizedString>
#include <KStatusNotifierItem>
#include <KWindowEffects>
#include <KWindowSystem>
#include <KX11Extras>
#include <LayerShellQt/Window>

#include <QAction>
#include <QCollator>
#include <QCoreApplication>
#include <QCursor>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QJSEngine>
#include <QMenu>
#include <QPainterPath>
#include <QQmlEngine>
#include <QScreen>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
// Délai entre une modification et l'écriture sur disque : évite une écriture
// (et un fsync) à chaque cran d'un curseur.
constexpr int SaveDelayMs = 400;

// Un clic sur l'icône de la zone de notification retire d'abord le focus à la
// fenêtre (qui se rétracte), puis émet activateRequested. Sans ce garde-fou,
// la fenêtre se rouvrirait aussitôt.
constexpr qint64 ReopenGuardMs = 300;

// Délai maximal accordé à KWin pour indiquer l'écran actif : l'ouverture
// ne doit jamais être retardée de façon perceptible.
constexpr int ActiveOutputTimeoutMs = 150;

DropDownController *s_instance = nullptr;

const QStringList s_cursorStyles = {u"block"_s, u"beam"_s, u"underline"_s};
const QStringList s_tabBarPositions = {u"bottom"_s, u"top"_s};
const QStringList s_animationStyles = {u"slide"_s, u"island"_s};
const QStringList s_screenEdges = {u"top"_s, u"bottom"_s, u"left"_s, u"right"_s};

// Filet de sécurité si le QML ne signale pas la fin de l'animation de fermeture.
// Large, pour ne pas couper l'animation quand Plasma est réglé sur des animations lentes.
constexpr int HideFallbackMs = 4000;

QString validated(const QString &value, const QStringList &allowed)
{
    return allowed.contains(value) ? value : allowed.constFirst();
}

double clampFontSize(double size)
{
    return size <= 0.0 ? 0.0 : std::clamp(size, DropDownController::MinFontPointSize, DropDownController::MaxFontPointSize);
}

template<typename T>
bool assign(T &member, const T &value)
{
    if (member == value) {
        return false;
    }
    member = value;
    return true;
}

bool assign(double &member, double value)
{
    if (qFuzzyCompare(member, value)) {
        return false;
    }
    member = value;
    return true;
}
} // namespace

DropDownController::DropDownController(QObject *parent)
    : QObject(parent)
    , m_settings(u"kwidrop"_s, u"kwidrop"_s)
{
    Q_ASSERT(!s_instance);
    s_instance = this;

    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(SaveDelayMs);
    connect(&m_saveTimer, &QTimer::timeout, this, &DropDownController::saveSettings);
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this]() {
        if (m_saveTimer.isActive()) {
            m_saveTimer.stop();
            saveSettings();
        }
    });

    m_hideFallbackTimer.setSingleShot(true);
    m_hideFallbackTimer.setInterval(HideFallbackMs);
    connect(&m_hideFallbackTimer, &QTimer::timeout, this, &DropDownController::finishHide);

    loadSettings();
    // Le type de fenêtre (layer-shell ou fenêtre normale) ne peut plus changer
    // une fois la fenêtre créée : le réglage s'applique au prochain démarrage.
    m_globalMenuActive = m_globalMenu;
    reloadColorSchemes();

    // Nécessite que le nom D-Bus org.kde.kwidrop soit déjà pris (KDBusService dans main()).
    m_workArea = new WorkAreaTracker(this);
    connect(m_workArea, &WorkAreaTracker::changed, this, &DropDownController::updateGeometry);
    setupGlobalShortcut();
    setupTrayIcon();
}

DropDownController::~DropDownController()
{
    if (m_saveTimer.isActive()) {
        saveSettings();
    }
    s_instance = nullptr;
}

DropDownController *DropDownController::create(QQmlEngine *qmlEngine, QJSEngine *jsEngine)
{
    Q_UNUSED(qmlEngine)
    Q_UNUSED(jsEngine)
    Q_ASSERT(s_instance);
    // L'instance appartient à main() : le moteur ne doit pas la détruire.
    QJSEngine::setObjectOwnership(s_instance, QJSEngine::CppOwnership);
    return s_instance;
}

void DropDownController::loadSettings()
{
    m_keepOpen = m_settings.value(u"Window/KeepOpen"_s, false).toBool();
    m_widthPercent = std::clamp(m_settings.value(u"Window/WidthPercent"_s, 90.0).toDouble(), MinWidthPercent, 100.0);
    m_heightPercent = std::clamp(m_settings.value(u"Window/HeightPercent"_s, 50.0).toDouble(), MinHeightPercent, 100.0);
    m_maximized = m_settings.value(u"Window/Maximized"_s, false).toBool();
    m_followActiveScreen = m_settings.value(u"Window/FollowActiveScreen"_s, true).toBool();
    m_animationStyle = validated(m_settings.value(u"Window/AnimationStyle"_s).toString(), s_animationStyles);
    m_screenEdge = validated(m_settings.value(u"Window/ScreenEdge"_s).toString(), s_screenEdges);
    m_avoidPanels = m_settings.value(u"Window/AvoidPanels"_s, true).toBool();
    m_globalMenu = m_settings.value(u"Window/GlobalMenu"_s, false).toBool();
    m_hideOnEscape = m_settings.value(u"Behavior/HideOnEscape"_s, false).toBool();
    m_restoreSession = m_settings.value(u"Behavior/RestoreSession"_s, true).toBool();

    m_colorScheme = m_settings.value(u"Appearance/ColorScheme"_s, u"system"_s).toString();
    if (m_colorScheme.isEmpty()) {
        m_colorScheme = u"system"_s;
    } else if (m_colorScheme != u"system"_s && !m_colorScheme.contains(u':')) {
        // Ancien format : nom de fichier sans préfixe.
        m_colorScheme = u"konsole:"_s + m_colorScheme + u".colorscheme"_s;
    }
    m_backgroundOpacity = std::clamp(m_settings.value(u"Appearance/BackgroundOpacity"_s, 0.90).toDouble(), MinBackgroundOpacity, 1.0);
    m_backgroundBlur = m_settings.value(u"Appearance/BackgroundBlur"_s, true).toBool();
    m_transparentBackground = m_settings.value(u"Appearance/TransparentBackground"_s, true).toBool();
    m_fontFamily = m_settings.value(u"Appearance/FontFamily"_s, QString()).toString();
    m_fontPointSize = clampFontSize(m_settings.value(u"Appearance/FontPointSize"_s, 0.0).toDouble());
    m_boldFontEnabled = m_settings.value(u"Appearance/BoldFontEnabled"_s, true).toBool();
    m_boldIsBright = m_settings.value(u"Appearance/BoldIsBright"_s, false).toBool();
    m_showScrollBar = m_settings.value(u"Appearance/ShowScrollBar"_s, true).toBool();
    m_tabBarPosition = validated(m_settings.value(u"Appearance/TabBarPosition"_s).toString(), s_tabBarPositions);
    m_autoHideTabBar = m_settings.value(u"Appearance/AutoHideTabBar"_s, false).toBool();
    m_tabExpand = m_settings.value(u"Appearance/TabExpand"_s, true).toBool();
    m_tabShowShortcuts = m_settings.value(u"Appearance/TabShowShortcuts"_s, true).toBool();

    m_cursorStyle = validated(m_settings.value(u"Terminal/CursorStyle"_s).toString(), s_cursorStyles);
    m_cursorBlinking = m_settings.value(u"Terminal/CursorBlinking"_s, false).toBool();
    m_copyOnSelect = m_settings.value(u"Behavior/CopyOnSelect"_s, false).toBool();
    m_confirmMultilinePaste = m_settings.value(u"Behavior/ConfirmMultilinePaste"_s, true).toBool();
    m_requireCtrlForLinks = m_settings.value(u"Behavior/RequireCtrlForLinks"_s, true).toBool();
    m_confirmCloseRunning = m_settings.value(u"Behavior/ConfirmCloseRunning"_s, true).toBool();
}

void DropDownController::saveSettings()
{
    m_settings.setValue(u"Window/KeepOpen"_s, m_keepOpen);
    m_settings.setValue(u"Window/WidthPercent"_s, m_widthPercent);
    m_settings.setValue(u"Window/HeightPercent"_s, m_heightPercent);
    m_settings.setValue(u"Window/Maximized"_s, m_maximized);
    m_settings.setValue(u"Window/FollowActiveScreen"_s, m_followActiveScreen);
    m_settings.setValue(u"Window/AnimationStyle"_s, m_animationStyle);
    m_settings.setValue(u"Window/ScreenEdge"_s, m_screenEdge);
    m_settings.setValue(u"Window/AvoidPanels"_s, m_avoidPanels);
    m_settings.setValue(u"Window/GlobalMenu"_s, m_globalMenu);
    m_settings.setValue(u"Behavior/HideOnEscape"_s, m_hideOnEscape);
    m_settings.setValue(u"Behavior/RestoreSession"_s, m_restoreSession);

    m_settings.setValue(u"Appearance/ColorScheme"_s, m_colorScheme);
    m_settings.setValue(u"Appearance/BackgroundOpacity"_s, m_backgroundOpacity);
    m_settings.setValue(u"Appearance/BackgroundBlur"_s, m_backgroundBlur);
    m_settings.setValue(u"Appearance/TransparentBackground"_s, m_transparentBackground);
    m_settings.setValue(u"Appearance/FontFamily"_s, m_fontFamily);
    m_settings.setValue(u"Appearance/FontPointSize"_s, m_fontPointSize);
    m_settings.setValue(u"Appearance/BoldFontEnabled"_s, m_boldFontEnabled);
    m_settings.setValue(u"Appearance/BoldIsBright"_s, m_boldIsBright);
    m_settings.setValue(u"Appearance/ShowScrollBar"_s, m_showScrollBar);
    m_settings.setValue(u"Appearance/TabBarPosition"_s, m_tabBarPosition);
    m_settings.setValue(u"Appearance/AutoHideTabBar"_s, m_autoHideTabBar);
    m_settings.setValue(u"Appearance/TabExpand"_s, m_tabExpand);
    m_settings.setValue(u"Appearance/TabShowShortcuts"_s, m_tabShowShortcuts);

    m_settings.setValue(u"Terminal/CursorStyle"_s, m_cursorStyle);
    m_settings.setValue(u"Terminal/CursorBlinking"_s, m_cursorBlinking);
    m_settings.setValue(u"Behavior/CopyOnSelect"_s, m_copyOnSelect);
    m_settings.setValue(u"Behavior/ConfirmMultilinePaste"_s, m_confirmMultilinePaste);
    m_settings.setValue(u"Behavior/RequireCtrlForLinks"_s, m_requireCtrlForLinks);
    m_settings.setValue(u"Behavior/ConfirmCloseRunning"_s, m_confirmCloseRunning);
    m_settings.sync();
}

void DropDownController::scheduleSave()
{
    m_saveTimer.start();
}

void DropDownController::changed()
{
    scheduleSave();
    Q_EMIT settingsChanged();
}

void DropDownController::attachWindow(QQuickWindow *window)
{
    m_window = window;
    if (!m_window) {
        return;
    }

    m_window->setColor(Qt::transparent);

    if (KWindowSystem::isPlatformWayland()) {
        if (m_globalMenuActive) {
            // Fenêtre d'application normale : seul type que le menu global de Plasma
            // prend en charge. Le script KWin la place et la garde au premier plan.
            if (m_workArea) {
                m_workArea->setManagedWindow([this]() {
                    return m_targetGeometry;
                });
            }
        } else {
            setupWaylandLayerShell();
        }
    } else if (m_globalMenuActive) {
        // Sans Qt::Tool : la fenêtre doit figurer dans la barre des tâches pour que
        // le menu global l'affiche.
        m_window->setFlags(Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint);
        const WId id = m_window->winId();
        KX11Extras::setOnAllDesktops(id, true);
        KX11Extras::setState(id, NET::SkipPager | NET::SkipSwitcher);
    } else {
        m_window->setFlags(Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::Tool);
    }

    connect(m_window, &QWindow::screenChanged, this, [this](QScreen *screen) {
        trackScreen(screen);
        updateGeometry();
    });
    trackScreen(m_window->screen());

    updateGeometry();
    updateBlur();

    connect(m_window, &QWindow::activeChanged, this, [this]() {
        if (m_window && !m_window->isActive() && m_open && !m_keepOpen) {
            hideWindow();
            m_sinceAutoHide.start();
        }
    });
}

void DropDownController::trackScreen(QScreen *screen)
{
    if (m_trackedScreen == screen) {
        return;
    }
    disconnect(m_screenGeometryConnection);
    m_trackedScreen = screen;
    if (screen) {
        // Changement de résolution, de panneau ou de mise à l'échelle.
        m_screenGeometryConnection = connect(screen, &QScreen::availableGeometryChanged, this, &DropDownController::updateGeometry);
    }
}

QScreen *DropDownController::activeScreen() const
{
    if (KWindowSystem::isPlatformWayland()) {
        // Wayland ne donne pas la position globale du pointeur : on demande à
        // KWin l'écran actif (celui du pointeur ou de la fenêtre active).
        QDBusMessage message =
            QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"activeOutputName"_s);
        const QDBusReply<QString> reply = QDBusConnection::sessionBus().call(message, QDBus::Block, ActiveOutputTimeoutMs);
        if (reply.isValid()) {
            const QList<QScreen *> screens = QGuiApplication::screens();
            for (QScreen *screen : screens) {
                if (screen->name() == reply.value()) {
                    return screen;
                }
            }
        }
        return nullptr;
    }
    return QGuiApplication::screenAt(QCursor::pos());
}

void DropDownController::moveToScreen(QScreen *screen)
{
    if (!m_window || !screen || screen == m_window->screen()) {
        return;
    }
    // Appelé fenêtre masquée : la surface layer-shell est recréée sur le bon écran.
    // Attention : LayerShellQt::Window::get() crée l'objet layer-shell s'il
    // n'existe pas ; en mode menu global, la fenêtre doit rester normale.
    if (KWindowSystem::isPlatformWayland() && !m_globalMenuActive) {
        if (auto *ls = LayerShellQt::Window::get(m_window)) {
            ls->setScreen(screen);
        }
    }
    m_window->setScreen(screen);
}

void DropDownController::setupWaylandLayerShell()
{
    if (auto *ls = LayerShellQt::Window::get(m_window)) {
        ls->setLayer(LayerShellQt::Window::LayerTop);
        ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
        ls->setScope(u"kwidrop"_s);
        // Ancrage, marges et zone d'exclusion : voir updateGeometry().
    }
}

void DropDownController::setupGlobalShortcut()
{
    m_toggleAction = new QAction(QIcon::fromTheme(u"go-down"_s), i18nc("@action", "Open/Retract KwiDrop"), this);
    m_toggleAction->setObjectName(u"toggle-window-state"_s);

    // setShortcut() en mode Autoloading conserve un raccourci personnalisé
    // par l'utilisateur dans les Paramètres système.
    KGlobalAccel::self()->setDefaultShortcut(m_toggleAction, {QKeySequence(Qt::Key_F12)});
    KGlobalAccel::self()->setShortcut(m_toggleAction, {QKeySequence(Qt::Key_F12)}, KGlobalAccel::Autoloading);

    connect(m_toggleAction, &QAction::triggered, this, &DropDownController::toggle);
}

void DropDownController::setupTrayIcon()
{
    m_tray = new KStatusNotifierItem(this);
    m_tray->setCategory(KStatusNotifierItem::ApplicationStatus);
    m_tray->setStatus(KStatusNotifierItem::Active);
    m_tray->setIconByName(u"org.kde.kwi"_s);
    m_tray->setToolTipIconByName(u"org.kde.kwi"_s);
    m_tray->setToolTipTitle(u"KwiDrop"_s);
    m_tray->setToolTipSubTitle(i18nc("@info:tooltip", "Drop-down terminal powered by Kwi"));
    m_tray->setStandardActionsEnabled(false);

    // KStatusNotifierItem prend possession du menu.
    auto *menu = new QMenu();
    menu->addAction(m_toggleAction);
    auto *prefsAction = menu->addAction(QIcon::fromTheme(u"configure"_s), i18nc("@action:inmenu", "Preferences…"));
    connect(prefsAction, &QAction::triggered, this, [this]() {
        if (!m_open) {
            showWindow();
        }
        Q_EMIT settingsRequested();
    });
    menu->addSeparator();
    auto *quitAction = menu->addAction(QIcon::fromTheme(u"application-exit"_s), i18nc("@action:inmenu", "Quit"));
    connect(quitAction, &QAction::triggered, this, &DropDownController::requestQuit);

    m_tray->setContextMenu(menu);
    connect(m_tray, &KStatusNotifierItem::activateRequested, this, &DropDownController::toggle);
}

void DropDownController::updateGeometry()
{
    if (!m_window) {
        return;
    }
    QScreen *screen = m_window->screen();
    if (!screen) {
        screen = QGuiApplication::primaryScreen();
    }
    if (!screen) {
        return;
    }

    // « reference » : zone par rapport à laquelle le compositeur applique les
    // marges layer-shell. KWin la réduit déjà des espaces réservés par les panneaux
    // quand la zone d'exclusion vaut 0 ; avec -1, c'est l'écran entier.
    const std::optional<WorkAreaTracker::Output> kwin = m_workArea ? m_workArea->output(screen->name()) : std::nullopt;
    QRect usable;
    std::optional<QRect> reference;
    if (!m_avoidPanels) {
        usable = screen->geometry();
        reference = usable;
    } else if (kwin) {
        usable = kwin->usableArea;
        reference = kwin->maximizeArea;
    } else {
        // Sans KWin : sous X11 availableGeometry() tient compte des panneaux ;
        // sous Wayland c'est l'écran entier et le compositeur se charge du reste.
        usable = screen->availableGeometry();
    }

    const bool island = m_animationStyle == u"island"_s;
    const bool horizontalEdge = m_screenEdge == u"top"_s || m_screenEdge == u"bottom"_s;
    const int gap = island ? IslandGap : 0;
    // L'île garde aussi un écart sur les côtés, pour ne pas coller aux bords voisins.
    const int maxW = usable.width() - (horizontalEdge ? (island ? 2 * gap : 0) : gap);
    const int maxH = usable.height() - (horizontalEdge ? gap : (island ? 2 * gap : 0));
    m_usableSize = usable.size();
    const int w = m_maximized ? maxW : std::min(maxW, std::max(400, int(std::lround(usable.width() * m_widthPercent / 100.0))));
    const int h = m_maximized ? maxH : std::min(maxH, std::max(240, int(std::lround(usable.height() * m_heightPercent / 100.0))));

    const int centerX = usable.x() + (usable.width() - w) / 2;
    const int centerY = usable.y() + (usable.height() - h) / 2;
    QRect target;
    if (m_screenEdge == u"bottom"_s) {
        target = QRect(centerX, usable.y() + usable.height() - gap - h, w, h);
    } else if (m_screenEdge == u"left"_s) {
        target = QRect(usable.x() + gap, centerY, w, h);
    } else if (m_screenEdge == u"right"_s) {
        target = QRect(usable.x() + usable.width() - gap - w, centerY, w, h);
    } else {
        target = QRect(centerX, usable.y() + gap, w, h);
    }

    m_window->resize(w, h);

    if (!KWindowSystem::isPlatformWayland()) {
        m_window->setPosition(target.topLeft());
        return;
    }

    if (m_globalMenuActive) {
        // Une fenêtre normale ne peut pas se placer elle-même sous Wayland :
        // c'est le script KWin qui applique m_targetGeometry.
        const bool moved = target != m_targetGeometry;
        m_targetGeometry = target;
        if (moved && m_workArea && m_window->isVisible()) {
            m_workArea->reapplyPlacement();
        }
        return;
    }

    auto *ls = LayerShellQt::Window::get(m_window);
    if (!ls) {
        return;
    }
    using LS = LayerShellQt::Window;
    ls->setExclusiveZone(m_avoidPanels ? 0 : -1);

    const LS::Anchor edgeAnchor = m_screenEdge == u"bottom"_s ? LS::AnchorBottom
        : m_screenEdge == u"left"_s                         ? LS::AnchorLeft
        : m_screenEdge == u"right"_s                        ? LS::AnchorRight
                                                            : LS::AnchorTop;
    if (!reference) {
        // Position exacte inconnue : on s'ancre au bord et le compositeur centre.
        ls->setAnchors(LS::Anchors(edgeAnchor));
        QMargins margins;
        switch (edgeAnchor) {
        case LS::AnchorBottom:
            margins.setBottom(gap);
            break;
        case LS::AnchorLeft:
            margins.setLeft(gap);
            break;
        case LS::AnchorRight:
            margins.setRight(gap);
            break;
        default:
            margins.setTop(gap);
            break;
        }
        ls->setMargins(margins);
        return;
    }

    // Ancrage au bord choisi et à un bord perpendiculaire : la position est alors
    // entièrement donnée par les marges, ce qui permet de centrer dans la zone
    // utilisable (et non dans l'écran entier).
    const QRect &ref = *reference;
    const int leftMargin = std::max(0, target.x() - ref.x());
    const int topMargin = std::max(0, target.y() - ref.y());
    const int rightMargin = std::max(0, (ref.x() + ref.width()) - (target.x() + target.width()));
    const int bottomMargin = std::max(0, (ref.y() + ref.height()) - (target.y() + target.height()));
    if (horizontalEdge) {
        ls->setAnchors(LS::Anchors(edgeAnchor | LS::AnchorLeft));
        ls->setMargins(QMargins(leftMargin, edgeAnchor == LS::AnchorTop ? topMargin : 0, 0, edgeAnchor == LS::AnchorBottom ? bottomMargin : 0));
    } else {
        ls->setAnchors(LS::Anchors(edgeAnchor | LS::AnchorTop));
        ls->setMargins(QMargins(edgeAnchor == LS::AnchorLeft ? leftMargin : 0, topMargin, edgeAnchor == LS::AnchorRight ? rightMargin : 0, 0));
    }
}

void DropDownController::updateBlur()
{
    if (!m_window) {
        return;
    }
    if (!m_backgroundBlur || effectiveBackgroundOpacity() >= 1.0) {
        KWindowEffects::enableBlurBehind(m_window, false);
        return;
    }
    // Flou limité à la partie visible (carte arrondie de l'île, ou carte qui
    // glisse) : sinon un rectangle flou apparaîtrait autour pendant l'animation.
    const QRectF bounds(QPointF(0, 0), QSizeF(m_window->size()));
    // Une forme vide signifie « rien de visible » (pendant une animation, par exemple).
    const QRectF rect = m_visibleRect ? m_visibleRect->intersected(bounds) : bounds;
    if (rect.isEmpty()) {
        KWindowEffects::enableBlurBehind(m_window, false);
        return;
    }
    QRegion region;
    if (m_visibleRect && m_visibleRadius > 0) {
        QPainterPath path;
        path.addRoundedRect(*m_visibleRect, m_visibleRadius, m_visibleRadius);
        region = QRegion(path.toFillPolygon().toPolygon()).intersected(bounds.toAlignedRect());
    } else {
        region = QRegion(rect.toAlignedRect());
    }
    KWindowEffects::enableBlurBehind(m_window, true, region);
}

void DropDownController::setVisibleShape(const QRectF &rect, qreal radius)
{
    if (m_visibleRect && *m_visibleRect == rect && qFuzzyCompare(m_visibleRadius + 1, radius + 1)) {
        return;
    }
    m_visibleRect = rect;
    m_visibleRadius = std::max<qreal>(0, radius);
    updateBlur();
}

void DropDownController::reloadColorSchemes()
{
    struct Scheme {
        QString label;
        QString value;
    };
    QList<Scheme> found;
    QSet<QString> seen;

    // Les préfixes correspondent à ce que résout la bibliothèque kwi-terminal :
    //  - « user: »    → <XDG_DATA>/kwi/color-schemes/user/ (thèmes créés ou importés dans Kwi)
    //  - « konsole: » → <XDG_DATA>/kwi/color-schemes/stock/ et <XDG_DATA>/konsole/
    // locateAll() renvoie d'abord les dossiers de l'utilisateur, qui priment.
    auto scan = [&](const QString &relativeDir, const QString &prefix, const QString &labelSuffix) {
        const QStringList dirs = QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, relativeDir, QStandardPaths::LocateDirectory);
        for (const QString &dirPath : dirs) {
            const QDir dir(dirPath);
            const QStringList files = dir.entryList({u"*.colorscheme"_s}, QDir::Files | QDir::Readable, QDir::Name);
            for (const QString &file : files) {
                const QString value = prefix + file;
                if (seen.contains(value)) {
                    continue;
                }
                seen.insert(value);

                const KConfig config(dir.filePath(file), KConfig::SimpleConfig);
                QString label = config.group(u"General"_s).readEntry("Description", QString()).trimmed();
                if (label.isEmpty()) {
                    label = file.chopped(u".colorscheme"_s.size());
                }
                found.append({label + labelSuffix, value});
            }
        }
    };

    scan(u"kwi/color-schemes/user"_s, u"user:"_s, i18nc("@item:inlistbox suffix for color schemes created in Kwi", " (custom)"));
    scan(u"kwi/color-schemes/stock"_s, u"konsole:"_s, QString());
    scan(u"konsole"_s, u"konsole:"_s, QString());

    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    collator.setNumericMode(true);
    std::sort(found.begin(), found.end(), [&collator](const Scheme &a, const Scheme &b) {
        return collator.compare(a.label, b.label) < 0;
    });

    QVariantList schemes;
    schemes.reserve(found.size() + 2);
    schemes.append(QVariantMap{{u"label"_s, i18nc("@item:inlistbox color scheme", "System")}, {u"value"_s, u"system"_s}});
    for (const Scheme &scheme : std::as_const(found)) {
        schemes.append(QVariantMap{{u"label"_s, scheme.label}, {u"value"_s, scheme.value}});
    }
    // Garder visible un thème configuré mais introuvable plutôt que d'afficher
    // « Système » à tort.
    if (m_colorScheme != u"system"_s && !seen.contains(m_colorScheme)) {
        schemes.append(QVariantMap{{u"label"_s, i18nc("@item:inlistbox %1 is a color scheme id", "%1 (not found)", m_colorScheme)}, {u"value"_s, m_colorScheme}});
    }

    if (schemes != m_colorSchemes) {
        m_colorSchemes = schemes;
        Q_EMIT availableColorSchemesChanged();
    }
}

QStringList DropDownController::monospaceFontFamilies() const
{
    QStringList families;
    const QStringList all = QFontDatabase::families();
    for (const QString &family : all) {
        if (QFontDatabase::isFixedPitch(family) && !QFontDatabase::isPrivateFamily(family)) {
            families.append(family);
        }
    }
    families.removeDuplicates();
    return families;
}

void DropDownController::setKeepOpen(bool keep)
{
    if (assign(m_keepOpen, keep)) {
        changed();
    }
}

void DropDownController::setWidthPercent(double percent)
{
    if (assign(m_widthPercent, std::clamp(percent, MinWidthPercent, 100.0))) {
        updateGeometry();
        changed();
    }
}

void DropDownController::setHeightPercent(double percent)
{
    if (assign(m_heightPercent, std::clamp(percent, MinHeightPercent, 100.0))) {
        updateGeometry();
        changed();
    }
}

void DropDownController::setMaximized(bool maximized)
{
    if (assign(m_maximized, maximized)) {
        updateGeometry();
        changed();
    }
}

void DropDownController::setHideOnEscape(bool hide)
{
    if (assign(m_hideOnEscape, hide)) {
        changed();
    }
}

void DropDownController::setRestoreSession(bool restore)
{
    if (assign(m_restoreSession, restore)) {
        changed();
    }
}

void DropDownController::setTransparentBackground(bool transparent)
{
    if (assign(m_transparentBackground, transparent)) {
        updateBlur();
        changed();
    }
}

void DropDownController::setTabExpand(bool expand)
{
    if (assign(m_tabExpand, expand)) {
        changed();
    }
}

void DropDownController::setTabShowShortcuts(bool show)
{
    if (assign(m_tabShowShortcuts, show)) {
        changed();
    }
}

void DropDownController::setDepthPixels(qreal pixels)
{
    const bool horizontalEdge = m_screenEdge == u"top"_s || m_screenEdge == u"bottom"_s;
    const int full = horizontalEdge ? m_usableSize.height() : m_usableSize.width();
    if (full <= 0) {
        return;
    }
    // Redimensionner une fenêtre maximisée la « démaximise », comme ailleurs.
    if (m_maximized) {
        if (horizontalEdge) {
            m_widthPercent = 100;
        } else {
            m_heightPercent = 100;
        }
        m_maximized = false;
    }
    const double percent = pixels * 100.0 / full;
    if (horizontalEdge) {
        setHeightPercent(percent);
    } else {
        setWidthPercent(percent);
    }
    // Les setters ne signalent rien si la valeur n'a pas bougé.
    updateGeometry();
    changed();
}

void DropDownController::adjustDepth(double deltaPercent)
{
    const bool horizontalEdge = m_screenEdge == u"top"_s || m_screenEdge == u"bottom"_s;
    if (m_maximized) {
        // On repart de la taille maximisée.
        m_maximized = false;
        m_widthPercent = 100;
        m_heightPercent = 100;
    }
    if (horizontalEdge) {
        setHeightPercent(m_heightPercent + deltaPercent);
    } else {
        setWidthPercent(m_widthPercent + deltaPercent);
    }
    updateGeometry();
    changed();
}

bool DropDownController::isDirectory(const QString &path) const
{
    return !path.isEmpty() && QFileInfo(path).isDir();
}

QString DropDownController::sessionFilePath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + u"/kwidrop/session.json"_s;
}

QString DropDownController::loadSession() const
{
    QFile file(sessionFilePath());
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(file.readAll());
}

void DropDownController::saveSession(const QString &json)
{
    // Appelé régulièrement par le QML : on n'écrit que ce qui a changé.
    if (json == m_lastSessionJson) {
        return;
    }
    const QString path = sessionFilePath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly) && file.write(json.toUtf8()) >= 0 && file.commit()) {
        m_lastSessionJson = json;
    }
}

void DropDownController::setFollowActiveScreen(bool follow)
{
    if (assign(m_followActiveScreen, follow)) {
        changed();
    }
}

void DropDownController::setAnimationStyle(const QString &style)
{
    if (assign(m_animationStyle, validated(style, s_animationStyles))) {
        updateGeometry();
        changed();
    }
}

void DropDownController::setScreenEdge(const QString &edge)
{
    if (assign(m_screenEdge, validated(edge, s_screenEdges))) {
        updateGeometry();
        changed();
    }
}

void DropDownController::setAvoidPanels(bool avoid)
{
    if (assign(m_avoidPanels, avoid)) {
        updateGeometry();
        changed();
    }
}

void DropDownController::setGlobalMenu(bool enabled)
{
    if (assign(m_globalMenu, enabled)) {
        changed();
    }
}

void DropDownController::setColorScheme(const QString &scheme)
{
    if (assign(m_colorScheme, scheme.isEmpty() ? u"system"_s : scheme)) {
        changed();
    }
}

void DropDownController::setBackgroundOpacity(double opacity)
{
    if (assign(m_backgroundOpacity, std::clamp(opacity, MinBackgroundOpacity, 1.0))) {
        updateBlur();
        changed();
    }
}

void DropDownController::setBackgroundBlur(bool blur)
{
    if (assign(m_backgroundBlur, blur)) {
        updateBlur();
        changed();
    }
}

void DropDownController::setFontFamily(const QString &family)
{
    if (assign(m_fontFamily, family.trimmed())) {
        changed();
    }
}

void DropDownController::setFontPointSize(double size)
{
    if (assign(m_fontPointSize, clampFontSize(size))) {
        changed();
    }
}

void DropDownController::setBoldFontEnabled(bool enabled)
{
    if (assign(m_boldFontEnabled, enabled)) {
        changed();
    }
}

void DropDownController::setBoldIsBright(bool bright)
{
    if (assign(m_boldIsBright, bright)) {
        changed();
    }
}

void DropDownController::setShowScrollBar(bool show)
{
    if (assign(m_showScrollBar, show)) {
        changed();
    }
}

void DropDownController::setTabBarPosition(const QString &pos)
{
    if (assign(m_tabBarPosition, validated(pos, s_tabBarPositions))) {
        changed();
    }
}

void DropDownController::setAutoHideTabBar(bool hide)
{
    if (assign(m_autoHideTabBar, hide)) {
        changed();
    }
}

void DropDownController::setCursorStyle(const QString &style)
{
    if (assign(m_cursorStyle, validated(style, s_cursorStyles))) {
        changed();
    }
}

void DropDownController::setCursorBlinking(bool blinking)
{
    if (assign(m_cursorBlinking, blinking)) {
        changed();
    }
}

void DropDownController::setCopyOnSelect(bool copy)
{
    if (assign(m_copyOnSelect, copy)) {
        changed();
    }
}

void DropDownController::setConfirmMultilinePaste(bool confirm)
{
    if (assign(m_confirmMultilinePaste, confirm)) {
        changed();
    }
}

void DropDownController::setRequireCtrlForLinks(bool require)
{
    if (assign(m_requireCtrlForLinks, require)) {
        changed();
    }
}

void DropDownController::setConfirmCloseRunning(bool confirm)
{
    if (assign(m_confirmCloseRunning, confirm)) {
        changed();
    }
}

QString DropDownController::homeDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
}

void DropDownController::toggle()
{
    if (m_open) {
        hideWindow();
        return;
    }
    if (m_sinceAutoHide.isValid() && m_sinceAutoHide.elapsed() < ReopenGuardMs) {
        // Ce clic est celui qui vient de retirer le focus : il doit fermer, pas rouvrir.
        m_sinceAutoHide.invalidate();
        return;
    }
    showWindow();
}

void DropDownController::showWindow()
{
    if (!m_window) {
        return;
    }
    const bool wasOpen = m_open;
    m_hideFallbackTimer.stop();

    // Pas de changement d'écran pendant une animation de fermeture en cours.
    if (!wasOpen && !m_window->isVisible() && m_followActiveScreen && QGuiApplication::screens().size() > 1) {
        moveToScreen(activeScreen());
    }
    updateGeometry();
    m_window->show();
    m_window->raise();
    m_window->requestActivate();
    updateBlur();

    if (!wasOpen) {
        m_open = true;
        Q_EMIT openChanged();
        Q_EMIT windowShown();
    }
}

void DropDownController::hideWindow()
{
    if (!m_window || !m_open) {
        return;
    }
    m_open = false;
    Q_EMIT openChanged();
    if (!m_window->isVisible()) {
        return;
    }
    m_hideFallbackTimer.start();
    Q_EMIT hideRequested();
}

void DropDownController::finishHide()
{
    m_hideFallbackTimer.stop();
    // Rouverte entre-temps : l'animation d'ouverture a pris le relais.
    if (!m_window || m_open) {
        return;
    }
    m_window->hide();
}

void DropDownController::openUrl(const QUrl &url)
{
    if (url.isValid()) {
        QDesktopServices::openUrl(url);
    }
}

void DropDownController::requestQuit()
{
    Q_EMIT quitRequested();
}

void DropDownController::quit()
{
    QCoreApplication::quit();
}
