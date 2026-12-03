#include "finder_controller.h"
#include "thumbnail_provider.h"
#include "xattr_store.h"

#include <QClipboard>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeData>
#include <QMimeDatabase>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThread>
#include <QUrl>
#include <algorithm>
#include <filesystem>

namespace anofinder {

namespace {

QString trashFilesRoot() {
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/Trash/files");
}

QString trashInfoRoot() {
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/Trash/info");
}

QString formatPermissions(QFileDevice::Permissions perms) {
    QString s(9, QLatin1Char('-'));
    if (perms & QFileDevice::ReadOwner) s[0] = QLatin1Char('r');
    if (perms & QFileDevice::WriteOwner) s[1] = QLatin1Char('w');
    if (perms & QFileDevice::ExeOwner) s[2] = QLatin1Char('x');
    if (perms & QFileDevice::ReadGroup) s[3] = QLatin1Char('r');
    if (perms & QFileDevice::WriteGroup) s[4] = QLatin1Char('w');
    if (perms & QFileDevice::ExeGroup) s[5] = QLatin1Char('x');
    if (perms & QFileDevice::ReadOther) s[6] = QLatin1Char('r');
    if (perms & QFileDevice::WriteOther) s[7] = QLatin1Char('w');
    if (perms & QFileDevice::ExeOther) s[8] = QLatin1Char('x');
    return s;
}

} // namespace

FinderController::FinderController(QObject* parent)
    : QObject(parent)
    , m_model(this) {
    loadSettings();
    syncAccentFromAnoShell();

    m_model.setDarkMode(m_darkMode);
    m_model.setDefaultFolderColor(m_defaultFolderColor);

    if (QClipboard* cb = QGuiApplication::clipboard()) {
        connect(cb, &QClipboard::dataChanged, this, &FinderController::clipboardChanged);
    }

    m_volumeTimer.setInterval(8000);
    connect(&m_volumeTimer, &QTimer::timeout, this, &FinderController::refreshSidebar);
    m_volumeTimer.start();

    refreshSidebar();
}

FinderController::~FinderController() {
    m_searchGen.fetch_add(1);
    m_sizeGen.fetch_add(1);
    clearColumns();
}

void FinderController::initialize(const QStringList& startupArgs) {
    m_tabs.clear();
    QString initialSelect;
    for (const QString& raw : startupArgs) {
        if (raw.startsWith(QLatin1Char('-'))) {
            continue;
        }
        QString candidate = raw;
        if (candidate.startsWith(QStringLiteral("file://"))) {
            candidate = QUrl(candidate).toLocalFile();
        }
        const QFileInfo fi(candidate);
        if (fi.exists()) {
            if (fi.isDir()) {
                newTab(fi.absoluteFilePath());
            } else {
                newTab(fi.absolutePath());
                initialSelect = fi.absoluteFilePath();
            }
        }
    }
    if (m_tabs.empty()) {
        newTab(QDir::homePath());
    }
    if (!initialSelect.isEmpty()) {
        m_model.selectPath(initialSelect);
    }
}

QString FinderController::settingsFilePath() {
    return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)
        + QStringLiteral("/ano-finder/settings.json");
}

void FinderController::loadSettings() {
    QFile f(settingsFilePath());
    if (!f.open(QIODevice::ReadOnly)) {
        return;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) {
        return;
    }
    const QJsonObject o = doc.object();
    m_darkMode = o.value(QStringLiteral("darkMode")).toBool(true);
    m_tahoeMode = o.value(QStringLiteral("tahoeMode")).toBool(true);
    m_viewMode = o.value(QStringLiteral("viewMode")).toString(QStringLiteral("icons"));
    m_iconSize = std::clamp(o.value(QStringLiteral("iconSize")).toInt(84), 56, 148);
    m_showPathBar = o.value(QStringLiteral("showPathBar")).toBool(true);
    m_showStatusBar = o.value(QStringLiteral("showStatusBar")).toBool(true);
    m_showPreviewPane = o.value(QStringLiteral("showPreviewPane")).toBool(false);
    m_defaultFolderColor = std::clamp(o.value(QStringLiteral("defaultFolderColor")).toInt(0), 0, XAttrStore::FolderColorCount - 1);

    m_model.setShowHidden(o.value(QStringLiteral("showHidden")).toBool(false));
    m_model.setFoldersFirst(o.value(QStringLiteral("foldersFirst")).toBool(true));
    m_model.setSortBy(o.value(QStringLiteral("sortBy")).toString(QStringLiteral("name")));
    m_model.setSortAsc(o.value(QStringLiteral("sortAsc")).toBool(true));

    const QString savedAccent = o.value(QStringLiteral("accentColor")).toString();
    if (!savedAccent.isEmpty() && QColor::isValidColorName(savedAccent)) {
        m_accentColor = savedAccent;
    }

    m_customFavorites.clear();
    const QJsonArray favs = o.value(QStringLiteral("customFavorites")).toArray();
    for (const QJsonValue& v : favs) {
        const QString p = v.toString();
        if (!p.isEmpty() && QDir(p).exists()) {
            m_customFavorites.append(p);
        }
    }
}

void FinderController::saveSettings() const {
    const QString path = settingsFilePath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QJsonObject o;
    o.insert(QStringLiteral("darkMode"), m_darkMode);
    o.insert(QStringLiteral("tahoeMode"), m_tahoeMode);
    o.insert(QStringLiteral("accentColor"), m_accentColor);
    o.insert(QStringLiteral("viewMode"), m_viewMode);
    o.insert(QStringLiteral("iconSize"), m_iconSize);
    o.insert(QStringLiteral("showPathBar"), m_showPathBar);
    o.insert(QStringLiteral("showStatusBar"), m_showStatusBar);
    o.insert(QStringLiteral("showPreviewPane"), m_showPreviewPane);
    o.insert(QStringLiteral("defaultFolderColor"), m_defaultFolderColor);
    o.insert(QStringLiteral("showHidden"), m_model.showHidden());
    o.insert(QStringLiteral("foldersFirst"), m_model.foldersFirst());
    o.insert(QStringLiteral("sortBy"), m_model.sortBy());
    o.insert(QStringLiteral("sortAsc"), m_model.sortAsc());
    QJsonArray favs;
    for (const QString& p : m_customFavorites) {
        favs.append(p);
    }
    o.insert(QStringLiteral("customFavorites"), favs);

    QSaveFile out(path);
    if (out.open(QIODevice::WriteOnly)) {
        out.write(QJsonDocument(o).toJson(QJsonDocument::Indented));
        out.commit();
    }
}

