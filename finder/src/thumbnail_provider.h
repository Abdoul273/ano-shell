#pragma once

#include <QCache>
#include <QImage>
#include <QMutex>
#include <QQuickImageProvider>
#include <QString>

namespace anofinder {

// Fournit des icônes macOS vectorielles nettes (dossiers teintables, documents)
// ainsi que les miniatures d'images mises en cache (URI: image://anothumb/<kind>/<params>).
class ThumbnailProvider final : public QQuickImageProvider {
public:
    ThumbnailProvider();

    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override;

    static bool isImageExtension(const QString& extLower);
    static QImage renderMacFolder(int px, int colorIndex, const QString& badgeKind, bool dark);
    static QImage renderMacDocument(int px, const QString& extLower, const QString& mimeName, bool dark);

private:
    QImage loadImageThumbnail(const QString& filePath, int px);

    QMutex m_cacheMutex;
    QCache<QString, QImage> m_cache;
};

} // namespace anofinder
