#include "file_model.h"
#include "thumbnail_provider.h"
#include "xattr_store.h"

#include <QCollator>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>
#include <QXmlStreamReader>
#include <algorithm>

namespace anofinder {

namespace {

QString trashFilesDir() {
    const QString dataHome = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return dataHome + QStringLiteral("/Trash/files");
}

QString trashInfoDir() {
    const QString dataHome = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return dataHome + QStringLiteral("/Trash/info");
}

void parseTrashInfo(const QString& infoPath, QString& origPath, QString& deletionDate) {
    QFile f(infoPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (line.startsWith(QStringLiteral("Path="))) {
            origPath = QUrl::fromPercentEncoding(line.mid(5).toUtf8());
        } else if (line.startsWith(QStringLiteral("DeletionDate="))) {
            deletionDate = line.mid(13);
        }
    }
}

} // namespace

FileModel::FileModel(QObject* parent)
    : QAbstractListModel(parent) {
    m_reloadDebounce.setSingleShot(true);
    m_reloadDebounce.setInterval(120);
    connect(&m_reloadDebounce, &QTimer::timeout, this, &FileModel::reload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString&) {
        m_reloadDebounce.start();
    });
}

int FileModel::rowCount(const QModelIndex& parent) const {
    if (parent.isValid()) {
        return 0;
    }
    return static_cast<int>(m_entries.size());
}

QVariant FileModel::data(const QModelIndex& index, int role) const {
    if (!index.isValid()) {
        return {};
    }
    const int row = index.row();
    if (row < 0 || static_cast<std::size_t>(row) >= m_entries.size()) {
        return {};
    }
    const FileEntry& e = m_entries[static_cast<std::size_t>(row)];
    switch (role) {
    case NameRole: return e.name;
    case PathRole: return e.path;
    case ExtensionRole: return e.extension;
    case MimeTypeRole: return e.mimeType;
    case KindTextRole: return e.kindText;
    case SizeRole: return e.size;
    case SizeTextRole: return e.sizeText;
    case ModifiedMsRole: return e.modifiedMs;
    case ModifiedTextRole: return e.modifiedText;
    case IconSourceRole: return e.iconSource;
    case TagMaskRole: return static_cast<int>(e.tagMask);
    case FolderColorRole: return e.folderColor;
    case IsDirRole: return e.isDir;
    case IsSymlinkRole: return e.isSymlink;
    case IsHiddenRole: return e.isHidden;
    case IsImageRole: return e.isImage;
    case SelectedRole: return m_selected.contains(e.path);
    case TrashOriginalPathRole: return e.trashOriginalPath;
    case TrashDeletionDateRole: return e.trashDeletionDate;
    default: return {};
    }
}

QHash<int, QByteArray> FileModel::roleNames() const {
    return {
        {NameRole, "name"},
        {PathRole, "path"},
        {ExtensionRole, "extension"},
        {MimeTypeRole, "mimeType"},
        {KindTextRole, "kindText"},
        {SizeRole, "size"},
        {SizeTextRole, "sizeText"},
        {ModifiedMsRole, "modifiedMs"},
        {ModifiedTextRole, "modifiedText"},
        {IconSourceRole, "iconSource"},
        {TagMaskRole, "tagMask"},
        {FolderColorRole, "folderColor"},
        {IsDirRole, "isDir"},
        {IsSymlinkRole, "isSymlink"},
        {IsHiddenRole, "isHidden"},
        {IsImageRole, "isImage"},
        {SelectedRole, "selected"},
        {TrashOriginalPathRole, "trashOriginalPath"},
        {TrashDeletionDateRole, "trashDeletionDate"},
    };
}

bool FileModel::isTrash() const {
    return m_directoryPath == QStringLiteral("trash://");
}

bool FileModel::isVirtual() const {
    return m_directoryPath.startsWith(QStringLiteral("trash://"))
        || m_directoryPath.startsWith(QStringLiteral("recents://"))
        || m_directoryPath.startsWith(QStringLiteral("tag://"))
        || m_directoryPath.startsWith(QStringLiteral("search://"));
}