void FinderController::syncAccentFromAnoShell() {
    // Harmonisation douce avec la palette Ano Shell si disponible
    const QString colorsPath = QDir::homePath() + QStringLiteral("/.config/ano-shell/hypr/colors.conf");
    QFile f(colorsPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }
    const QRegularExpression re(QStringLiteral(R"(\$primary\s*=\s*([0-9a-fA-F]{6}))"));
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine());
        const QRegularExpressionMatch m = re.match(line);
        if (m.hasMatch()) {
            const QString hex = QLatin1Char('#') + m.captured(1);
            if (QColor::isValidColorName(hex)) {
                m_accentColor = hex;
            }
            return;
        }
    }
}

QString FinderController::currentPath() const {
    if (m_activeTab >= 0 && static_cast<std::size_t>(m_activeTab) < m_tabs.size()) {
        return m_tabs[static_cast<std::size_t>(m_activeTab)].path;
    }
    return QDir::homePath();
}

QString FinderController::titleForPath(const QString& path) const {
    if (path == QStringLiteral("recents://")) return QStringLiteral("Récents");
    if (path == QStringLiteral("trash://")) return QStringLiteral("Corbeille");
    if (path.startsWith(QStringLiteral("tag://"))) {
        const int idx = path.mid(6).toInt();
        if (idx >= 0 && idx < XAttrStore::TagCount) {
            return QString::fromUtf8(XAttrStore::tagDefinitions()[static_cast<std::size_t>(idx)].name);
        }
        return QStringLiteral("Tag");
    }
    if (path.startsWith(QStringLiteral("search://"))) {
        return QStringLiteral("Recherche « %1 »").arg(path.mid(9));
    }
    if (path == QStringLiteral("/")) return QStringLiteral("Disque système");
    if (path == QDir::homePath()) return QFileInfo(path).fileName();
    return QFileInfo(path).fileName();
}

QString FinderController::currentTitle() const {
    return titleForPath(currentPath());
}

QString FinderController::homePath() const {
    return QDir::homePath();
}

QVariantList FinderController::breadcrumbs() const {
    QVariantList out;
    const QString cur = currentPath();
    if (cur.contains(QStringLiteral("://"))) {
        out.append(QVariantMap{{QStringLiteral("name"), titleForPath(cur)}, {QStringLiteral("path"), cur}});
        return out;
    }
    const QString home = QDir::homePath();
    if (cur == home || cur.startsWith(home + QLatin1Char('/'))) {
        out.append(QVariantMap{{QStringLiteral("name"), QFileInfo(home).fileName()}, {QStringLiteral("path"), home}});
        const QString rel = cur.mid(home.size());
        const QStringList parts = rel.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        QString acc = home;
        for (const QString& part : parts) {
            acc += QLatin1Char('/') + part;
            out.append(QVariantMap{{QStringLiteral("name"), part}, {QStringLiteral("path"), acc}});
        }
        return out;
    }

    out.append(QVariantMap{{QStringLiteral("name"), QStringLiteral("Disque système")}, {QStringLiteral("path"), QStringLiteral("/")}});
    const QStringList parts = cur.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    QString acc;
    for (const QString& part : parts) {
        acc += QLatin1Char('/') + part;
        out.append(QVariantMap{{QStringLiteral("name"), part}, {QStringLiteral("path"), acc}});
    }
    return out;
}

bool FinderController::canGoBack() const {
    if (m_activeTab < 0 || static_cast<std::size_t>(m_activeTab) >= m_tabs.size()) {
        return false;
    }
    return m_tabs[static_cast<std::size_t>(m_activeTab)].historyIndex > 0;
}

bool FinderController::canGoForward() const {
    if (m_activeTab < 0 || static_cast<std::size_t>(m_activeTab) >= m_tabs.size()) {
        return false;
    }
    const TabState& t = m_tabs[static_cast<std::size_t>(m_activeTab)];
    return t.historyIndex >= 0 && t.historyIndex + 1 < t.history.size();
}

bool FinderController::canGoUp() const {
    const QString cur = currentPath();
    return !cur.contains(QStringLiteral("://")) && cur != QStringLiteral("/");
}

QVariantList FinderController::tabs() const {
    QVariantList out;
    for (const TabState& t : m_tabs) {
        out.append(QVariantMap{
            {QStringLiteral("id"), t.id},
            {QStringLiteral("path"), t.path},
            {QStringLiteral("title"), titleForPath(t.path)},
        });
    }
    return out;
}

QVariantList FinderController::tags() const {
    QVariantList out;
    for (const auto& t : XAttrStore::tagDefinitions()) {
        out.append(QVariantMap{
            {QStringLiteral("index"), t.index},
            {QStringLiteral("name"), QString::fromUtf8(t.name)},
            {QStringLiteral("color"), QString::fromLatin1(m_darkMode ? t.hexDark : t.hexLight)},
        });
    }
    return out;
}

QVariantList FinderController::folderColors() const {
    QVariantList out;
    for (const auto& c : XAttrStore::folderColorDefinitions()) {
        out.append(QVariantMap{
            {QStringLiteral("index"), c.index},
            {QStringLiteral("name"), QString::fromUtf8(c.name)},
            {QStringLiteral("color"), QString::fromLatin1(c.bodyHex)},
        });
    }
    return out;
}

QString FinderController::freeSpaceText() const {
    const QString p = currentPath();
    const QStorageInfo info(p.contains(QStringLiteral("://")) ? QDir::homePath() : p);
    if (!info.isValid() || !info.isReady()) {
        return {};
    }
    return FileModel::formatSize(info.bytesAvailable()) + QStringLiteral(" disponibles");
}

bool FinderController::canPaste() const {
    if (currentPath().contains(QStringLiteral("://"))) {
        return false;
    }
    if (!m_clipboardPaths.isEmpty()) {
        return true;
    }
    if (const QClipboard* cb = QGuiApplication::clipboard()) {
        if (const QMimeData* md = cb->mimeData()) {
            return md->hasUrls();
        }
    }
    return false;
}

QVariantList FinderController::columnModels() const {
    QVariantList list;
    list.reserve(static_cast<qsizetype>(m_columnModels.size()));
    for (FileModel* m : m_columnModels) {
        list.append(QVariant::fromValue<QObject*>(m));
    }
    return list;
}

void FinderController::setDarkMode(bool v) {
    if (m_darkMode == v) return;
    m_darkMode = v;
    m_model.setDarkMode(v);
    for (FileModel* m : m_columnModels) {
        m->setDarkMode(v);
    }
    saveSettings();
    emit themeChanged();
}

