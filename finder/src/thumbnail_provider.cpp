#include "thumbnail_provider.h"
#include "xattr_store.h"

#include <QColor>
#include <QFileInfo>
#include <QFont>
#include <QImageReader>
#include <QLinearGradient>
#include <QMutexLocker>
#include <QPainter>
#include <QPainterPath>
#include <QSet>
#include <QUrl>
#include <QUrlQuery>
#include <algorithm>
#include <cmath>

namespace anofinder {

namespace {

int clampPx(const QSize& requestedSize, int fallback = 96) {
    const int raw = std::max(requestedSize.width(), requestedSize.height());
    if (raw <= 0) {
        return fallback;
    }
    return std::clamp(raw, 24, 512);
}

QColor badgeAccentForExt(const QString& ext, const QString& mime) {
    if (ext == QStringLiteral("pdf")) return QColor(QStringLiteral("#FF453A"));
    if (ext == QStringLiteral("zip") || ext == QStringLiteral("tar") || ext == QStringLiteral("gz")
        || ext == QStringLiteral("xz") || ext == QStringLiteral("7z") || ext == QStringLiteral("rar")
        || ext == QStringLiteral("zst")) {
        return QColor(QStringLiteral("#8E8E93"));
    }
    if (ext == QStringLiteral("mp3") || ext == QStringLiteral("flac") || ext == QStringLiteral("wav")
        || ext == QStringLiteral("ogg") || ext == QStringLiteral("m4a") || ext == QStringLiteral("opus")
        || mime.startsWith(QStringLiteral("audio/"))) {
        return QColor(QStringLiteral("#FF375F"));
    }
    if (ext == QStringLiteral("mp4") || ext == QStringLiteral("mkv") || ext == QStringLiteral("webm")
        || ext == QStringLiteral("mov") || ext == QStringLiteral("avi")
        || mime.startsWith(QStringLiteral("video/"))) {
        return QColor(QStringLiteral("#AF52DE"));
    }
    if (ext == QStringLiteral("cpp") || ext == QStringLiteral("cc") || ext == QStringLiteral("h")
        || ext == QStringLiteral("hpp") || ext == QStringLiteral("c") || ext == QStringLiteral("rs")
        || ext == QStringLiteral("py") || ext == QStringLiteral("js") || ext == QStringLiteral("ts")
        || ext == QStringLiteral("qml") || ext == QStringLiteral("sh") || ext == QStringLiteral("dart")
        || ext == QStringLiteral("json") || ext == QStringLiteral("yaml") || ext == QStringLiteral("yml")
        || ext == QStringLiteral("toml") || ext == QStringLiteral("xml") || ext == QStringLiteral("html")
        || ext == QStringLiteral("css")) {
        return QColor(QStringLiteral("#0A84FF"));
    }
    if (ext == QStringLiteral("md") || ext == QStringLiteral("txt") || ext == QStringLiteral("log")
        || ext == QStringLiteral("doc") || ext == QStringLiteral("docx") || ext == QStringLiteral("odt")) {
        return QColor(QStringLiteral("#32ADE6"));
    }
    if (ext == QStringLiteral("csv") || ext == QStringLiteral("xls") || ext == QStringLiteral("xlsx")
        || ext == QStringLiteral("ods")) {
        return QColor(QStringLiteral("#30D158"));
    }
    if (ext == QStringLiteral("appimage") || ext == QStringLiteral("desktop") || ext == QStringLiteral("deb")
        || ext == QStringLiteral("pkg") || ext == QStringLiteral("iso")) {
        return QColor(QStringLiteral("#FF9F0A"));
    }
    return QColor(QStringLiteral("#64748B"));
}

void drawFolderGlyph(QPainter& p, const QRectF& front, const QString& badge, const QColor& glyphColor) {
    if (badge.isEmpty()) {
        return;
    }
    p.save();
    p.setRenderHint(QPainter::Antialiasing, true);
    QColor c = glyphColor;
    c.setAlphaF(0.45f);
    p.setPen(QPen(c, std::max(1.5, front.width() * 0.032), Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    p.setBrush(Qt::NoBrush);

    const double cx = front.center().x();
    const double cy = front.center().y() + front.height() * 0.04;
    const double s = front.height() * 0.25;

    if (badge == QStringLiteral("downloads")) {
        p.drawLine(QPointF(cx, cy - s), QPointF(cx, cy + s * 0.65));
        p.drawLine(QPointF(cx - s * 0.55, cy + s * 0.15), QPointF(cx, cy + s * 0.72));
        p.drawLine(QPointF(cx + s * 0.55, cy + s * 0.15), QPointF(cx, cy + s * 0.72));
        p.drawLine(QPointF(cx - s * 0.7, cy + s * 1.0), QPointF(cx + s * 0.7, cy + s * 1.0));
    } else if (badge == QStringLiteral("documents")) {
        const QRectF r(cx - s * 0.65, cy - s * 0.85, s * 1.3, s * 1.7);
        p.drawRoundedRect(r, s * 0.18, s * 0.18);
        p.drawLine(QPointF(r.left() + s * 0.28, cy - s * 0.28), QPointF(r.right() - s * 0.28, cy - s * 0.28));
        p.drawLine(QPointF(r.left() + s * 0.28, cy + s * 0.12), QPointF(r.right() - s * 0.28, cy + s * 0.12));
        p.drawLine(QPointF(r.left() + s * 0.28, cy + s * 0.50), QPointF(r.right() - s * 0.50, cy + s * 0.50));
    } else if (badge == QStringLiteral("pictures")) {
        const QRectF r(cx - s * 0.9, cy - s * 0.7, s * 1.8, s * 1.4);
        p.drawRoundedRect(r, s * 0.22, s * 0.22);
        p.drawEllipse(QPointF(cx - s * 0.35, cy - s * 0.22), s * 0.18, s * 0.18);
        QPainterPath mtn;
        mtn.moveTo(r.left() + s * 0.18, r.bottom() - s * 0.18);
        mtn.lineTo(cx - s * 0.05, cy + s * 0.05);
        mtn.lineTo(cx + s * 0.25, cy + s * 0.30);
        mtn.lineTo(cx + s * 0.52, cy - s * 0.05);
        mtn.lineTo(r.right() - s * 0.16, r.bottom() - s * 0.18);
        p.drawPath(mtn);
    } else if (badge == QStringLiteral("music")) {
        p.drawLine(QPointF(cx - s * 0.2, cy + s * 0.55), QPointF(cx - s * 0.2, cy - s * 0.65));
        p.drawLine(QPointF(cx + s * 0.65, cy + s * 0.35), QPointF(cx + s * 0.65, cy - s * 0.85));
        p.drawLine(QPointF(cx - s * 0.2, cy - s * 0.65), QPointF(cx + s * 0.65, cy - s * 0.85));
        p.setBrush(c);
        p.drawEllipse(QPointF(cx - s * 0.45, cy + s * 0.58), s * 0.26, s * 0.20);
        p.drawEllipse(QPointF(cx + s * 0.40, cy + s * 0.38), s * 0.26, s * 0.20);
    } else if (badge == QStringLiteral("videos")) {
        QPainterPath tri;
        tri.moveTo(cx - s * 0.42, cy - s * 0.65);
        tri.lineTo(cx + s * 0.72, cy);
        tri.lineTo(cx - s * 0.42, cy + s * 0.65);
        tri.closeSubpath();
        p.setBrush(c);
        p.drawPath(tri);
    } else if (badge == QStringLiteral("desktop")) {
        const QRectF r(cx - s * 0.95, cy - s * 0.72, s * 1.9, s * 1.25);
        p.drawRoundedRect(r, s * 0.18, s * 0.18);
        p.drawLine(QPointF(cx - s * 0.4, r.bottom() + s * 0.32), QPointF(cx + s * 0.4, r.bottom() + s * 0.32));
        p.drawLine(QPointF(cx, r.bottom()), QPointF(cx, r.bottom() + s * 0.32));
    } else if (badge == QStringLiteral("home")) {
        QPainterPath house;
        house.moveTo(cx - s * 0.82, cy - s * 0.05);
        house.lineTo(cx, cy - s * 0.82);
        house.lineTo(cx + s * 0.82, cy - s * 0.05);
        p.drawPath(house);
        p.drawRoundedRect(QRectF(cx - s * 0.58, cy - s * 0.05, s * 1.16, s * 0.88), s * 0.12, s * 0.12);
    } else if (badge == QStringLiteral("code")) {
        p.drawLine(QPointF(cx - s * 0.38, cy - s * 0.45), QPointF(cx - s * 0.82, cy));
        p.drawLine(QPointF(cx - s * 0.82, cy), QPointF(cx - s * 0.38, cy + s * 0.45));
        p.drawLine(QPointF(cx + s * 0.38, cy - s * 0.45), QPointF(cx + s * 0.82, cy));
        p.drawLine(QPointF(cx + s * 0.82, cy), QPointF(cx + s * 0.38, cy + s * 0.45));
        p.drawLine(QPointF(cx + s * 0.14, cy - s * 0.58), QPointF(cx - s * 0.14, cy + s * 0.58));
    }
    p.restore();
}

} // namespace

ThumbnailProvider::ThumbnailProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_cache(260) {}

bool ThumbnailProvider::isImageExtension(const QString& extLower) {
    static const QSet<QString> kImgExts = {
        QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"),
        QStringLiteral("webp"), QStringLiteral("gif"), QStringLiteral("bmp"),
        QStringLiteral("svg"), QStringLiteral("ico"), QStringLiteral("avif"),
        QStringLiteral("heic"), QStringLiteral("tiff"), QStringLiteral("tif"),
    };
    return kImgExts.contains(extLower);
}

QImage ThumbnailProvider::renderMacFolder(int px, int colorIndex, const QString& badgeKind, bool dark) {
    const int idx = (colorIndex >= 0 && colorIndex < XAttrStore::FolderColorCount) ? colorIndex : 0;
    const auto& def = XAttrStore::folderColorDefinitions()[static_cast<std::size_t>(idx)];
    const QColor bodyColor(QString::fromLatin1(def.bodyHex));
    const QColor backColor(QString::fromLatin1(def.backHex));
    const QColor glyphColor(QString::fromLatin1(def.glyphHex));

    QImage img(px, px, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);

    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing, true);

    const double w = static_cast<double>(px);
    const double h = static_cast<double>(px);
    const double padX = w * 0.08;
    const double topY = h * 0.15;
    const double botY = h * 0.88;
    const double fw = w - 2.0 * padX;
    const double fh = botY - topY;
    const double r = fw * 0.11;

    // Ombre portée douce sous le dossier
    p.save();
    QColor shadowCol(0, 0, 0, dark ? 75 : 42);
    p.setPen(Qt::NoPen);
    p.setBrush(shadowCol);
    p.drawRoundedRect(QRectF(padX + fw * 0.03, botY - fh * 0.10, fw * 0.94, fh * 0.13), r * 0.8, r * 0.8);
    p.restore();

    // Panneau arrière avec onglet supérieur gauche façon macOS
    QPainterPath backPath;
    const double tabW = fw * 0.39;
    const double tabH = fh * 0.14;
    const double slope = fw * 0.06;
    backPath.moveTo(padX + r, topY);
    backPath.lineTo(padX + tabW - slope, topY);
    backPath.cubicTo(padX + tabW, topY, padX + tabW + slope * 0.25, topY + tabH, padX + tabW + slope * 1.15, topY + tabH);
    backPath.lineTo(padX + fw - r, topY + tabH);
    backPath.quadTo(padX + fw, topY + tabH, padX + fw, topY + tabH + r);
    backPath.lineTo(padX + fw, botY - r);
    backPath.quadTo(padX + fw, botY, padX + fw - r, botY);
    backPath.lineTo(padX + r, botY);
    backPath.quadTo(padX, botY, padX, botY - r);
    backPath.lineTo(padX, topY + r);
    backPath.quadTo(padX, topY, padX + r, topY);
    backPath.closeSubpath();

    QLinearGradient backGrad(0.0, topY, 0.0, botY);
    backGrad.setColorAt(0.0, backColor.lighter(108));
    backGrad.setColorAt(1.0, backColor.darker(112));
    p.setPen(Qt::NoPen);
    p.setBrush(backGrad);
    p.drawPath(backPath);

    // Feuillet clair discret entre les deux volets (détail macOS Tahoe)
    const double frontTop = topY + tabH + fh * 0.04;
    const QRectF frontRect(padX, frontTop, fw, botY - frontTop);
    QLinearGradient bodyGrad(0.0, frontRect.top(), 0.0, frontRect.bottom());
    bodyGrad.setColorAt(0.0, bodyColor.lighter(112));
    bodyGrad.setColorAt(0.55, bodyColor);
    bodyGrad.setColorAt(1.0, backColor.darker(104));

    QPainterPath frontPath;
    frontPath.addRoundedRect(frontRect, r, r);
    p.setBrush(bodyGrad);
    p.drawPath(frontPath);

    // Liseré spéculaire supérieur net (style Liquid Glass / Tahoe)
    QPen rimPen(QColor(255, 255, 255, dark ? 115 : 150), std::max(1.0, w * 0.014));
    p.setPen(rimPen);
    p.setBrush(Qt::NoBrush);
    p.drawLine(QPointF(frontRect.left() + r * 0.85, frontRect.top() + rimPen.widthF() * 0.5),
               QPointF(frontRect.right() - r * 0.85, frontRect.top() + rimPen.widthF() * 0.5));

    // Contour subtil autour du volet avant
    p.setPen(QPen(backColor.darker(130), std::max(0.8, w * 0.008)));
    p.drawPath(frontPath);

    drawFolderGlyph(p, frontRect, badgeKind, glyphColor);
    return img;
}

QImage ThumbnailProvider::renderMacDocument(int px, const QString& extLower, const QString& mimeName, bool dark) {
    QImage img(px, px, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);

    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing, true);