void FileModel::setDirectoryPath(const QString& path) {
    QString normalized = path.trimmed();
    if (normalized.isEmpty()) {
        normalized = QDir::homePath();
    }
    if (!normalized.contains(QStringLiteral("://"))) {
        normalized = QDir::cleanPath(normalized);
    }
    if (m_directoryPath == normalized && !m_allEntries.empty()) {
        return;
    }
    m_directoryPath = normalized;
    m_selected.clear();
    m_primarySelected.clear();
    m_anchorRow = -1;
    emit directoryPathChanged();
    emit selectionChanged();
    updateWatcher();
    reload();
}

void FileModel::setShowHidden(bool v) {
    if (m_showHidden == v) {
        return;
    }
    m_showHidden = v;
    emit optionsChanged();
    reload();
}

void FileModel::setFoldersFirst(bool v) {
    if (m_foldersFirst == v) {
        return;
    }
    m_foldersFirst = v;
    emit optionsChanged();
    applyFilterAndSort();
}

void FileModel::setSortBy(const QString& mode) {
    if (m_sortBy == mode) {
        return;
    }
    m_sortBy = mode;
    emit optionsChanged();
    applyFilterAndSort();
}

void FileModel::setSortAsc(bool asc) {
    if (m_sortAsc == asc) {
        return;
    }
    m_sortAsc = asc;
    emit optionsChanged();
    applyFilterAndSort();
}

void FileModel::setFilterText(const QString& text) {
    if (m_filterText == text) {
        return;
    }
    m_filterText = text;
    emit filterTextChanged();
    applyFilterAndSort();
}

void FileModel::setDarkMode(bool dark) {
    if (m_darkMode == dark) {
        return;
    }
    m_darkMode = dark;
    for (auto& e : m_allEntries) {
        e.iconSource = makeIconUri(e);
    }
    for (auto& e : m_entries) {
        e.iconSource = makeIconUri(e);
    }
    emit darkModeChanged();
    if (!m_entries.empty()) {
        emit dataChanged(index(0), index(static_cast<int>(m_entries.size()) - 1), {IconSourceRole});
    }
}

void FileModel::setDefaultFolderColor(int colorIdx) {
    if (m_defaultFolderColor == colorIdx) {
        return;
    }
    m_defaultFolderColor = colorIdx;
    for (auto& e : m_allEntries) {
        if (e.isDir) {
            e.iconSource = makeIconUri(e);
        }
    }
    for (auto& e : m_entries) {
        if (e.isDir) {
            e.iconSource = makeIconUri(e);
        }
    }
    emit optionsChanged();
    if (!m_entries.empty()) {
        emit dataChanged(index(0), index(static_cast<int>(m_entries.size()) - 1), {IconSourceRole});
    }
}

QStringList FileModel::selectedPaths() const {
    QStringList out;
    out.reserve(m_selected.size());
    for (const auto& e : m_entries) {
        if (m_selected.contains(e.path)) {
            out.append(e.path);
        }
    }
    return out;
}

QString FileModel::primarySelectedPath() const {
    if (!m_primarySelected.isEmpty() && m_selected.contains(m_primarySelected)) {
        return m_primarySelected;
    }
    for (const auto& e : m_entries) {
        if (m_selected.contains(e.path)) {
            return e.path;
        }
    }
    return {};
}

void FileModel::updateWatcher() {
    const QStringList watched = m_watcher.directories();
    if (!watched.isEmpty()) {
        m_watcher.removePaths(watched);
    }
    if (isTrash()) {
        const QString tf = trashFilesDir();
        if (QDir(tf).exists()) {
            m_watcher.addPath(tf);
        }
    } else if (!isVirtual() && QDir(m_directoryPath).exists()) {
        m_watcher.addPath(m_directoryPath);
    }
}