void FinderController::setTahoeMode(bool v) {
    if (m_tahoeMode == v) return;
    m_tahoeMode = v;
    saveSettings();
    emit themeChanged();
}

void FinderController::setAccentColor(const QString& hex) {
    if (m_accentColor == hex || !QColor::isValidColorName(hex)) return;
    m_accentColor = hex;
    saveSettings();
    emit themeChanged();
}

void FinderController::setViewMode(const QString& mode) {
    if (m_viewMode == mode) return;
    m_viewMode = mode;
    saveSettings();
    emit prefsChanged();
    if (m_viewMode == QStringLiteral("columns")) {
        rebuildColumns();
    }
}

void FinderController::setIconSize(int px) {
    const int clamped = std::clamp(px, 56, 148);
    if (m_iconSize == clamped) return;
    m_iconSize = clamped;
    saveSettings();
    emit prefsChanged();
}

void FinderController::setShowPathBar(bool v) {
    if (m_showPathBar == v) return;
    m_showPathBar = v;
    saveSettings();
    emit prefsChanged();
}

void FinderController::setShowStatusBar(bool v) {
    if (m_showStatusBar == v) return;
    m_showStatusBar = v;
    saveSettings();
    emit prefsChanged();
}

void FinderController::setShowPreviewPane(bool v) {
    if (m_showPreviewPane == v) return;
    m_showPreviewPane = v;
    saveSettings();
    emit prefsChanged();
}

void FinderController::setDefaultFolderColor(int idx) {
    const int clamped = std::clamp(idx, 0, XAttrStore::FolderColorCount - 1);
    if (m_defaultFolderColor == clamped) return;
    m_defaultFolderColor = clamped;
    m_model.setDefaultFolderColor(clamped);
    for (FileModel* m : m_columnModels) {
        m->setDefaultFolderColor(clamped);
    }
    saveSettings();
    emit prefsChanged();
}

void FinderController::applyCurrentTabToModel() {
    if (m_activeTab < 0 || static_cast<std::size_t>(m_activeTab) >= m_tabs.size()) {
        return;
    }
    const QString path = m_tabs[static_cast<std::size_t>(m_activeTab)].path;
    m_model.setFilterText({});
    m_model.setDirectoryPath(path);
    emit navigationChanged();
    emit tabsChanged();
    emit clipboardChanged();
    if (m_viewMode == QStringLiteral("columns")) {
        rebuildColumns();
    }
}

void FinderController::navigate(const QString& path, bool recordHistory) {
    QString target = path.trimmed();
    if (target.isEmpty()) {
        target = QDir::homePath();
    }
    if (target.startsWith(QLatin1Char('~'))) {
        target = QDir::homePath() + target.mid(1);
    }
    if (!target.contains(QStringLiteral("://"))) {
        target = QDir::cleanPath(target);
        if (!QDir(target).exists()) {
            emit toastMessage(QStringLiteral("Dossier introuvable : ") + target, true);
            return;
        }
    }

    cancelDeepSearch();

    if (m_tabs.empty()) {
        newTab(target);
        return;
    }
    TabState& t = m_tabs[static_cast<std::size_t>(m_activeTab)];
    if (recordHistory) {
        if (t.historyIndex >= 0 && t.historyIndex < t.history.size() && t.history[t.historyIndex] == target) {
            t.path = target;
            applyCurrentTabToModel();
            return;
        }
        while (t.history.size() > t.historyIndex + 1) {
            t.history.removeLast();
        }
        t.history.append(target);
        t.historyIndex = static_cast<int>(t.history.size()) - 1;
    }
    t.path = target;
    applyCurrentTabToModel();
}

void FinderController::goBack() {
    if (!canGoBack()) return;
    TabState& t = m_tabs[static_cast<std::size_t>(m_activeTab)];
    --t.historyIndex;
    t.path = t.history[t.historyIndex];
    applyCurrentTabToModel();
}

void FinderController::goForward() {
    if (!canGoForward()) return;
    TabState& t = m_tabs[static_cast<std::size_t>(m_activeTab)];
    ++t.historyIndex;
    t.path = t.history[t.historyIndex];
    applyCurrentTabToModel();
}

void FinderController::goUp() {
    if (!canGoUp()) return;
    QDir d(currentPath());
    if (d.cdUp()) {
        navigate(d.absolutePath());
    }
}

void FinderController::newTab(const QString& path) {
    const QString target = path.isEmpty() ? currentPath() : path;
    TabState tab;
    tab.id = m_nextTabId++;
    tab.path = target;
    tab.history.append(target);
    tab.historyIndex = 0;
    m_tabs.push_back(std::move(tab));
    m_activeTab = static_cast<int>(m_tabs.size()) - 1;
    applyCurrentTabToModel();
}

void FinderController::closeTab(int index) {
    if (m_tabs.size() <= 1) {
        return;
    }
    if (index < 0 || static_cast<std::size_t>(index) >= m_tabs.size()) {
        return;
    }
    m_tabs.erase(m_tabs.begin() + index);
    if (m_activeTab >= static_cast<int>(m_tabs.size())) {
        m_activeTab = static_cast<int>(m_tabs.size()) - 1;
    }
    applyCurrentTabToModel();
}

void FinderController::switchTab(int index) {
    if (index < 0 || static_cast<std::size_t>(index) >= m_tabs.size() || index == m_activeTab) {
        return;
    }
    m_activeTab = index;
    applyCurrentTabToModel();
}

void FinderController::refreshAll() {
    m_model.reload();
    for (FileModel* m : m_columnModels) {
        m->reload();
    }
    refreshSidebar();
    emit navigationChanged();
}

void FinderController::clearColumns() {
    for (FileModel* m : m_columnModels) {
        delete m;
    }
    m_columnModels.clear();
    m_columnPaths.clear();
    m_columnPreviewPath.clear();
}