    const double w = static_cast<double>(px);
    const double h = static_cast<double>(px);
    const double docW = w * 0.68;
    const double docH = h * 0.84;
    const double x = (w - docW) * 0.5;
    const double y = (h - docH) * 0.5;
    const double r = docW * 0.10;
    const double fold = docW * 0.26;

    // Ombre portée
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(0, 0, 0, dark ? 85 : 38));
    p.drawRoundedRect(QRectF(x + w * 0.015, y + h * 0.03, docW, docH), r, r);

    // Page avec coin supérieur droit corné
    QPainterPath page;
    page.moveTo(x + r, y);
    page.lineTo(x + docW - fold, y);
    page.lineTo(x + docW, y + fold);
    page.lineTo(x + docW, y + docH - r);
    page.quadTo(x + docW, y + docH, x + docW - r, y + docH);
    page.lineTo(x + r, y + docH);
    page.quadTo(x, y + docH, x, y + docH - r);
    page.lineTo(x, y + r);
    page.quadTo(x, y, x + r, y);
    page.closeSubpath();

    QLinearGradient pageGrad(0.0, y, 0.0, y + docH);
    if (dark) {
        pageGrad.setColorAt(0.0, QColor(QStringLiteral("#3A3D47")));
        pageGrad.setColorAt(1.0, QColor(QStringLiteral("#262830")));
    } else {
        pageGrad.setColorAt(0.0, QColor(QStringLiteral("#FFFFFF")));
        pageGrad.setColorAt(1.0, QColor(QStringLiteral("#ECEEF2")));
    }
    p.setBrush(pageGrad);
    p.setPen(QPen(dark ? QColor(255, 255, 255, 38) : QColor(0, 0, 0, 26), std::max(1.0, w * 0.012)));
    p.drawPath(page);