QString FileModel::formatSize(qint64 bytes) {
    if (bytes < 0) {
        return QStringLiteral("—");
    }
    static constexpr const char* kUnits[] = {"o", "Ko", "Mo", "Go", "To"};
    double val = static_cast<double>(bytes);
    int unit = 0;
    while (val >= 1000.0 && unit < 4) {
        val /= 1000.0;
        ++unit;
    }
    if (unit == 0) {
        return QString::number(bytes) + QStringLiteral(" o");
    }
    const int decimals = (val < 10.0) ? 1 : 0;
    return QLocale::system().toString(val, 'f', decimals) + QLatin1Char(' ') + QString::fromLatin1(kUnits[unit]);
}

QString FileModel::formatModified(const QDateTime& dt) {
    if (!dt.isValid()) {
        return QStringLiteral("—");
    }
    const QDate today = QDate::currentDate();
    if (dt.date() == today) {
        return QStringLiteral("Aujourd'hui à ") + dt.toString(QStringLiteral("HH:mm"));
    }
    if (dt.date() == today.addDays(-1)) {
        return QStringLiteral("Hier à ") + dt.toString(QStringLiteral("HH:mm"));
    }
    if (dt.date().year() == today.year()) {
        return QLocale(QLocale::French).toString(dt, QStringLiteral("d MMM à HH:mm"));
    }
    return QLocale(QLocale::French).toString(dt, QStringLiteral("d MMM yyyy"));
}

QString FileModel::describeKind(const QString& extLower, const QString& mime, bool isDir) {
    if (isDir) {
        return QStringLiteral("Dossier");
    }
    if (extLower == QStringLiteral("pdf")) return QStringLiteral("Document PDF");
    if (extLower == QStringLiteral("png") || extLower == QStringLiteral("jpg")
        || extLower == QStringLiteral("jpeg") || extLower == QStringLiteral("webp")
        || extLower == QStringLiteral("gif") || extLower == QStringLiteral("svg")
        || extLower == QStringLiteral("avif")) {
        return QStringLiteral("Image ") + extLower.toUpper();
    }
    if (mime.startsWith(QStringLiteral("video/"))) return QStringLiteral("Vidéo ") + extLower.toUpper();
    if (mime.startsWith(QStringLiteral("audio/"))) return QStringLiteral("Audio ") + extLower.toUpper();
    if (extLower == QStringLiteral("zip") || extLower == QStringLiteral("tar")
        || extLower == QStringLiteral("gz") || extLower == QStringLiteral("xz")
        || extLower == QStringLiteral("7z") || extLower == QStringLiteral("zst")) {
        return QStringLiteral("Archive ") + extLower.toUpper();
    }
    if (extLower == QStringLiteral("cpp") || extLower == QStringLiteral("h")
        || extLower == QStringLiteral("hpp") || extLower == QStringLiteral("c")) {
        return QStringLiteral("Code source C/C++");
    }
    if (extLower == QStringLiteral("py")) return QStringLiteral("Script Python");
    if (extLower == QStringLiteral("qml")) return QStringLiteral("Interface QML");
    if (extLower == QStringLiteral("sh") || extLower == QStringLiteral("fish")) return QStringLiteral("Script Shell");
    if (extLower == QStringLiteral("md")) return QStringLiteral("Document Markdown");
    if (extLower == QStringLiteral("json") || extLower == QStringLiteral("yaml")
        || extLower == QStringLiteral("yml") || extLower == QStringLiteral("toml")) {
        return QStringLiteral("Configuration ") + extLower.toUpper();
    }
    if (extLower == QStringLiteral("txt") || extLower == QStringLiteral("log")) return QStringLiteral("Document texte");
    if (!extLower.isEmpty()) {
        return QStringLiteral("Fichier ") + extLower.toUpper();
    }
    return QStringLiteral("Document");
}