void FinderController::rebuildColumns() {
    clearColumns();
    const QString cur = currentPath();
    if (cur.contains(QStringLiteral("://"))) {
        auto* col = new FileModel(this);
        col->setDarkMode(m_darkMode);
        col->setShowHidden(m_model.showHidden());
        col->setFoldersFirst(m_model.foldersFirst());
        col->setSortBy(m_model.sortBy());
        col->setSortAsc(m_model.sortAsc());
        col->setDefaultFolderColor(m_defaultFolderColor);
        col->setDirectoryPath(cur);
        m_columnModels.push_back(col);
        m_columnPaths.append(cur);
        emit columnsChanged();
        return;
    }

    const QString home = QDir::homePath();
    QStringList chain;
    if (cur == home || cur.startsWith(home + QLatin1Char('/'))) {
        chain.append(home);
        const QString rel = cur.mid(home.size());
        const QStringList parts = rel.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        QString acc = home;
        for (const QString& part : parts) {
            acc += QLatin1Char('/') + part;
            chain.append(acc);
        }
    } else {
        chain.append(QStringLiteral("/"));
        const QStringList parts = cur.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        QString acc;
        for (const QString& part : parts) {
            acc += QLatin1Char('/') + part;
            chain.append(acc);
        }
    }

    // Limiter à 6 colonnes récentes pour garder une fluidité parfaite
    if (chain.size() > 6) {
        chain = chain.mid(chain.size() - 6);
    }

    for (int i = 0; i < chain.size(); ++i) {
        auto* col = new FileModel(this);
        col->setDarkMode(m_darkMode);
        col->setShowHidden(m_model.showHidden());
        col->setFoldersFirst(m_model.foldersFirst());
        col->setSortBy(m_model.sortBy());
        col->setSortAsc(m_model.sortAsc());
        col->setDefaultFolderColor(m_defaultFolderColor);
        col->setDirectoryPath(chain[i]);
        if (i + 1 < chain.size()) {
            col->selectPath(chain[i + 1]);
        }
        m_columnModels.push_back(col);
        m_columnPaths.append(chain[i]);
    }
    emit columnsChanged();
}

void FinderController::selectInColumn(int colIndex, const QString& path) {
    if (colIndex < 0 || static_cast<std::size_t>(colIndex) >= m_columnModels.size()) {
        return;
    }
    m_columnModels[static_cast<std::size_t>(colIndex)]->selectPath(path);

    // Couper les colonnes situées à droite
    while (static_cast<int>(m_columnModels.size()) > colIndex + 1) {
        delete m_columnModels.back();
        m_columnModels.pop_back();
        m_columnPaths.removeLast();
    }

    const QFileInfo fi(path);
    if (fi.isDir()) {
        m_columnPreviewPath.clear();
        auto* nextCol = new FileModel(this);
        nextCol->setDarkMode(m_darkMode);
        nextCol->setShowHidden(m_model.showHidden());
        nextCol->setFoldersFirst(m_model.foldersFirst());
        nextCol->setSortBy(m_model.sortBy());
        nextCol->setSortAsc(m_model.sortAsc());
        nextCol->setDefaultFolderColor(m_defaultFolderColor);
        nextCol->setDirectoryPath(fi.absoluteFilePath());
        m_columnModels.push_back(nextCol);
        m_columnPaths.append(fi.absoluteFilePath());

        if (m_activeTab >= 0 && static_cast<std::size_t>(m_activeTab) < m_tabs.size()) {
            TabState& t = m_tabs[static_cast<std::size_t>(m_activeTab)];
            t.path = fi.absoluteFilePath();
            m_model.setDirectoryPath(t.path);
            emit navigationChanged();
            emit tabsChanged();
        }
    } else {
        m_columnPreviewPath = fi.absoluteFilePath();
        m_model.selectPath(m_columnPreviewPath);
    }
    emit columnsChanged();
}

void FinderController::refreshSidebar() {
    m_favorites.clear();
    auto addFav = [this](const QString& label, const QString& path, const QString& icon, bool removable = false) {
        if (!path.contains(QStringLiteral("://")) && !QDir(path).exists()) {
            return;
        }
        m_favorites.append(QVariantMap{
            {QStringLiteral("name"), label},
            {QStringLiteral("path"), path},
            {QStringLiteral("icon"), icon},
            {QStringLiteral("removable"), removable},
        });
    };

    const QString home = QDir::homePath();
    addFav(QStringLiteral("Récents"), QStringLiteral("recents://"), QStringLiteral("clock"));
    addFav(QStringLiteral("Bureau"), QStandardPaths::writableLocation(QStandardPaths::DesktopLocation), QStringLiteral("desktop"));
    addFav(QStringLiteral("Documents"), QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation), QStringLiteral("documents"));
    addFav(QStringLiteral("Téléchargements"), QStandardPaths::writableLocation(QStandardPaths::DownloadLocation), QStringLiteral("downloads"));
    addFav(QStringLiteral("Images"), QStandardPaths::writableLocation(QStandardPaths::PicturesLocation), QStringLiteral("pictures"));
    addFav(QStringLiteral("Musique"), QStandardPaths::writableLocation(QStandardPaths::MusicLocation), QStringLiteral("music"));
    addFav(QStringLiteral("Vidéos"), QStandardPaths::writableLocation(QStandardPaths::MoviesLocation), QStringLiteral("videos"));
    addFav(QFileInfo(home).fileName(), home, QStringLiteral("home"));

    const QString devDir = home + QStringLiteral("/development");
    if (QDir(devDir).exists()) {
        addFav(QStringLiteral("Développement"), devDir, QStringLiteral("code"));
    }

    for (const QString& custom : m_customFavorites) {
        addFav(QFileInfo(custom).fileName(), custom, QStringLiteral("folder"), true);
    }

    // Emplacements / Volumes montés
    m_volumes.clear();
    QSet<QString> seenRoots;
    const QList<QStorageInfo> vols = QStorageInfo::mountedVolumes();
    for (const QStorageInfo& v : vols) {
        if (!v.isValid() || !v.isReady() || v.bytesTotal() <= 0) {
            continue;
        }
        const QString root = v.rootPath();
        const QByteArray fs = v.fileSystemType();
        if (fs == "tmpfs" || fs == "devtmpfs" || fs == "proc" || fs == "sysfs" || fs == "cgroup2"
            || fs == "squashfs" || fs == "overlay" || fs == "efivarfs" || fs == "ramfs") {
            continue;
        }
        if (root.startsWith(QStringLiteral("/boot")) || root.startsWith(QStringLiteral("/snap"))
            || root.startsWith(QStringLiteral("/var/")) || root.startsWith(QStringLiteral("/run/user"))) {
            continue;
        }
        if (seenRoots.contains(root)) {
            continue;
        }
        seenRoots.insert(root);

        QString label = v.displayName();
        if (root == QStringLiteral("/")) {
            label = QStringLiteral("Disque système");
        } else if (label.isEmpty() || label == root) {
            label = QFileInfo(root).fileName();
        }
        const double ratio = (v.bytesTotal() > 0)
            ? static_cast<double>(v.bytesTotal() - v.bytesAvailable()) / static_cast<double>(v.bytesTotal())
            : 0.0;
        m_volumes.append(QVariantMap{
            {QStringLiteral("name"), label},
            {QStringLiteral("path"), root},
            {QStringLiteral("freeText"), FileModel::formatSize(v.bytesAvailable())},
            {QStringLiteral("usedRatio"), std::clamp(ratio, 0.0, 1.0)},
            {QStringLiteral("isRoot"), root == QStringLiteral("/")},
        });
    }

    // Compteur Corbeille
    QDir trashDir(trashFilesRoot());
    m_trashCount = trashDir.exists()
        ? static_cast<int>(trashDir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden).size())
        : 0;

    emit sidebarChanged();
}

