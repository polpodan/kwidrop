#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QRectF>
#include <QSize>
#include <QQuickWindow>
#include <QSettings>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <optional>

class QAction;
class QJSEngine;
class QQmlEngine;
class QScreen;
class KStatusNotifierItem;
class WorkAreaTracker;

class DropDownController : public QObject
{
    Q_OBJECT
    // Exposé au QML sous le nom de singleton « DropDown ». L'instance unique est
    // créée par main() avant le moteur QML ; create() la renvoie.
    QML_NAMED_ELEMENT(DropDown)
    QML_SINGLETON
    Q_PROPERTY(bool open READ isOpen NOTIFY openChanged)
    Q_PROPERTY(bool keepOpen READ keepOpen WRITE setKeepOpen NOTIFY settingsChanged)
    Q_PROPERTY(double widthPercent READ widthPercent WRITE setWidthPercent NOTIFY settingsChanged)
    Q_PROPERTY(double heightPercent READ heightPercent WRITE setHeightPercent NOTIFY settingsChanged)
    /// Occupe toute la zone disponible, sans toucher aux pourcentages.
    Q_PROPERTY(bool maximized READ maximized WRITE setMaximized NOTIFY settingsChanged)
    Q_PROPERTY(bool followActiveScreen READ followActiveScreen WRITE setFollowActiveScreen NOTIFY settingsChanged)
    /// « slide » (déroulant façon Yakuake) ou « island » (île dynamique).
    Q_PROPERTY(QString animationStyle READ animationStyle WRITE setAnimationStyle NOTIFY settingsChanged)
    /// Bord de l'écran d'où apparaît la fenêtre : « top », « bottom », « left » ou « right ».
    Q_PROPERTY(QString screenEdge READ screenEdge WRITE setScreenEdge NOTIFY settingsChanged)
    /// Ne pas recouvrir les panneaux et docks.
    Q_PROPERTY(bool avoidPanels READ avoidPanels WRITE setAvoidPanels NOTIFY settingsChanged)
    /// Réglage enregistré : fenêtre d'application normale, avec son menu dans le menu global.
    Q_PROPERTY(bool globalMenu READ globalMenu WRITE setGlobalMenu NOTIFY settingsChanged)
    /// Mode réellement en vigueur : le type de fenêtre se choisit au démarrage.
    Q_PROPERTY(bool globalMenuActive READ globalMenuActive CONSTANT)
    Q_PROPERTY(QString homeDir READ homeDir CONSTANT)
    /// Échap rétracte la fenêtre (désactivé par défaut : Échap sert dans le terminal).
    Q_PROPERTY(bool hideOnEscape READ hideOnEscape WRITE setHideOnEscape NOTIFY settingsChanged)
    /// Rouvrir les onglets (dossiers, titres, disposition) de la session précédente.
    Q_PROPERTY(bool restoreSession READ restoreSession WRITE setRestoreSession NOTIFY settingsChanged)

    // Kwi appearance & behavior settings
    Q_PROPERTY(QString colorScheme READ colorScheme WRITE setColorScheme NOTIFY settingsChanged)
    Q_PROPERTY(double backgroundOpacity READ backgroundOpacity WRITE setBackgroundOpacity NOTIFY settingsChanged)
    /// Bascule rapide : sans transparence, le fond est opaque quelle que soit l'opacité réglée.
    Q_PROPERTY(bool transparentBackground READ transparentBackground WRITE setTransparentBackground NOTIFY settingsChanged)
    /// Opacité réellement appliquée (1 si la transparence est coupée).
    Q_PROPERTY(double effectiveBackgroundOpacity READ effectiveBackgroundOpacity NOTIFY settingsChanged)
    Q_PROPERTY(bool backgroundBlur READ backgroundBlur WRITE setBackgroundBlur NOTIFY settingsChanged)
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY settingsChanged)
    Q_PROPERTY(double fontPointSize READ fontPointSize WRITE setFontPointSize NOTIFY settingsChanged)
    Q_PROPERTY(bool boldFontEnabled READ boldFontEnabled WRITE setBoldFontEnabled NOTIFY settingsChanged)
    Q_PROPERTY(bool boldIsBright READ boldIsBright WRITE setBoldIsBright NOTIFY settingsChanged)
    Q_PROPERTY(bool showScrollBar READ showScrollBar WRITE setShowScrollBar NOTIFY settingsChanged)
    Q_PROPERTY(QString tabBarPosition READ tabBarPosition WRITE setTabBarPosition NOTIFY settingsChanged)
    Q_PROPERTY(bool autoHideTabBar READ autoHideTabBar WRITE setAutoHideTabBar NOTIFY settingsChanged)
    /// Les onglets se partagent toute la largeur de la barre.
    Q_PROPERTY(bool tabExpand READ tabExpand WRITE setTabExpand NOTIFY settingsChanged)
    /// Afficher le raccourci Alt+N dans les onglets.
    Q_PROPERTY(bool tabShowShortcuts READ tabShowShortcuts WRITE setTabShowShortcuts NOTIFY settingsChanged)
    Q_PROPERTY(QString cursorStyle READ cursorStyle WRITE setCursorStyle NOTIFY settingsChanged)
    Q_PROPERTY(bool cursorBlinking READ cursorBlinking WRITE setCursorBlinking NOTIFY settingsChanged)
    Q_PROPERTY(bool copyOnSelect READ copyOnSelect WRITE setCopyOnSelect NOTIFY settingsChanged)
    Q_PROPERTY(bool confirmMultilinePaste READ confirmMultilinePaste WRITE setConfirmMultilinePaste NOTIFY settingsChanged)
    Q_PROPERTY(bool requireCtrlForLinks READ requireCtrlForLinks WRITE setRequireCtrlForLinks NOTIFY settingsChanged)
    Q_PROPERTY(bool confirmCloseRunning READ confirmCloseRunning WRITE setConfirmCloseRunning NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList availableColorSchemes READ availableColorSchemes NOTIFY availableColorSchemesChanged)
    Q_PROPERTY(QStringList monospaceFontFamilies READ monospaceFontFamilies CONSTANT)