QString FileModel::folderBadgeForPath(const QString& path) {
    const QString home = QDir::homePath();
    if (path == home) return QStringLiteral("home");
    if (path == QStandardPaths::writableLocation(QStandardPaths::DesktopLocation)) return QStringLiteral("desktop");
    if (path == QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation)) return QStringLiteral("documents");
    if (path == QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)) return QStringLiteral("downloads");
    if (path == QStandardPaths::writableLocation(QStandardPaths::PicturesLocation)) return QStringLiteral("pictures");
    if (path == QStandardPaths::writableLocation(QStandardPaths::MusicLocation)) return QStringLiteral("music");
    if (path == QStandardPaths::writableLocation(QStandardPaths::MoviesLocation)) return QStringLiteral("videos");

    const QString lowerName = QFileInfo(path).fileName().toLower();
    if (lowerName == QStringLiteral("development") || lowerName == QStringLiteral("dev")
        || lowerName == QStringLiteral("code") || lowerName == QStringLiteral("src")
        || lowerName == QStringLiteral("mes_projets")) {
        return QStringLiteral("code");
    }
    return {};
}

QString FileModel::makeIconUri(const FileEntry& entry) const {
    const QString darkFlag = m_darkMode ? QStringLiteral("1") : QStringLiteral("0");
    if (entry.isDir) {
        const int col = (entry.folderColor >= 0) ? entry.folderColor : m_defaultFolderColor;
        const QString badge = folderBadgeForPath(entry.path);
        return QStringLiteral("image://anothumb/folder?color=%1&badge=%2&dark=%3")
            .arg(col)
            .arg(badge, darkFlag);
    }
    if (entry.isImage && entry.size > 0 && entry.size < 40LL * 1024LL * 1024LL) {
        const QString encPath = QString::fromLatin1(QUrl::toPercentEncoding(entry.path));
        return QStringLiteral("image://anothumb/thumb?path=%1&v=%2&dark=%3")
            .arg(encPath)
            .arg(entry.modifiedMs)
            .arg(darkFlag);
    }
    return QStringLiteral("image://anothumb/doc?ext=%1&mime=%2&dark=%3")
        .arg(QString::fromLatin1(QUrl::toPercentEncoding(entry.extension)),
             QString::fromLatin1(QUrl::toPercentEncoding(entry.mimeType)),
             darkFlag);
}

FileEntry FileModel::buildEntry(const QString& fullPath, const QString& trashOriginal, const QString& trashDelDate) const {
    const QFileInfo fi(fullPath);
    FileEntry e;
    e.path = fi.absoluteFilePath();
    e.name = fi.fileName();
    e.isDir = fi.isDir();
    e.isSymlink = fi.isSymLink();
    e.isHidden = fi.isHidden() || e.name.startsWith(QLatin1Char('.'));
    e.extension = e.isDir ? QString() : fi.suffix().toLower();
    e.mimeType = e.isDir ? QStringLiteral("inode/directory")
                         : m_mimeDb.mimeTypeForFile(e.path, QMimeDatabase::MatchExtension).name();
    e.isImage = !e.isDir && ThumbnailProvider::isImageExtension(e.extension);
    e.size = e.isDir ? -1 : fi.size();
    e.sizeText = e.isDir ? QStringLiteral("—") : formatSize(e.size);
    const QDateTime dt = fi.lastModified();
    e.modifiedMs = dt.isValid() ? dt.toMSecsSinceEpoch() : 0;
    e.modifiedText = formatModified(dt);
    e.kindText = describeKind(e.extension, e.mimeType, e.isDir);
    e.tagMask = XAttrStore::instance().readTags(e.path);
    e.folderColor = e.isDir ? XAttrStore::instance().readFolderColor(e.path) : -1;
    e.trashOriginalPath = trashOriginal;
    e.trashDeletionDate = trashDelDate;
    e.iconSource = makeIconUri(e);
    return e;
}

void FileModel::loadRealDirectory(const QString& dirPath) {
    QDir dir(dirPath);
    QDir::Filters filters = QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System;
    if (m_showHidden) {
        filters |= QDir::Hidden;
    }
    const QFileInfoList list = dir.entryInfoList(filters, QDir::NoSort);
    m_allEntries.clear();
    m_allEntries.reserve(static_cast<std::size_t>(list.size()));
    for (const QFileInfo& fi : list) {
        m_allEntries.push_back(buildEntry(fi.absoluteFilePath()));
    }
}

