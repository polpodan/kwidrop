#include "workareatracker.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QSaveFile>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;

Q_LOGGING_CATEGORY(KWIDROP_WORKAREA, "kwidrop.workarea", QtWarningMsg)

namespace
{
const QString s_kwinService = u"org.kde.KWin"_s;
const QString s_scriptingInterface = u"org.kde.kwin.Scripting"_s;
const QString s_pluginName = u"kwidrop-workarea"_s;
const QString s_objectPath = u"/WorkArea"_s;
constexpr int DBusTimeoutMs = 1000;

// Exécuté dans KWin. Lit l'état des écrans et des docks pour kwidrop et, en mode
// « menu global » seulement, place la fenêtre normale de kwidrop (et aucune autre).
constexpr auto s_script = R"JS(
// Nom D-Bus unique de l'instance qui a chargé le script (pas le nom bien connu).
const SERVICE = "@SERVICE@", PATH = "/WorkArea", IFACE = "org.kde.kwidrop.WorkArea";
function rect(r) { return [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)]; }
function report() {
    const outputs = workspace.screens.map(o => ({
        name: o.name,
        geometry: rect(o.geometry),
        maximize: rect(workspace.clientArea(KWin.MaximizeArea, o, workspace.currentDesktop))
    }));
    // Couche >= 3 (AboveLayer) : docks « toujours visibles ». Les panneaux que
    // les fenêtres peuvent recouvrir (BelowLayer) ne sont pas protégés.
    const docks = workspace.windowList()
        .filter(w => w.dock && !w.minimized && !w.hidden && w.layer >= 3)
        .map(w => rect(w.frameGeometry));
    callDBus(SERVICE, PATH, IFACE, "update", JSON.stringify({ outputs: outputs, docks: docks }));
}
function watch(w) { if (w.dock) { w.frameGeometryChanged.connect(report); } }

// Fenêtre normale de kwidrop (mode « menu global ») : 0 si non gérée.
const MANAGED_PID = @MANAGED_PID@;
function manage(w) {
    if (!MANAGED_PID || w.pid !== MANAGED_PID || !w.normalWindow) {
        return;
    }
    w.noBorder = true;
    w.keepAbove = true;
    w.onAllDesktops = true;
    w.skipSwitcher = true;
    w.skipPager = true;
    // Les animations d'ouverture et de fermeture sont celles de kwidrop.
    w.skipsCloseAnimation = true;
    callDBus(SERVICE, PATH, IFACE, "placement", function (json) {
        const g = JSON.parse(json);
        if (g.length === 4 && g[2] > 0 && g[3] > 0) {
            // KWin peut encore déplacer la fenêtre après coup (configuration en
            // attente due au retrait de la bordure, placement initial) : on
            // maintient la position. La taille reste celle que choisit kwidrop.
            const pin = function () {
                const f = w.frameGeometry;
                if (!w.move && !w.resize && (f.x !== g[0] || f.y !== g[1])) {
                    w.frameGeometry = { x: g[0], y: g[1], width: f.width, height: f.height };
                }
            };
            w.frameGeometryChanged.connect(pin);
            w.frameGeometry = { x: g[0], y: g[1], width: g[2], height: g[3] };
        }
        workspace.activeWindow = w;
    });
}

workspace.windowList().forEach(w => { watch(w); manage(w); });
workspace.windowAdded.connect(w => { watch(w); manage(w); report(); });
workspace.windowRemoved.connect(report);
workspace.screensChanged.connect(report);
workspace.currentDesktopChanged.connect(report);
report();
)JS";

QDBusMessage scriptingCall(const QString &method, const QVariantList &args)
{
    QDBusMessage message = QDBusMessage::createMethodCall(s_kwinService, u"/Scripting"_s, s_scriptingInterface, method);
    message.setArguments(args);
    return message;
}

