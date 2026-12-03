if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    cmake_minimum_required(VERSION 3.19)
    project(ano-finder VERSION 1.0.0 LANGUAGES CXX)
    include(GNUInstallDirs)
    set(CMAKE_CXX_STANDARD 20)
    set(CMAKE_CXX_STANDARD_REQUIRED ON)
    set(CMAKE_CXX_EXTENSIONS OFF)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml Quick QuickControls2 Svg)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    qt_standard_project_setup(REQUIRES 6.8)
endif()

set(CMAKE_AUTOMOC ON)

qt_add_executable(ano-finder
    src/main.cpp
    src/xattr_store.h
    src/xattr_store.cpp
    src/thumbnail_provider.h
    src/thumbnail_provider.cpp
    src/file_model.h
    src/file_model.cpp
    src/finder_controller.h
    src/finder_controller.cpp
)

set_source_files_properties(qml/FinderTheme.qml PROPERTIES
    QT_QML_SINGLETON_TYPE TRUE
)

qt_add_qml_module(ano-finder
    URI AnoFinder
    VERSION 1.0
    RESOURCE_PREFIX /qt/qml
    QML_FILES
        qml/FinderTheme.qml
        qml/Main.qml
        qml/Sidebar.qml
        qml/Toolbar.qml
        qml/FinderTabBar.qml
        qml/IconGridView.qml
        qml/ListViewPane.qml
        qml/ColumnViewPane.qml
        qml/PathStatusBar.qml
        qml/QuickLookOverlay.qml
        qml/InspectorDialog.qml
        qml/FinderContextMenu.qml
)

set_target_properties(ano-finder PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin"
)

target_link_libraries(ano-finder PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Svg
)

install(TARGETS ano-finder
    RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}"
)

install(FILES data/ano-finder.desktop
    DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/applications"
)

install(FILES data/ano-finder.svg
    DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/icons/hicolor/scalable/apps"
)