void FileModel::loadTrash() {
    m_allEntries.clear();
    QDir dir(trashFilesDir());
    if (!dir.exists()) {
        return;
    }
    const QFileInfoList list = dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden, QDir::NoSort);
    m_allEntries.reserve(static_cast<std::size_t>(list.size()));
    const QString infoRoot = trashInfoDir();
    for (const QFileInfo& fi : list) {
        QString orig;
        QString delDate;
        parseTrashInfo(infoRoot + QLatin1Char('/') + fi.fileName() + QStringLiteral(".trashinfo"), orig, delDate);
        m_allEntries.push_back(buildEntry(fi.absoluteFilePath(), orig, delDate));
    }
}

void FileModel::loadRecents() {
    m_allEntries.clear();
    QSet<QString> seen;

    const QString xbelPath = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/recently-used.xbel");
    QFile xbel(xbelPath);
    if (xbel.open(QIODevice::ReadOnly)) {
        QXmlStreamReader xml(&xbel);
        while (!xml.atEnd()) {
            xml.readNext();
            if (xml.isStartElement() && xml.name() == QLatin1StringView("bookmark")) {
                const QString href = xml.attributes().value(QLatin1StringView("href")).toString();
                if (href.startsWith(QStringLiteral("file://"))) {
                    const QString local = QUrl(href).toLocalFile();
                    if (!local.isEmpty() && !seen.contains(local) && QFileInfo::exists(local)) {
                        seen.insert(local);
                        m_allEntries.push_back(buildEntry(local));
                    }
                }
            }
        }
    }

    // Repli : fichiers récents dans Téléchargements / Documents / Bureau / Images
    if (m_allEntries.size() < 24) {
        const QStringList roots = {
            QStandardPaths::writableLocation(QStandardPaths::DownloadLocation),
            QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation),
            QStandardPaths::writableLocation(QStandardPaths::DesktopLocation),
            QStandardPaths::writableLocation(QStandardPaths::PicturesLocation),
        };
        for (const QString& r : roots) {
            QDir d(r);
            const QFileInfoList items = d.entryInfoList(QDir::Files | QDir::NoDotAndDotDot, QDir::Time);
            int added = 0;
            for (const QFileInfo& fi : items) {
                if (added >= 15) {
                    break;
                }
                const QString p = fi.absoluteFilePath();
                if (!seen.contains(p)) {
                    seen.insert(p);
                    m_allEntries.push_back(buildEntry(p));
                    ++added;
                }
            }
        }
    }

    std::sort(m_allEntries.begin(), m_allEntries.end(), [](const FileEntry& a, const FileEntry& b) {
        return a.modifiedMs > b.modifiedMs;
    });
    if (m_allEntries.size() > 80) {
        m_allEntries.resize(80);
    }
}

void FileModel::loadTag(int tagIndex) {
    m_allEntries.clear();
    const QStringList paths = XAttrStore::instance().pathsWithTag(tagIndex);
    m_allEntries.reserve(static_cast<std::size_t>(paths.size()));
    for (const QString& p : paths) {
        m_allEntries.push_back(buildEntry(p));
    }
}

void FileModel::reload() {
    if (m_directoryPath.isEmpty()) {
        return;
    }
    if (isTrash()) {
        loadTrash();
    } else if (m_directoryPath == QStringLiteral("recents://")) {
        loadRecents();
    } else if (m_directoryPath.startsWith(QStringLiteral("tag://"))) {
        const int idx = m_directoryPath.mid(6).toInt();
        loadTag(idx);
    } else if (m_directoryPath.startsWith(QStringLiteral("search://"))) {
        // Les résultats de recherche sont poussés via setCustomPaths
    } else {
        loadRealDirectory(m_directoryPath);
    }
    applyFilterAndSort();
}