void FinderController::addFavorite(const QString& path) {
    const QFileInfo fi(path);
    if (!fi.exists() || !fi.isDir()) return;
    const QString clean = fi.absoluteFilePath();
    if (!m_customFavorites.contains(clean)) {
        m_customFavorites.append(clean);
        saveSettings();
        refreshSidebar();
        emit toastMessage(QStringLiteral("Ajouté aux favoris : ") + fi.fileName(), false);
    }
}

void FinderController::removeFavorite(const QString& path) {
    if (m_customFavorites.removeAll(path) > 0) {
        saveSettings();
        refreshSidebar();
    }
}

void FinderController::startDeepSearch(const QString& query) {
    const QString q = query.trimmed();
    m_searchQuery = q;
    const std::uint64_t gen = m_searchGen.fetch_add(1) + 1;

    if (q.isEmpty()) {
        m_searching = false;
        emit searchingChanged();
        m_model.setFilterText({});
        if (m_model.directoryPath().startsWith(QStringLiteral("search://"))) {
            applyCurrentTabToModel();
        }
        return;
    }

    // Filtrage instantané dans le dossier courant si < 2 caractères
    if (q.size() < 2) {
        m_searching = false;
        emit searchingChanged();
        m_model.setFilterText(q);
        return;
    }

    const QString baseDir = currentPath().contains(QStringLiteral("://")) ? QDir::homePath() : currentPath();
    const bool includeHidden = m_model.showHidden();
    m_searching = true;
    emit searchingChanged();

    QPointer<FinderController> guard(this);
    QThread* worker = QThread::create([guard, gen, baseDir, q, includeHidden]() {
        QStringList matches;
        QDir::Filters filters = QDir::AllEntries | QDir::NoDotAndDotDot;
        if (includeHidden) {
            filters |= QDir::Hidden;
        }
        QDirIterator it(baseDir, filters, QDirIterator::Subdirectories);
        int visited = 0;
        while (it.hasNext()) {
            if (!guard || guard->m_searchGen.load() != gen) {
                return;
            }
            const QString p = it.next();
            const QString name = it.fileName();
            if (name.contains(q, Qt::CaseInsensitive)) {
                matches.append(p);
                if (matches.size() >= 250) {
                    break;
                }
            }
            if (++visited >= 25000) {
                break;
            }
        }
        if (guard && guard->m_searchGen.load() == gen) {
            QMetaObject::invokeMethod(guard, [guard, gen, q, matches]() {
                if (!guard || guard->m_searchGen.load() != gen) {
                    return;
                }
                guard->m_searching = false;
                guard->m_model.setFilterText({});
                guard->m_model.setCustomPaths(QStringLiteral("search://") + q, matches);
                emit guard->searchingChanged();
                emit guard->navigationChanged();
            }, Qt::QueuedConnection);
        }
    });
    connect(worker, &QThread::finished, worker, &QObject::deleteLater);
    worker->start();
}

void FinderController::cancelDeepSearch() {
    m_searchGen.fetch_add(1);
    if (m_searching || !m_searchQuery.isEmpty()) {
        m_searching = false;
        m_searchQuery.clear();
        m_model.setFilterText({});
        emit searchingChanged();
    }
}

void FinderController::openPath(const QString& path) {
    if (path.isEmpty()) return;
    if (path.contains(QStringLiteral("://"))) {
        navigate(path);
        return;
    }
    const QFileInfo fi(path);
    if (!fi.exists()) {
        emit toastMessage(QStringLiteral("Élément introuvable"), true);
        return;
    }
    if (fi.isDir()) {
        navigate(fi.absoluteFilePath());
        return;
    }
    if (!QDesktopServices::openUrl(QUrl::fromLocalFile(fi.absoluteFilePath()))) {
        QProcess::startDetached(QStringLiteral("xdg-open"), {fi.absoluteFilePath()});
    }
}

void FinderController::openInTerminal(const QString& dirPath) {
    QString target = dirPath.isEmpty() ? currentPath() : dirPath;
    if (target.contains(QStringLiteral("://"))) {
        target = QDir::homePath();
    }
    const QFileInfo fi(target);
    if (fi.isFile()) {
        target = fi.absolutePath();
    }
    if (!QProcess::startDetached(QStringLiteral("kitty"), {QStringLiteral("--directory"), target})) {
        const QString term = qEnvironmentVariable("TERMINAL", QStringLiteral("xterm"));
        QProcess::startDetached(term, {}, target);
    }
}

QString FinderController::uniqueTargetPath(const QString& dirPath, const QString& desiredName) {
    const QFileInfo desired(desiredName);
    const QString stem = desired.completeBaseName();
    const QString ext = desired.suffix();
    const bool hasExt = !ext.isEmpty() && !desiredName.startsWith(QLatin1Char('.'));

    QString candidate = QDir(dirPath).filePath(desiredName);
    int n = 2;
    while (QFileInfo::exists(candidate)) {
        const QString numbered = hasExt
            ? QStringLiteral("%1 %2.%3").arg(stem).arg(n).arg(ext)
            : QStringLiteral("%1 %2").arg(desiredName).arg(n);
        candidate = QDir(dirPath).filePath(numbered);
        ++n;
    }
    return candidate;
}

QString FinderController::createFolder(const QString& baseName) {
    const QString cur = currentPath();
    if (cur.contains(QStringLiteral("://"))) {
        emit toastMessage(QStringLiteral("Impossible de créer un dossier ici"), true);
        return {};
    }
    const QString name = baseName.trimmed().isEmpty() ? QStringLiteral("Dossier sans titre") : baseName.trimmed();
    const QString target = uniqueTargetPath(cur, name);
    if (!QDir().mkdir(target)) {
        emit toastMessage(QStringLiteral("Échec de création du dossier"), true);
        return {};
    }
    m_model.reload();
    m_model.selectPath(target);
    return target;
}

QString FinderController::createFile(const QString& baseName) {
    const QString cur = currentPath();
    if (cur.contains(QStringLiteral("://"))) {
        emit toastMessage(QStringLiteral("Impossible de créer un fichier ici"), true);
        return {};
    }
    const QString name = baseName.trimmed().isEmpty() ? QStringLiteral("Nouveau fichier.txt") : baseName.trimmed();
    const QString target = uniqueTargetPath(cur, name);
    QFile f(target);
    if (!f.open(QIODevice::WriteOnly)) {
        emit toastMessage(QStringLiteral("Échec de création du fichier"), true);
        return {};
    }
    f.close();
    m_model.reload();
    m_model.selectPath(target);
    return target;
}