std::optional<QRect> toRect(const QJsonValue &value)
{
    const QJsonArray array = value.toArray();
    if (array.size() != 4) {
        return std::nullopt;
    }
    const QRect rect(array.at(0).toInt(), array.at(1).toInt(), array.at(2).toInt(), array.at(3).toInt());
    if (rect.width() <= 0 || rect.height() <= 0) {
        return std::nullopt;
    }
    return rect;
}

// Zone de travail diminuée des docks qui longent un bord de l'écran.
// Un dock compte pour un bord s'il le touche, s'il est allongé le long de ce bord
// et s'il ne dépasse pas le quart de l'écran en épaisseur (ce qui écarte les
// grandes surfaces transparentes de certains widgets flottants).
QRect usableArea(const QRect &geometry, const QRect &maximizeArea, const QList<QRect> &docks)
{
    constexpr int Tolerance = 2;
    int top = maximizeArea.top();
    int bottom = maximizeArea.y() + maximizeArea.height();
    int left = maximizeArea.left();
    int right = maximizeArea.x() + maximizeArea.width();

    const int gTop = geometry.top();
    const int gBottom = geometry.y() + geometry.height();
    const int gLeft = geometry.left();
    const int gRight = geometry.x() + geometry.width();

    for (const QRect &dock : docks) {
        if (!geometry.contains(dock.center())) {
            continue;
        }
        const QRect r = dock.intersected(geometry);
        const int rBottom = r.y() + r.height();
        const int rRight = r.x() + r.width();
        const bool horizontal = r.width() > r.height();
        const bool vertical = r.height() > r.width();

        if (horizontal && r.height() <= geometry.height() / 4) {
            if (r.top() - gTop <= Tolerance) {
                top = std::max(top, rBottom);
            } else if (gBottom - rBottom <= Tolerance) {
                bottom = std::min(bottom, r.top());
            }
        } else if (vertical && r.width() <= geometry.width() / 4) {
            if (r.left() - gLeft <= Tolerance) {
                left = std::max(left, rRight);
            } else if (gRight - rRight <= Tolerance) {
                right = std::min(right, r.left());
            }
        }
    }

    const QRect usable(QPoint(left, top), QPoint(right - 1, bottom - 1));
    return usable.isValid() ? usable : maximizeArea;
}
} // namespace

WorkAreaTracker::WorkAreaTracker(QObject *parent)
    : QObject(parent)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerObject(s_objectPath, this, QDBusConnection::ExportScriptableSlots)) {
        qCWarning(KWIDROP_WORKAREA) << "Impossible d'exposer" << s_objectPath << "sur D-Bus";
        return;
    }

    // Si KWin redémarre, le script est perdu : on le recharge.
    m_kwinWatcher = new QDBusServiceWatcher(s_kwinService, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_kwinWatcher, &QDBusServiceWatcher::serviceOwnerChanged, this, [this](const QString &, const QString &, const QString &newOwner) {
        m_loaded = false;
        m_outputs.clear();
        Q_EMIT changed();
        if (!newOwner.isEmpty()) {
            loadScript();
        }
    });

    loadScript();
}

WorkAreaTracker::~WorkAreaTracker()
{
    unloadScript();
}

void WorkAreaTracker::loadScript()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.interface() || !bus.interface()->isServiceRegistered(s_kwinService)) {
        return; // Autre compositeur : on se rabat sur ce que fournit Qt.
    }

    QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (dir.isEmpty()) {
        dir = QDir::tempPath();
    }
    m_scriptPath = dir + u"/kwidrop-workarea.js"_s;
    QByteArray script(s_script);
    script.replace("@SERVICE@", bus.baseService().toLatin1());
    script.replace("@MANAGED_PID@", m_placementProvider ? QByteArray::number(QCoreApplication::applicationPid()) : QByteArrayLiteral("0"));
    QSaveFile file(m_scriptPath);
    if (!file.open(QIODevice::WriteOnly) || file.write(script) < 0 || !file.commit()) {
        qCWarning(KWIDROP_WORKAREA) << "Impossible d'écrire" << m_scriptPath;
        return;
    }

    // Une instance précédente qui aurait planté a pu laisser son script chargé.
    bus.call(scriptingCall(u"unloadScript"_s, {s_pluginName}), QDBus::Block, DBusTimeoutMs);

    const QDBusReply<int> id = bus.call(scriptingCall(u"loadScript"_s, {m_scriptPath, s_pluginName}), QDBus::Block, DBusTimeoutMs);
    if (!id.isValid() || id.value() < 0) {
        qCWarning(KWIDROP_WORKAREA) << "KWin a refusé le script :" << id.error().message();
        return;
    }
    const QString scriptPath = u"/Scripting/Script"_s + QString::number(id.value());
    bus.asyncCall(QDBusMessage::createMethodCall(s_kwinService, scriptPath, u"org.kde.kwin.Script"_s, u"run"_s));
    m_loaded = true;
}