void FileModel::setCustomPaths(const QString& virtualUri, const QStringList& paths) {
    const bool pathChanged = (m_directoryPath != virtualUri);
    m_directoryPath = virtualUri;
    updateWatcher();
    m_allEntries.clear();
    m_allEntries.reserve(static_cast<std::size_t>(paths.size()));
    for (const QString& p : paths) {
        if (QFileInfo::exists(p)) {
            m_allEntries.push_back(buildEntry(p));
        }
    }
    if (pathChanged) {
        emit directoryPathChanged();
    }
    applyFilterAndSort();
}

void FileModel::applyFilterAndSort() {
    std::vector<FileEntry> filtered;
    filtered.reserve(m_allEntries.size());
    const QString needle = m_filterText.trimmed();

    for (const auto& e : m_allEntries) {
        if (!needle.isEmpty() && !e.name.contains(needle, Qt::CaseInsensitive)) {
            continue;
        }
        filtered.push_back(e);
    }

    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);

    const bool foldersFirst = m_foldersFirst && !m_directoryPath.startsWith(QStringLiteral("recents://"));
    const QString sortKey = m_sortBy;
    const bool asc = m_sortAsc;

    std::stable_sort(filtered.begin(), filtered.end(), [&](const FileEntry& a, const FileEntry& b) {
        if (foldersFirst && a.isDir != b.isDir) {
            return a.isDir;
        }
        int cmp = 0;
        if (sortKey == QStringLiteral("date")) {
            cmp = (a.modifiedMs < b.modifiedMs) ? -1 : ((a.modifiedMs > b.modifiedMs) ? 1 : 0);
        } else if (sortKey == QStringLiteral("size")) {
            cmp = (a.size < b.size) ? -1 : ((a.size > b.size) ? 1 : 0);
        } else if (sortKey == QStringLiteral("kind")) {
            cmp = collator.compare(a.kindText, b.kindText);
        }
        if (cmp == 0) {
            cmp = collator.compare(a.name, b.name);
        }
        return asc ? (cmp < 0) : (cmp > 0);
    });

    beginResetModel();
    m_entries = std::move(filtered);
    // Purger les sélections qui n'existent plus dans la vue
    QSet<QString> valid;
    for (const auto& e : m_entries) {
        if (m_selected.contains(e.path)) {
            valid.insert(e.path);
        }
    }
    m_selected = std::move(valid);
    if (!m_selected.contains(m_primarySelected)) {
        m_primarySelected.clear();
    }
    endResetModel();
    emit countChanged();
    emit selectionChanged();
}

void FileModel::clearSelection() {
    if (m_selected.isEmpty()) {
        return;
    }
    m_selected.clear();
    m_primarySelected.clear();
    m_anchorRow = -1;
    if (!m_entries.empty()) {
        emit dataChanged(index(0), index(static_cast<int>(m_entries.size()) - 1), {SelectedRole});
    }
    emit selectionChanged();
}

void FileModel::selectOnly(int row) {
    if (row < 0 || static_cast<std::size_t>(row) >= m_entries.size()) {
        clearSelection();
        return;
    }
    m_selected.clear();
    const QString p = m_entries[static_cast<std::size_t>(row)].path;
    m_selected.insert(p);
    m_primarySelected = p;
    m_anchorRow = row;
    emit dataChanged(index(0), index(static_cast<int>(m_entries.size()) - 1), {SelectedRole});
    emit selectionChanged();
}

void FileModel::selectPath(const QString& path) {
    const int idx = indexOfPath(path);
    if (idx >= 0) {
        selectOnly(idx);
    }
}

void FileModel::toggleSelect(int row) {
    if (row < 0 || static_cast<std::size_t>(row) >= m_entries.size()) {
        return;
    }
    const QString p = m_entries[static_cast<std::size_t>(row)].path;
    if (m_selected.contains(p)) {
        m_selected.remove(p);
        if (m_primarySelected == p) {
            m_primarySelected.clear();
        }
    } else {
        m_selected.insert(p);
        m_primarySelected = p;
        m_anchorRow = row;
    }
    emit dataChanged(index(row), index(row), {SelectedRole});
    emit selectionChanged();
}