QString FinderController::renamePath(const QString& oldPath, const QString& newName) {
    const QString clean = newName.trimmed();
    if (clean.isEmpty() || clean.contains(QLatin1Char('/'))) {
        emit toastMessage(QStringLiteral("Nom invalide"), true);
        return {};
    }
    const QFileInfo fi(oldPath);
    if (!fi.exists()) return {};
    const QString target = QDir(fi.absolutePath()).filePath(clean);
    if (target == oldPath) return oldPath;
    if (QFileInfo::exists(target)) {
        emit toastMessage(QStringLiteral("Un élément portant ce nom existe déjà"), true);
        return {};
    }
    if (!QFile::rename(oldPath, target)) {
        emit toastMessage(QStringLiteral("Impossible de renommer cet élément"), true);
        return {};
    }
    m_model.reload();
    m_model.selectPath(target);
    if (m_viewMode == QStringLiteral("columns")) {
        rebuildColumns();
    }
    return target;
}

bool FinderController::copyRecursively(const QString& src, const QString& dst) {
    std::error_code ec;
    const auto opts = std::filesystem::copy_options::recursive | std::filesystem::copy_options::copy_symlinks;
    std::filesystem::copy(
        std::filesystem::path(QFile::encodeName(src).constData()),
        std::filesystem::path(QFile::encodeName(dst).constData()),
        opts,
        ec
    );
    return !ec;
}

void FinderController::duplicatePaths(const QStringList& paths) {
    int okCount = 0;
    QString lastCreated;
    for (const QString& p : paths) {
        const QFileInfo fi(p);
        if (!fi.exists()) continue;
        const QString base = fi.isDir()
            ? fi.fileName() + QStringLiteral(" copie")
            : (fi.suffix().isEmpty()
                ? fi.fileName() + QStringLiteral(" copie")
                : fi.completeBaseName() + QStringLiteral(" copie.") + fi.suffix());
        const QString dst = uniqueTargetPath(fi.absolutePath(), base);
        if (copyRecursively(p, dst)) {
            ++okCount;
            lastCreated = dst;
        }
    }
    if (okCount > 0) {
        m_model.reload();
        if (!lastCreated.isEmpty()) m_model.selectPath(lastCreated);
        emit toastMessage(okCount == 1 ? QStringLiteral("Élément dupliqué")
                                       : QStringLiteral("%1 éléments dupliqués").arg(okCount), false);
    }
}

void FinderController::copyToClipboard(const QStringList& paths) {
    if (paths.isEmpty()) return;
    m_clipboardPaths = paths;
    m_clipboardCut = false;

    if (QClipboard* cb = QGuiApplication::clipboard()) {
        auto* md = new QMimeData();
        QList<QUrl> urls;
        QByteArray gnomeData = "copy\n";
        for (const QString& p : paths) {
            const QUrl u = QUrl::fromLocalFile(p);
            urls.append(u);
            gnomeData.append(u.toEncoded());
            gnomeData.append('\n');
        }
        md->setUrls(urls);
        md->setData(QStringLiteral("x-special/gnome-copied-files"), gnomeData);
        cb->setMimeData(md);
    }
    emit clipboardChanged();
    emit toastMessage(paths.size() == 1 ? QStringLiteral("Copié dans le presse-papiers")
                                        : QStringLiteral("%1 éléments copiés").arg(paths.size()), false);
}

void FinderController::cutToClipboard(const QStringList& paths) {
    if (paths.isEmpty()) return;
    m_clipboardPaths = paths;
    m_clipboardCut = true;

    if (QClipboard* cb = QGuiApplication::clipboard()) {
        auto* md = new QMimeData();
        QList<QUrl> urls;
        QByteArray gnomeData = "cut\n";
        for (const QString& p : paths) {
            const QUrl u = QUrl::fromLocalFile(p);
            urls.append(u);
            gnomeData.append(u.toEncoded());
            gnomeData.append('\n');
        }
        md->setUrls(urls);
        md->setData(QStringLiteral("x-special/gnome-copied-files"), gnomeData);
        cb->setMimeData(md);
    }
    emit clipboardChanged();
    emit toastMessage(paths.size() == 1 ? QStringLiteral("Coupé — prêt à déplacer")
                                        : QStringLiteral("%1 éléments coupés").arg(paths.size()), false);
}

void FinderController::pasteInto(const QString& destDir) {
    const QString targetDir = destDir.isEmpty() ? currentPath() : destDir;
    if (targetDir.contains(QStringLiteral("://")) || !QDir(targetDir).exists()) {
        emit toastMessage(QStringLiteral("Impossible de coller ici"), true);
        return;
    }

    QStringList sources = m_clipboardPaths;
    bool cut = m_clipboardCut;
    if (sources.isEmpty()) {
        if (const QClipboard* cb = QGuiApplication::clipboard()) {
            if (const QMimeData* md = cb->mimeData()) {
                for (const QUrl& u : md->urls()) {
                    if (u.isLocalFile()) {
                        sources.append(u.toLocalFile());
                    }
                }
                const QByteArray gnome = md->data(QStringLiteral("x-special/gnome-copied-files"));
                if (gnome.startsWith("cut\n")) {
                    cut = true;
                }
            }
        }
    }
    if (sources.isEmpty()) return;

    if (cut) {
        movePathsTo(sources, targetDir);
        m_clipboardPaths.clear();
        m_clipboardCut = false;
        emit clipboardChanged();
    } else {
        copyPathsTo(sources, targetDir);
    }
}

void FinderController::movePathsTo(const QStringList& paths, const QString& destDir) {
    if (destDir.contains(QStringLiteral("://")) || !QDir(destDir).exists()) return;
    int moved = 0;
    for (const QString& src : paths) {
        const QFileInfo fi(src);
        if (!fi.exists() || fi.absolutePath() == destDir || src == destDir) continue;
        const QString dst = uniqueTargetPath(destDir, fi.fileName());
        if (QFile::rename(src, dst)) {
            ++moved;
        } else if (copyRecursively(src, dst)) {
            std::error_code ec;
            std::filesystem::remove_all(std::filesystem::path(QFile::encodeName(src).constData()), ec);
            ++moved;
        }
    }
    if (moved > 0) {
        refreshAll();
        emit toastMessage(moved == 1 ? QStringLiteral("Élément déplacé")
                                     : QStringLiteral("%1 éléments déplacés").arg(moved), false);
    }
}

