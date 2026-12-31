cmake_minimum_required(VERSION 3.20 FATAL_ERROR)

project(kwidrop VERSION 0.3.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(ECM 6.3.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(FeatureSummary)

find_package(Qt6 6.5.0 REQUIRED COMPONENTS
    Core
    DBus
    Gui
    Widgets
    Qml
    Quick
    QuickControls2
)

# 6.21 : KI18n.i18n*() dans le QML (module org.kde.ki18n).
find_package(KF6 6.21.0 REQUIRED COMPONENTS
    Config
    CoreAddons
    DBusAddons
    GlobalAccel
    I18n
    StatusNotifierItem
    WindowSystem
)

# 6.6 : LayerShellQt::Window::setScreen().
find_package(LayerShellQt 6.6 REQUIRED)

qt_policy(SET QTP0001 NEW)
qt_policy(SET QTP0004 NEW)

qt_add_executable(kwidrop
    app/main.cpp
    app/dropdowncontroller.cpp
    app/dropdowncontroller.h
    app/workareatracker.cpp
    app/workareatracker.h
)

# Les en-têtes de app/ doivent être visibles du code de registration QML généré.
target_include_directories(kwidrop PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/app)

target_compile_definitions(kwidrop PRIVATE
    KWIDROP_VERSION_STRING="${PROJECT_VERSION}"
)

qt_add_qml_module(kwidrop
    URI org.kde.kwidrop
    VERSION 1.0
    # Qt est partagé : les plugins QML (Kirigami, ki18n, kwi) sont chargés à
    # l'exécution. L'analyse des imports ne sert qu'aux liaisons statiques et
    # produit sinon un avertissement par plugin.
    NO_IMPORT_SCAN
    QML_FILES
        qml/Main.qml
        qml/SettingsDialog.qml
        qml/TerminalPane.qml
        qml/TerminalTab.qml
)

target_link_libraries(kwidrop PRIVATE
    Qt6::Core
    Qt6::DBus
    Qt6::Gui
    Qt6::Widgets
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    KF6::ConfigCore
    KF6::ConfigGui
    KF6::CoreAddons
    KF6::DBusAddons
    KF6::GlobalAccel
    KF6::I18n
    KF6::I18nQml
    KF6::StatusNotifierItem
    KF6::WindowSystem
    LayerShellQt::Interface
)

install(TARGETS kwidrop ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
ki18n_install(po)

install(FILES org.kde.kwidrop.desktop DESTINATION ${KDE_INSTALL_APPDIR})

feature_summary(WHAT ALL FATAL_ON_MISSING_REQUIRED_PACKAGES)