public:
    // Bornes partagées entre le chargement, les setters et l'interface.
    static constexpr double MinWidthPercent = 30;
    static constexpr double MinHeightPercent = 20;
    static constexpr double MinBackgroundOpacity = 0.2;
    static constexpr double MinFontPointSize = 6.0;
    static constexpr double MaxFontPointSize = 48.0;
    /// Écart entre l'île dynamique et le bord (ou le panneau), en pixels logiques.
    static constexpr int IslandGap = 8;

    // Pas d'argument par défaut : un type constructible par défaut ferait
    // ignorer create() par Qt, qui instancierait alors un second contrôleur.
    explicit DropDownController(QObject *parent);
    ~DropDownController() override;

    static DropDownController *create(QQmlEngine *qmlEngine, QJSEngine *jsEngine);

    void attachWindow(QQuickWindow *window);

    bool isOpen() const { return m_open; }
    bool keepOpen() const { return m_keepOpen; }
    void setKeepOpen(bool keep);

    double widthPercent() const { return m_widthPercent; }
    void setWidthPercent(double percent);

    double heightPercent() const { return m_heightPercent; }
    void setHeightPercent(double percent);

    bool maximized() const { return m_maximized; }
    void setMaximized(bool maximized);

    bool hideOnEscape() const { return m_hideOnEscape; }
    void setHideOnEscape(bool hide);

    bool restoreSession() const { return m_restoreSession; }
    void setRestoreSession(bool restore);

    bool transparentBackground() const { return m_transparentBackground; }
    void setTransparentBackground(bool transparent);
    double effectiveBackgroundOpacity() const { return m_transparentBackground ? m_backgroundOpacity : 1.0; }

    bool tabExpand() const { return m_tabExpand; }
    void setTabExpand(bool expand);

    bool tabShowShortcuts() const { return m_tabShowShortcuts; }
    void setTabShowShortcuts(bool show);

    bool followActiveScreen() const { return m_followActiveScreen; }
    void setFollowActiveScreen(bool follow);

    QString animationStyle() const { return m_animationStyle; }
    void setAnimationStyle(const QString &style);

    QString screenEdge() const { return m_screenEdge; }
    void setScreenEdge(const QString &edge);

    bool avoidPanels() const { return m_avoidPanels; }
    void setAvoidPanels(bool avoid);

    bool globalMenu() const { return m_globalMenu; }
    void setGlobalMenu(bool enabled);
    bool globalMenuActive() const { return m_globalMenuActive; }

    QString colorScheme() const { return m_colorScheme; }
    void setColorScheme(const QString &scheme);

    double backgroundOpacity() const { return m_backgroundOpacity; }
    void setBackgroundOpacity(double opacity);

    bool backgroundBlur() const { return m_backgroundBlur; }
    void setBackgroundBlur(bool blur);

    QString fontFamily() const { return m_fontFamily; }
    void setFontFamily(const QString &family);

    double fontPointSize() const { return m_fontPointSize; }
    void setFontPointSize(double size);

    bool boldFontEnabled() const { return m_boldFontEnabled; }
    void setBoldFontEnabled(bool enabled);

    bool boldIsBright() const { return m_boldIsBright; }
    void setBoldIsBright(bool bright);

    bool showScrollBar() const { return m_showScrollBar; }
    void setShowScrollBar(bool show);

    QString tabBarPosition() const { return m_tabBarPosition; }
    void setTabBarPosition(const QString &pos);

    bool autoHideTabBar() const { return m_autoHideTabBar; }
    void setAutoHideTabBar(bool hide);

    QString cursorStyle() const { return m_cursorStyle; }
    void setCursorStyle(const QString &style);

    bool cursorBlinking() const { return m_cursorBlinking; }
    void setCursorBlinking(bool blinking);

    bool copyOnSelect() const { return m_copyOnSelect; }
    void setCopyOnSelect(bool copy);

    bool confirmMultilinePaste() const { return m_confirmMultilinePaste; }
    void setConfirmMultilinePaste(bool confirm);

    bool requireCtrlForLinks() const { return m_requireCtrlForLinks; }
    void setRequireCtrlForLinks(bool require);

    bool confirmCloseRunning() const { return m_confirmCloseRunning; }
    void setConfirmCloseRunning(bool confirm);

    QVariantList availableColorSchemes() const { return m_colorSchemes; }
    QStringList monospaceFontFamilies() const;
    QString homeDir() const;

    Q_INVOKABLE void toggle();
    Q_INVOKABLE void showWindow();
    /// Lance l'animation de fermeture ; le QML appelle finishHide() à la fin.
    Q_INVOKABLE void hideWindow();
    Q_INVOKABLE void finishHide();
    /// Partie visible de la fenêtre (coordonnées de la fenêtre), pour le flou d'arrière-plan.
    Q_INVOKABLE void setVisibleShape(const QRectF &rect, qreal radius);
    Q_INVOKABLE void openUrl(const QUrl &url);
    /// Demande de fermeture : le QML confirme si des processus tournent, puis appelle quit().
    Q_INVOKABLE void requestQuit();
    Q_INVOKABLE void quit();
    Q_INVOKABLE void reloadColorSchemes();

    /// Redimensionnement à la souris : nouvelle profondeur (perpendiculaire au
    /// bord d'ancrage) en pixels logiques, convertie en pourcentage.
    Q_INVOKABLE void setDepthPixels(qreal pixels);
    /// Agrandit (delta > 0) ou réduit la profondeur, en points de pourcentage.
    Q_INVOKABLE void adjustDepth(double deltaPercent);

    /// Session (onglets, disposition) au format JSON, vide si aucune.
    Q_INVOKABLE QString loadSession() const;
    Q_INVOKABLE void saveSession(const QString &json);
    Q_INVOKABLE bool isDirectory(const QString &path) const;