    // Coin plié
    QPainterPath corner;
    corner.moveTo(x + docW - fold, y);
    corner.lineTo(x + docW - fold, y + fold - r * 0.45);
    corner.quadTo(x + docW - fold, y + fold, x + docW - fold + r * 0.45, y + fold);
    corner.lineTo(x + docW, y + fold);
    corner.closeSubpath();
    p.setBrush(dark ? QColor(QStringLiteral("#4C505E")) : QColor(QStringLiteral("#DCE0E8")));
    p.setPen(Qt::NoPen);
    p.drawPath(corner);

    // Lignes de texte décoratives subtiles
    const double lineX = x + docW * 0.16;
    const double lineW = docW * 0.68;
    const double lineH = std::max(1.5, h * 0.022);
    p.setBrush(dark ? QColor(255, 255, 255, 32) : QColor(0, 0, 0, 22));
    for (int i = 0; i < 3; ++i) {
        const double ly = y + docH * (0.28 + static_cast<double>(i) * 0.10);
        const double lw = (i == 2) ? lineW * 0.65 : lineW;
        p.drawRoundedRect(QRectF(lineX, ly, lw, lineH), lineH * 0.5, lineH * 0.5);
    }

    // Pastille d'extension colorée en bas
    const QString label = extLower.isEmpty() ? QStringLiteral("DOC") : extLower.left(4).toUpper();
    const QColor accent = badgeAccentForExt(extLower, mimeName);
    const QRectF pill(x + docW * 0.11, y + docH * 0.62, docW * 0.78, docH * 0.25);
    p.setBrush(accent);
    p.setPen(Qt::NoPen);
    p.drawRoundedRect(pill, pill.height() * 0.28, pill.height() * 0.28);