void WorkAreaTracker::unloadScript()
{
    if (!m_loaded) {
        return;
    }
    m_loaded = false;
    QDBusConnection::sessionBus().call(scriptingCall(u"unloadScript"_s, {s_pluginName}), QDBus::Block, DBusTimeoutMs);
    if (!m_scriptPath.isEmpty()) {
        QFile::remove(m_scriptPath);
    }
}

void WorkAreaTracker::setManagedWindow(std::function<QRect()> provider)
{
    m_placementProvider = std::move(provider);
    // Le PID est inscrit dans le script : il faut le recharger.
    reapplyPlacement();
}

void WorkAreaTracker::reapplyPlacement()
{
    // Recharger le script réexécute manage() sur les fenêtres existantes.
    unloadScript();
    loadScript();
}

QString WorkAreaTracker::placement() const
{
    const QRect rect = m_placementProvider ? m_placementProvider() : QRect();
    return QString::fromLatin1(QJsonDocument(QJsonArray{rect.x(), rect.y(), rect.width(), rect.height()}).toJson(QJsonDocument::Compact));
}

std::optional<WorkAreaTracker::Output> WorkAreaTracker::output(const QString &name) const
{
    const auto it = m_outputs.constFind(name);
    if (it == m_outputs.constEnd()) {
        return std::nullopt;
    }
    return *it;
}

void WorkAreaTracker::update(const QString &json)
{
    const QJsonObject root = QJsonDocument::fromJson(json.toUtf8()).object();

    QList<QRect> docks;
    const QJsonArray dockArray = root.value(u"docks"_s).toArray();
    for (const QJsonValue &value : dockArray) {
        if (const auto rect = toRect(value)) {
            docks.append(*rect);
        }
    }

    QHash<QString, Output> outputs;
    const QJsonArray outputArray = root.value(u"outputs"_s).toArray();
    for (const QJsonValue &value : outputArray) {
        const QJsonObject object = value.toObject();
        const QString name = object.value(u"name"_s).toString();
        const auto geometry = toRect(object.value(u"geometry"_s));
        const auto maximize = toRect(object.value(u"maximize"_s));
        if (name.isEmpty() || !geometry || !maximize) {
            continue;
        }
        outputs.insert(name, {*geometry, *maximize, usableArea(*geometry, *maximize, docks)});
    }

    bool same = outputs.size() == m_outputs.size();
    for (auto it = outputs.constBegin(); same && it != outputs.constEnd(); ++it) {
        const auto old = m_outputs.constFind(it.key());
        same = old != m_outputs.constEnd() && old->geometry == it->geometry && old->maximizeArea == it->maximizeArea
            && old->usableArea == it->usableArea;
    }
    if (same) {
        return;
    }
    m_outputs = outputs;
    qCDebug(KWIDROP_WORKAREA) << "Zones utilisables :" << [&] {
        QStringList parts;
        for (auto it = m_outputs.constBegin(); it != m_outputs.constEnd(); ++it) {
            parts << it.key() + u'=' + QString::number(it->usableArea.x()) + u',' + QString::number(it->usableArea.y()) + u' '
                    + QString::number(it->usableArea.width()) + u'x' + QString::number(it->usableArea.height());
        }
        return parts.join(u"; "_s);
    }();
    Q_EMIT changed();
}
