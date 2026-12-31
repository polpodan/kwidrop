#include "dropdowncontroller.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedQmlContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QQuickWindow>

using namespace Qt::StringLiterals;

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);

    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE")) {
        QQuickStyle::setStyle(u"org.kde.desktop"_s);
    }

    KLocalizedString::setApplicationDomain("kwidrop");

    KAboutData aboutData(u"kwidrop"_s,
                         i18nc("@title", "KwiDrop"),
                         QStringLiteral(KWIDROP_VERSION_STRING),
                         i18nc("@info", "Native drop-down terminal powered by Kwi"),
                         KAboutLicense::GPL_V3);
    aboutData.setDesktopFileName(u"org.kde.kwidrop"_s);
    KAboutData::setApplicationData(aboutData);
    app.setWindowIcon(QIcon::fromTheme(u"org.kde.kwi"_s));

    // --help / --version, traités avant KDBusService pour ne pas basculer
    // l'instance déjà lancée.
    QCommandLineParser parser;
    aboutData.setupCommandLine(&parser);
    parser.process(app);
    aboutData.processCommandLine(&parser);

    // Une seconde invocation de « kwidrop » bascule la fenêtre de l'instance existante.
    KDBusService service(KDBusService::Unique);

    // Doit exister avant le moteur : le singleton QML « DropDown » renvoie cette instance.
    DropDownController controller(nullptr);

    QQmlApplicationEngine engine;
    KLocalization::setupLocalizedContext(&engine);
    engine.loadFromModule("org.kde.kwidrop", "Main");

    if (engine.rootObjects().isEmpty()) {
        return -1;
    }

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!window) {
        return -1;
    }

    controller.attachWindow(window);

    QObject::connect(&service, &KDBusService::activateRequested, &controller, &DropDownController::toggle);

    controller.showWindow();

    return app.exec();
}
