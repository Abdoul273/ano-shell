#include "xattr_store.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutexLocker>
#include <QSaveFile>
#include <QStandardPaths>
#include <sys/xattr.h>

namespace anofinder {

namespace {
constexpr const char* kAttrTags = "user.ano.finder.tags";
constexpr const char* kAttrFolderColor = "user.ano.finder.folder_color";

const std::array<TagInfo, XAttrStore::TagCount> kTags = {{
    {0, "Rouge",  "#FF453A", "#FF3B30"},
    {1, "Orange", "#FF9F0A", "#FF9500"},
    {2, "Jaune",  "#FFD60A", "#FFCC00"},
    {3, "Vert",   "#30D158", "#34C759"},
    {4, "Bleu",   "#0A84FF", "#007AFF"},
    {5, "Violet", "#BF5AF2", "#AF52DE"},
    {6, "Gris",   "#8E8E93", "#8E8E93"},
}};

const std::array<FolderColorInfo, XAttrStore::FolderColorCount> kFolderColors = {{
    {0, "Bleu",     "#5CC3F8", "#3A9AD9", "#1B6DA8"},
    {1, "Violet",   "#B77BF7", "#8F4EE0", "#5F2AA8"},
    {2, "Rose",     "#F8719D", "#DE4A7B", "#9E2450"},
    {3, "Rouge",    "#F86F66", "#DC483E", "#9C261E"},
    {4, "Orange",   "#FCA652", "#E27D24", "#9E4F0E"},
    {5, "Jaune",    "#FCD558", "#E0B228", "#9B740B"},
    {6, "Vert",     "#5CD682", "#34B05D", "#1B7A3B"},
    {7, "Graphite", "#9CA3AF", "#737A86", "#4B515C"},
}};
} // namespace

XAttrStore& XAttrStore::instance() {
    static XAttrStore store;
    return store;
}

XAttrStore::XAttrStore() {
    QMutexLocker locker(&m_mutex);
    loadIndexLocked();
}

const std::array<TagInfo, XAttrStore::TagCount>& XAttrStore::tagDefinitions() {
    return kTags;
}

const std::array<FolderColorInfo, XAttrStore::FolderColorCount>& XAttrStore::folderColorDefinitions() {
    return kFolderColors;
}

QString XAttrStore::indexFilePath() {
    const QString base = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return base + QStringLiteral("/ano-finder/meta.json");
}

void XAttrStore::loadIndexLocked() {
    if (m_loaded) {
        return;
    }
    m_loaded = true;
    QFile f(indexFilePath());
    if (!f.open(QIODevice::ReadOnly)) {
        return;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) {
        return;
    }
    const QJsonObject root = doc.object();
    const QJsonObject tagsObj = root.value(QStringLiteral("tags")).toObject();
    for (auto it = tagsObj.constBegin(); it != tagsObj.constEnd(); ++it) {
        const auto mask = static_cast<std::uint32_t>(it.value().toInt(0));
        if (mask != 0U) {
            m_tagsIndex.insert(it.key(), mask);
        }
    }
    const QJsonObject colorsObj = root.value(QStringLiteral("folderColors")).toObject();
    for (auto it = colorsObj.constBegin(); it != colorsObj.constEnd(); ++it) {
        const int idx = it.value().toInt(-1);
        if (idx >= 0 && idx < FolderColorCount) {
            m_colorIndex.insert(it.key(), idx);
        }
    }
}

void XAttrStore::saveIndexLocked() const {
    const QString filePath = indexFilePath();
    QDir().mkpath(QFileInfo(filePath).absolutePath());

    QJsonObject tagsObj;
    for (auto it = m_tagsIndex.constBegin(); it != m_tagsIndex.constEnd(); ++it) {
        if (it.value() != 0U) {
            tagsObj.insert(it.key(), static_cast<int>(it.value()));
        }
    }
    QJsonObject colorsObj;
    for (auto it = m_colorIndex.constBegin(); it != m_colorIndex.constEnd(); ++it) {
        if (it.value() >= 0 && it.value() < FolderColorCount) {
            colorsObj.insert(it.key(), it.value());
        }
    }
    QJsonObject root;
    root.insert(QStringLiteral("tags"), tagsObj);
    root.insert(QStringLiteral("folderColors"), colorsObj);

    QSaveFile out(filePath);
    if (out.open(QIODevice::WriteOnly)) {
        out.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
        out.commit();
    }
}

std::uint32_t XAttrStore::readTags(const QString& path) const {
    const QByteArray rawPath = QFile::encodeName(path);
    char buf[32] = {};
    const ssize_t n = ::getxattr(rawPath.constData(), kAttrTags, buf, sizeof(buf) - 1U);
    if (n > 0) {
        buf[static_cast<std::size_t>(n)] = '\0';
        bool ok = false;
        const std::uint32_t val = QByteArray(buf, static_cast<qsizetype>(n)).trimmed().toUInt(&ok);
        if (ok) {
            return val;
        }
    }
    QMutexLocker locker(&m_mutex);
    return m_tagsIndex.value(path, 0U);
}

bool XAttrStore::writeTags(const QString& path, std::uint32_t mask) {
    const std::uint32_t cleanMask = mask & ((1U << TagCount) - 1U);
    const QByteArray rawPath = QFile::encodeName(path);
    if (cleanMask == 0U) {
        ::removexattr(rawPath.constData(), kAttrTags);
    } else {
        const QByteArray val = QByteArray::number(cleanMask);
        ::setxattr(rawPath.constData(), kAttrTags, val.constData(), static_cast<std::size_t>(val.size()), 0);
    }

    QMutexLocker locker(&m_mutex);
    if (cleanMask == 0U) {
        m_tagsIndex.remove(path);
    } else {
        m_tagsIndex.insert(path, cleanMask);
    }
    saveIndexLocked();
    return true;
}

bool XAttrStore::toggleTag(const QString& path, int tagIndex) {
    if (tagIndex < 0 || tagIndex >= TagCount) {
        return false;
    }
    const std::uint32_t bit = 1U << static_cast<unsigned>(tagIndex);
    const std::uint32_t current = readTags(path);
    return writeTags(path, current ^ bit);
}

int XAttrStore::readFolderColor(const QString& path) const {
    const QByteArray rawPath = QFile::encodeName(path);
    char buf[16] = {};
    const ssize_t n = ::getxattr(rawPath.constData(), kAttrFolderColor, buf, sizeof(buf) - 1U);
    if (n > 0) {
        buf[static_cast<std::size_t>(n)] = '\0';
        bool ok = false;
        const int val = QByteArray(buf, static_cast<qsizetype>(n)).trimmed().toInt(&ok);
        if (ok && val >= 0 && val < FolderColorCount) {
            return val;
        }
    }
    QMutexLocker locker(&m_mutex);
    return m_colorIndex.value(path, -1);
}

bool XAttrStore::writeFolderColor(const QString& path, int colorIndex) {
    const QByteArray rawPath = QFile::encodeName(path);
    if (colorIndex < 0 || colorIndex >= FolderColorCount) {
        ::removexattr(rawPath.constData(), kAttrFolderColor);
        QMutexLocker locker(&m_mutex);
        m_colorIndex.remove(path);
        saveIndexLocked();
        return true;
    }

    const QByteArray val = QByteArray::number(colorIndex);
    ::setxattr(rawPath.constData(), kAttrFolderColor, val.constData(), static_cast<std::size_t>(val.size()), 0);

    QMutexLocker locker(&m_mutex);
    m_colorIndex.insert(path, colorIndex);
    saveIndexLocked();
    return true;
}

QStringList XAttrStore::pathsWithTag(int tagIndex) const {
    if (tagIndex < 0 || tagIndex >= TagCount) {
        return {};
    }
    const std::uint32_t bit = 1U << static_cast<unsigned>(tagIndex);
    QStringList out;
    QMutexLocker locker(&m_mutex);
    for (auto it = m_tagsIndex.constBegin(); it != m_tagsIndex.constEnd(); ++it) {
        if ((it.value() & bit) != 0U && QFileInfo::exists(it.key())) {
            out.append(it.key());
        }
    }
    out.sort(Qt::CaseInsensitive);
    return out;
}

} // namespace anofinder