Q_SIGNALS:
    void openChanged();
    void settingsChanged();
    void availableColorSchemesChanged();
    void windowShown();
    void hideRequested();
    void settingsRequested();
    void quitRequested();

private:
    void loadSettings();
    void saveSettings();
    void scheduleSave();
    void changed();
    void setupWaylandLayerShell();
    void setupGlobalShortcut();
    void setupTrayIcon();
    void trackScreen(QScreen *screen);
    QScreen *activeScreen() const;
    void moveToScreen(QScreen *screen);
    void updateGeometry();
    void updateBlur();
    QString sessionFilePath() const;

    QSettings m_settings;
    QTimer m_saveTimer;
    QTimer m_hideFallbackTimer;
    WorkAreaTracker *m_workArea = nullptr;
    // Non défini tant que le QML n'a rien indiqué : on floute alors toute la fenêtre.
    std::optional<QRectF> m_visibleRect;
    qreal m_visibleRadius = 0;
    QElapsedTimer m_sinceAutoHide;
    QPointer<QQuickWindow> m_window;
    QPointer<QScreen> m_trackedScreen;
    QMetaObject::Connection m_screenGeometryConnection;
    KStatusNotifierItem *m_tray = nullptr;
    QAction *m_toggleAction = nullptr;
    bool m_open = false;
    QVariantList m_colorSchemes;

    bool m_keepOpen = false;
    double m_widthPercent = 90;
    double m_heightPercent = 50;
    bool m_maximized = false;
    bool m_hideOnEscape = false;
    bool m_restoreSession = true;
    QSize m_usableSize; // zone utilisable de l'écran, base des pourcentages
    QString m_lastSessionJson;
    bool m_followActiveScreen = true;
    QString m_animationStyle = QStringLiteral("slide");
    QString m_screenEdge = QStringLiteral("top");
    bool m_avoidPanels = true;
    bool m_globalMenu = false;
    bool m_globalMenuActive = false;
    QRect m_targetGeometry; // géométrie voulue, en coordonnées globales logiques

    QString m_colorScheme = QStringLiteral("system");
    double m_backgroundOpacity = 0.90;
    bool m_transparentBackground = true;
    bool m_backgroundBlur = true;
    QString m_fontFamily;
    double m_fontPointSize = 0.0;
    bool m_boldFontEnabled = true;
    bool m_boldIsBright = false;
    bool m_showScrollBar = true;
    QString m_tabBarPosition = QStringLiteral("bottom");
    bool m_autoHideTabBar = false;
    bool m_tabExpand = true;
    bool m_tabShowShortcuts = true;
    QString m_cursorStyle = QStringLiteral("block");
    bool m_cursorBlinking = false;
    bool m_copyOnSelect = false;
    bool m_confirmMultilinePaste = true;
    bool m_requireCtrlForLinks = true;
    bool m_confirmCloseRunning = true;
};