    QFont font;
    font.setBold(true);
    font.setPixelSize(std::max(8, static_cast<int>(std::round(pill.height() * 0.56))));
    p.setFont(font);
    p.setPen(Qt::white);
    p.drawText(pill, Qt::AlignCenter, label);

    return img;
}

QImage ThumbnailProvider::loadImageThumbnail(const QString& filePath, int px) {
    QImageReader reader(filePath);
    reader.setAutoTransform(true);
    const QSize orig = reader.size();
    if (orig.isValid() && (orig.width() > px || orig.height() > px)) {
        const QSize scaled = orig.scaled(px, px, Qt::KeepAspectRatio);
        reader.setScaledSize(scaled);
    }
    QImage loaded = reader.read();
    if (loaded.isNull()) {
        return {};
    }
    if (loaded.width() > px || loaded.height() > px) {
        loaded = loaded.scaled(px, px, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    return loaded;
}

QImage ThumbnailProvider::requestImage(const QString& id, QSize* size, const QSize& requestedSize) {
    const int px = clampPx(requestedSize, 96);
    const QString cacheKey = QString::number(px) + QLatin1Char('|') + id;

    {
        QMutexLocker locker(&m_cacheMutex);
        if (const QImage* hit = m_cache.object(cacheKey)) {
            if (size != nullptr) {
                *size = hit->size();
            }
            return *hit;
        }
    }

    const QUrl parsed(QStringLiteral("anothumb://") + id);
    const QString kind = parsed.host();
    const QUrlQuery query(parsed);
    const bool dark = query.queryItemValue(QStringLiteral("dark")) != QStringLiteral("0");

    QImage result;
    if (kind == QStringLiteral("folder")) {
        const int colorIdx = query.queryItemValue(QStringLiteral("color")).toInt();
        const QString badge = query.queryItemValue(QStringLiteral("badge"));
        result = renderMacFolder(px, colorIdx, badge, dark);
    } else if (kind == QStringLiteral("thumb")) {
        const QString filePath = QUrl::fromPercentEncoding(query.queryItemValue(QStringLiteral("path")).toUtf8());
        result = loadImageThumbnail(filePath, px);
        if (result.isNull()) {
            const QString ext = QFileInfo(filePath).suffix().toLower();
            result = renderMacDocument(px, ext, QString(), dark);
        }
    } else {
        const QString ext = query.queryItemValue(QStringLiteral("ext")).toLower();
        const QString mime = query.queryItemValue(QStringLiteral("mime"));
        result = renderMacDocument(px, ext, mime, dark);
    }

    if (size != nullptr) {
        *size = result.size();
    }
    if (!result.isNull()) {
        QMutexLocker locker(&m_cacheMutex);
        m_cache.insert(cacheKey, new QImage(result));
    }
    return result;
}

} // namespace anofinder