void FinderController::copyPathsTo(const QStringList& paths, const QString& destDir) {
    if (destDir.contains(QStringLiteral("://")) || !QDir(destDir).exists()) return;
    int copied = 0;
    for (const QString& src : paths) {
        const QFileInfo fi(src);
        if (!fi.exists()) continue;
        const QString dst = uniqueTargetPath(destDir, fi.fileName());
        if (copyRecursively(src, dst)) {
            ++copied;
        }
    }
    if (copied > 0) {
        refreshAll();
        emit toastMessage(copied == 1 ? QStringLiteral("Élément copié")
                                      : QStringLiteral("%1 éléments copiés").arg(copied), false);
    }
}

void FinderController::moveToTrash(const QStringList& paths) {
    int count = 0;
    for (const QString& p : paths) {
        if (QFile::moveToTrash(p)) {
            ++count;
        }
    }
    if (count > 0) {
        refreshAll();
        emit toastMessage(count == 1 ? QStringLiteral("Placé dans la Corbeille")
                                     : QStringLiteral("%1 éléments placés dans la Corbeille").arg(count), false);
    } else if (!paths.isEmpty()) {
        emit toastMessage(QStringLiteral("Impossible de placer dans la Corbeille"), true);
    }
}

void FinderController::restoreFromTrash(const QStringList& paths) {
    int count = 0;
    const QString infoDir = trashInfoRoot();
    for (const QString& p : paths) {
        const QFileInfo fi(p);
        const QString infoFile = infoDir + QLatin1Char('/') + fi.fileName() + QStringLiteral(".trashinfo");
        QFile f(infoFile);
        QString origPath;
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            while (!f.atEnd()) {
                const QString line = QString::fromUtf8(f.readLine()).trimmed();
                if (line.startsWith(QStringLiteral("Path="))) {
                    origPath = QUrl::fromPercentEncoding(line.mid(5).toUtf8());
                    break;
                }
            }
        }
        if (origPath.isEmpty()) {
            origPath = QDir::homePath() + QLatin1Char('/') + fi.fileName();
        }
        const QFileInfo destFi(origPath);
        QDir().mkpath(destFi.absolutePath());
        const QString finalDst = QFileInfo::exists(origPath)
            ? uniqueTargetPath(destFi.absolutePath(), destFi.fileName())
            : origPath;
        if (QFile::rename(p, finalDst)) {
            QFile::remove(infoFile);
            ++count;
        }
    }
    if (count > 0) {
        refreshAll();
        emit toastMessage(count == 1 ? QStringLiteral("Élément restauré")
                                     : QStringLiteral("%1 éléments restaurés").arg(count), false);
    }
}

void FinderController::emptyTrash() {
    std::error_code ec;
    const QString filesDir = trashFilesRoot();
    const QString infoDir = trashInfoRoot();
    for (const QString& dirPath : {filesDir, infoDir}) {
        QDir d(dirPath);
        if (!d.exists()) continue;
        const QFileInfoList entries = d.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden);
        for (const QFileInfo& fi : entries) {
            std::filesystem::remove_all(std::filesystem::path(QFile::encodeName(fi.absoluteFilePath()).constData()), ec);
        }
    }
    refreshAll();
    emit toastMessage(QStringLiteral("Corbeille vidée"), false);
}

void FinderController::deletePermanently(const QStringList& paths) {
    std::error_code ec;
    int count = 0;
    for (const QString& p : paths) {
        if (std::filesystem::remove_all(std::filesystem::path(QFile::encodeName(p).constData()), ec) > 0) {
            ++count;
        }
    }
    if (count > 0) {
        refreshAll();
        emit toastMessage(count == 1 ? QStringLiteral("Supprimé définitivement")
                                     : QStringLiteral("%1 éléments supprimés définitivement").arg(count), false);
    }
}

void FinderController::compressPaths(const QStringList& paths) {
    if (paths.isEmpty()) return;
    const QFileInfo first(paths.front());
    const QString dir = first.absolutePath();
    const QString baseName = (paths.size() == 1 ? first.fileName() : QStringLiteral("Archive")) + QStringLiteral(".zip");
    const QString archivePath = uniqueTargetPath(dir, baseName);

    QStringList names;
    for (const QString& p : paths) {
        names.append(QFileInfo(p).fileName());
    }

    QStringList args = {QStringLiteral("-a"), QStringLiteral("-cf"), archivePath};
    args.append(names);
    auto* proc = new QProcess(this);
    proc->setWorkingDirectory(dir);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, archivePath](int exitCode, QProcess::ExitStatus) {
        proc->deleteLater();
        if (exitCode == 0) {
            m_model.reload();
            m_model.selectPath(archivePath);
            emit toastMessage(QStringLiteral("Archive créée : ") + QFileInfo(archivePath).fileName(), false);
        } else {
            emit toastMessage(QStringLiteral("Échec de la compression"), true);
        }
    });
    proc->start(QStringLiteral("bsdtar"), args);
}

void FinderController::extractArchive(const QString& archivePath) {
    const QFileInfo fi(archivePath);
    if (!fi.exists()) return;
    const QString outDir = uniqueTargetPath(fi.absolutePath(), fi.completeBaseName());
    QDir().mkpath(outDir);

    auto* proc = new QProcess(this);
    proc->setWorkingDirectory(outDir);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, outDir](int exitCode, QProcess::ExitStatus) {
        proc->deleteLater();
        if (exitCode == 0) {
            m_model.reload();
            m_model.selectPath(outDir);
            emit toastMessage(QStringLiteral("Archive extraite"), false);
        } else {
            emit toastMessage(QStringLiteral("Impossible d'extraire cette archive"), true);
        }
    });
    proc->start(QStringLiteral("bsdtar"), {QStringLiteral("-xf"), archivePath});
}

void FinderController::toggleTag(const QStringList& paths, int tagIndex) {
    for (const QString& p : paths) {
        XAttrStore::instance().toggleTag(p, tagIndex);
        m_model.refreshMetaForPath(p);
        for (FileModel* m : m_columnModels) {
            m->refreshMetaForPath(p);
        }
    }
    if (currentPath().startsWith(QStringLiteral("tag://"))) {
        m_model.reload();
    }
}

void FinderController::setFolderColor(const QStringList& paths, int colorIndex) {
    for (const QString& p : paths) {
        if (QFileInfo(p).isDir()) {
            XAttrStore::instance().writeFolderColor(p, colorIndex);
            m_model.refreshMetaForPath(p);
            for (FileModel* m : m_columnModels) {
                m->refreshMetaForPath(p);
            }
        }
    }
}

