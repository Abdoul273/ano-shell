#include "finder_controller.h"
#include "thumbnail_provider.h"

#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QSurfaceFormat>
#include <QUrl>

int main(int argc, char* argv[]) {
    // Surface avec canal alpha réel pour le Liquid Glass natif Hyprland
    QSurfaceFormat fmt = QSurfaceFormat::defaultFormat();
    fmt.setAlphaBufferSize(8);
    QSurfaceFormat::setDefaultFormat(fmt);

    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("ano-finder"));
    app.setApplicationDisplayName(QStringLiteral("Finder"));
    app.setOrganizationName(QStringLiteral("AnoShell"));
    app.setDesktopFileName(QStringLiteral("ano-finder"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("ano-finder")));

    anofinder::FinderController controller;
    controller.initialize(app.arguments().mid(1));

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("anothumb"), new anofinder::ThumbnailProvider());
    engine.rootContext()->setContextProperty(QStringLiteral("Finder"), &controller);

    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(1); },
        Qt::QueuedConnection
    );

    engine.loadFromModule(QStringLiteral("AnoFinder"), QStringLiteral("Main"));
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    return app.exec();
}
