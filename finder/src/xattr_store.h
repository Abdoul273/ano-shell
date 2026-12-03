#pragma once

#include <QColor>
#include <QHash>
#include <QMutex>
#include <QString>
#include <QStringList>
#include <array>
#include <cstdint>

namespace anofinder {

struct TagInfo {
    int index;
    const char* name;
    const char* hexDark;
    const char* hexLight;
};

struct FolderColorInfo {
    int index;
    const char* name;
    const char* bodyHex;
    const char* backHex;
    const char* glyphHex;
};

class XAttrStore {
public:
    static constexpr int TagCount = 7;
    static constexpr int FolderColorCount = 8;

    static XAttrStore& instance();

    static const std::array<TagInfo, TagCount>& tagDefinitions();
    static const std::array<FolderColorInfo, FolderColorCount>& folderColorDefinitions();

    // Masque de bits (bit i = tag i). Lecture via xattr POSIX avec repli JSON.
    std::uint32_t readTags(const QString& path) const;
    bool writeTags(const QString& path, std::uint32_t mask);
    bool toggleTag(const QString& path, int tagIndex);

    // Couleur de dossier (-1 = défaut macOS bleu, 0..7 = couleur personnalisée).
    int readFolderColor(const QString& path) const;
    bool writeFolderColor(const QString& path, int colorIndex);

    // Chemins connus portant un tag donné (indexé localement pour vue instantanée).
    QStringList pathsWithTag(int tagIndex) const;

private:
    XAttrStore();

    void loadIndexLocked();
    void saveIndexLocked() const;
    static QString indexFilePath();

    mutable QMutex m_mutex;
    QHash<QString, std::uint32_t> m_tagsIndex;
    QHash<QString, int> m_colorIndex;
    bool m_loaded = false;
};

} // namespace anofinder