void FinderController::copyPathText(const QString& path) {
    if (QClipboard* cb = QGuiApplication::clipboard()) {
        cb->setText(path);
        emit toastMessage(QStringLiteral("Chemin copié"), false);
    }
}

QVariantMap FinderController::inspectPath(const QString& path) {
    const QFileInfo fi(path);
    if (!fi.exists()) return {};

    QMimeDatabase db;
    const bool isDir = fi.isDir();
    const QString ext = isDir ? QString() : fi.suffix().toLower();
    const QString mime = isDir ? QStringLiteral("inode/directory") : db.mimeTypeForFile(path).name();
    const std::uint32_t tagMask = XAttrStore::instance().readTags(path);
    const int folderColor = isDir ? XAttrStore::instance().readFolderColor(path) : -1;

    QString dimensions;
    if (!isDir && ThumbnailProvider::isImageExtension(ext)) {
        const QSize sz = QImageReader(path).size();
        if (sz.isValid()) {
            dimensions = QStringLiteral("%1 × %2 px").arg(sz.width()).arg(sz.height());
        }
    }

    const QString darkFlag = m_darkMode ? QStringLiteral("1") : QStringLiteral("0");
    QString iconSource;
    if (isDir) {
        const int col = (folderColor >= 0) ? folderColor : m_defaultFolderColor;
        iconSource = QStringLiteral("image://anothumb/folder?color=%1&badge=%2&dark=%3")
            .arg(col)
            .arg(FileModel::folderBadgeForPath(path), darkFlag);
    } else if (ThumbnailProvider::isImageExtension(ext)) {
        iconSource = QStringLiteral("image://anothumb/thumb?path=%1&v=%2&dark=%3")
            .arg(QString::fromLatin1(QUrl::toPercentEncoding(path)))
            .arg(fi.lastModified().toMSecsSinceEpoch())
            .arg(darkFlag);
    } else {
        iconSource = QStringLiteral("image://anothumb/doc?ext=%1&mime=%2&dark=%3")
            .arg(QString::fromLatin1(QUrl::toPercentEncoding(ext)),
                 QString::fromLatin1(QUrl::toPercentEncoding(mime)),
                 darkFlag);
    }

    if (isDir) {
        const std::uint64_t gen = m_sizeGen.fetch_add(1) + 1;
        QPointer<FinderController> guard(this);
        QThread* worker = QThread::create([guard, gen, path]() {
            qint64 totalBytes = 0;
            int count = 0;
            QDirIterator it(path, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                if (!guard || guard->m_sizeGen.load() != gen) return;
                it.next();
                const QFileInfo cur = it.fileInfo();
                if (!cur.isSymLink() && cur.isFile()) {
                    totalBytes += cur.size();
                }
                if (++count >= 80000) break;
            }
            if (guard && guard->m_sizeGen.load() == gen) {
                const QString formatted = FileModel::formatSize(totalBytes);
                QMetaObject::invokeMethod(guard, [guard, path, formatted, count]() {
                    if (guard) {
                        emit guard->folderSizeReady(path, formatted, count);
                    }
                }, Qt::QueuedConnection);
            }
        });
        connect(worker, &QThread::finished, worker, &QObject::deleteLater);
        worker->start();
    }

    return {
        {QStringLiteral("name"), fi.fileName()},
        {QStringLiteral("path"), fi.absoluteFilePath()},
        {QStringLiteral("parent"), fi.absolutePath()},
        {QStringLiteral("isDir"), isDir},
        {QStringLiteral("isSymlink"), fi.isSymLink()},
        {QStringLiteral("symlinkTarget"), fi.isSymLink() ? fi.symLinkTarget() : QString()},
        {QStringLiteral("kindText"), FileModel::describeKind(ext, mime, isDir)},
        {QStringLiteral("mimeType"), mime},
        {QStringLiteral("sizeText"), isDir ? QStringLiteral("Calcul en cours…") : FileModel::formatSize(fi.size())},
        {QStringLiteral("modifiedText"), FileModel::formatModified(fi.lastModified())},
        {QStringLiteral("createdText"), FileModel::formatModified(fi.birthTime().isValid() ? fi.birthTime() : fi.lastModified())},
        {QStringLiteral("permissions"), formatPermissions(fi.permissions())},
        {QStringLiteral("owner"), fi.owner()},
        {QStringLiteral("group"), fi.group()},
        {QStringLiteral("dimensions"), dimensions},
        {QStringLiteral("tagMask"), static_cast<int>(tagMask)},
        {QStringLiteral("folderColor"), folderColor},
        {QStringLiteral("iconSource"), iconSource},
    };
}

QString FinderController::previewKind(const QString& path) const {
    const QFileInfo fi(path);
    if (!fi.exists() || fi.isDir()) return QStringLiteral("folder");
    const QString ext = fi.suffix().toLower();
    if (ThumbnailProvider::isImageExtension(ext)) return QStringLiteral("image");
    if (ext == QStringLiteral("pdf")) return QStringLiteral("pdf");

    QMimeDatabase db;
    const QString mime = db.mimeTypeForFile(path, QMimeDatabase::MatchExtension).name();
    if (mime.startsWith(QStringLiteral("video/"))) return QStringLiteral("video");
    if (mime.startsWith(QStringLiteral("audio/"))) return QStringLiteral("audio");
    if (mime.startsWith(QStringLiteral("text/"))
        || mime == QStringLiteral("application/json")
        || mime == QStringLiteral("application/xml")
        || mime == QStringLiteral("application/javascript")
        || mime == QStringLiteral("application/x-shellscript")
        || ext == QStringLiteral("md") || ext == QStringLiteral("qml")
        || ext == QStringLiteral("toml") || ext == QStringLiteral("yaml")
        || ext == QStringLiteral("yml") || ext == QStringLiteral("conf")
        || ext == QStringLiteral("ini") || ext == QStringLiteral("fish")
        || ext == QStringLiteral("rs") || ext == QStringLiteral("dart")
        || ext == QStringLiteral("cmake") || ext == QStringLiteral("desktop")) {
        return QStringLiteral("text");
    }
    return QStringLiteral("other");
}

QString FinderController::readTextPreview(const QString& path) const {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    const QByteArray raw = f.read(128 * 1024);
    if (raw.contains('\0')) {
        return QStringLiteral("[Fichier binaire]");
    }
    QString text = QString::fromUtf8(raw);
    if (f.size() > 128 * 1024) {
        text += QStringLiteral("\n\n… (aperçu tronqué à 128 Ko)");
    }
    return text;
}

} // namespace anofinder
