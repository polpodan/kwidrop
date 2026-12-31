#pragma once

#include <QHash>
#include <QObject>
#include <QRect>
#include <QString>

#include <functional>

#include <optional>

class QDBusServiceWatcher;

/*
 * Suit la zone réellement utilisable de chaque écran sous KWin.
 *
 * Sous Wayland, Qt ne connaît ni les panneaux ni les docks (availableGeometry()
 * vaut la géométrie de l'écran). KWin, lui, place déjà les surfaces layer-shell
 * sous les espaces réservés (« struts »), mais :
 *  - un panneau Plasma flottant occupe plus que sa réservation (marges de flottement) ;
 *  - certains docks (krema, latte, panneaux « éviter les fenêtres »…) ne réservent rien.
 *
 * On charge donc dans KWin un petit script, en lecture seule, qui renvoie par
 * D-Bus (méthode update()) la zone « maximisable » de chaque écran et la
 * géométrie des docks visibles, à chaque changement.
 *
 * En mode « menu global », la fenêtre de kwidrop est une fenêtre d'application
 * normale (le menu global de Plasma ignore les surfaces layer-shell). Sous
 * Wayland, une telle fenêtre ne peut pas se positionner elle-même : le script
 * la place, la garde au premier plan et la rend présente sur tous les bureaux.
 */
class WorkAreaTracker : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.kwidrop.WorkArea")

public:
    struct Output {
        QRect geometry; // écran entier
        QRect maximizeArea; // zone de travail selon KWin (hors réservations)
        QRect usableArea; // zone de travail, docks visibles exclus
    };

    explicit WorkAreaTracker(QObject *parent);
    ~WorkAreaTracker() override;

    std::optional<Output> output(const QString &name) const;

    /// Active la gestion de la fenêtre normale de ce processus par le script KWin.
    /// provider renvoie la géométrie voulue (coordonnées globales logiques).
    void setManagedWindow(std::function<QRect()> provider);
    /// Réapplique la géométrie à la fenêtre déjà affichée (après un changement).
    void reapplyPlacement();

public Q_SLOTS:
    // Appelé par le script KWin. Données JSON : { outputs: [{name, geometry, maximize}], docks: [[x,y,w,h]] }.
    Q_SCRIPTABLE void update(const QString &json);
    // Appelé par le script KWin : géométrie voulue, au format [x, y, largeur, hauteur].
    Q_SCRIPTABLE QString placement() const;

Q_SIGNALS:
    void changed();

private:
    void loadScript();
    void unloadScript();

    QHash<QString, Output> m_outputs;
    QDBusServiceWatcher *m_kwinWatcher = nullptr;
    QString m_scriptPath;
    std::function<QRect()> m_placementProvider;
    bool m_loaded = false;
};