void FileModel::selectRangeTo(int row) {
    if (row < 0 || static_cast<std::size_t>(row) >= m_entries.size()) {
        return;
    }
    if (m_anchorRow < 0 || static_cast<std::size_t>(m_anchorRow) >= m_entries.size()) {
        selectOnly(row);
        return;
    }
    const int lo = std::min(m_anchorRow, row);
    const int hi = std::max(m_anchorRow, row);
    m_selected.clear();
    for (int i = lo; i <= hi; ++i) {
        m_selected.insert(m_entries[static_cast<std::size_t>(i)].path);
    }
    m_primarySelected = m_entries[static_cast<std::size_t>(row)].path;
    emit dataChanged(index(0), index(static_cast<int>(m_entries.size()) - 1), {SelectedRole});
    emit selectionChanged();
}

void FileModel::selectAll() {
    m_selected.clear();
    for (const auto& e : m_entries) {
        m_selected.insert(e.path);
    }
    if (!m_entries.empty()) {
        m_primarySelected = m_entries.front().path;
        emit dataChanged(index(0), index(static_cast<int>(m_entries.size()) - 1), {SelectedRole});
    }
    emit selectionChanged();
}

int FileModel::indexOfPath(const QString& path) const {
    for (std::size_t i = 0; i < m_entries.size(); ++i) {
        if (m_entries[i].path == path) {
            return static_cast<int>(i);
        }
    }
    return -1;
}

QVariantMap FileModel::get(int row) const {
    if (row < 0 || static_cast<std::size_t>(row) >= m_entries.size()) {
        return {};
    }
    const FileEntry& e = m_entries[static_cast<std::size_t>(row)];
    return {
        {QStringLiteral("name"), e.name},
        {QStringLiteral("path"), e.path},
        {QStringLiteral("extension"), e.extension},
        {QStringLiteral("mimeType"), e.mimeType},
        {QStringLiteral("kindText"), e.kindText},
        {QStringLiteral("size"), e.size},
        {QStringLiteral("sizeText"), e.sizeText},
        {QStringLiteral("modifiedMs"), e.modifiedMs},
        {QStringLiteral("modifiedText"), e.modifiedText},
        {QStringLiteral("iconSource"), e.iconSource},
        {QStringLiteral("tagMask"), static_cast<int>(e.tagMask)},
        {QStringLiteral("folderColor"), e.folderColor},
        {QStringLiteral("isDir"), e.isDir},
        {QStringLiteral("isSymlink"), e.isSymlink},
        {QStringLiteral("isHidden"), e.isHidden},
        {QStringLiteral("isImage"), e.isImage},
        {QStringLiteral("selected"), m_selected.contains(e.path)},
        {QStringLiteral("trashOriginalPath"), e.trashOriginalPath},
        {QStringLiteral("trashDeletionDate"), e.trashDeletionDate},
    };
}

void FileModel::refreshMetaForPath(const QString& path) {
    const std::uint32_t mask = XAttrStore::instance().readTags(path);
    const int fcol = XAttrStore::instance().readFolderColor(path);
    for (auto& e : m_allEntries) {
        if (e.path == path) {
            e.tagMask = mask;
            if (e.isDir) {
                e.folderColor = fcol;
                e.iconSource = makeIconUri(e);
            }
        }
    }
    for (std::size_t i = 0; i < m_entries.size(); ++i) {
        if (m_entries[i].path == path) {
            m_entries[i].tagMask = mask;
            if (m_entries[i].isDir) {
                m_entries[i].folderColor = fcol;
                m_entries[i].iconSource = makeIconUri(m_entries[i]);
            }
            const QModelIndex idx = index(static_cast<int>(i));
            emit dataChanged(idx, idx, {TagMaskRole, FolderColorRole, IconSourceRole});
            break;
        }
    }
}

} // namespace anofinder
