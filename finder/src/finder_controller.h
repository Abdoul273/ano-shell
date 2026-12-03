#pragma once

#include "file_model.h"

#include <QColor>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <atomic>
#include <cstdint>
#include <vector>

namespace anofinder {

struct TabState {
    int id = 0;
    QString path;
    QStringList history;
    int historyIndex = -1;
};

class FinderController final : public QObject {
    Q_OBJECT
    Q_PROPERTY(FileModel* model READ model CONSTANT)
    Q_PROPERTY(QString currentPath READ currentPath NOTIFY navigationChanged)
    Q_PROPERTY(QString currentTitle READ currentTitle NOTIFY navigationChanged)
    Q_PROPERTY(QVariantList breadcrumbs READ breadcrumbs NOTIFY navigationChanged)
    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY navigationChanged)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY navigationChanged)
    Q_PROPERTY(bool canGoUp READ canGoUp NOTIFY navigationChanged)
    Q_PROPERTY(QVariantList tabs READ tabs NOTIFY tabsChanged)
    Q_PROPERTY(int activeTabIndex READ activeTabIndex NOTIFY tabsChanged)
    Q_PROPERTY(QVariantList favorites READ favorites NOTIFY sidebarChanged)
    Q_PROPERTY(QVariantList volumes READ volumes NOTIFY sidebarChanged)
    Q_PROPERTY(QVariantList tags READ tags NOTIFY themeChanged)
    Q_PROPERTY(QVariantList folderColors READ folderColors CONSTANT)
    Q_PROPERTY(int trashCount READ trashCount NOTIFY sidebarChanged)
    Q_PROPERTY(QString freeSpaceText READ freeSpaceText NOTIFY navigationChanged)
    Q_PROPERTY(QString clipboardMode READ clipboardMode NOTIFY clipboardChanged)
    Q_PROPERTY(bool canPaste READ canPaste NOTIFY clipboardChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY searchingChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery NOTIFY searchingChanged)

    // Vue Colonnes (Miller)
    Q_PROPERTY(QStringList columnPaths READ columnPaths NOTIFY columnsChanged)
    Q_PROPERTY(QVariantList columnModels READ columnModels NOTIFY columnsChanged)
    Q_PROPERTY(QString columnPreviewPath READ columnPreviewPath NOTIFY columnsChanged)

    // Préférences & thème Liquid Glass Tahoe / Sequoia
    Q_PROPERTY(bool darkMode READ darkMode WRITE setDarkMode NOTIFY themeChanged)
    Q_PROPERTY(bool tahoeMode READ tahoeMode WRITE setTahoeMode NOTIFY themeChanged)
    Q_PROPERTY(QString accentColor READ accentColor WRITE setAccentColor NOTIFY themeChanged)
    Q_PROPERTY(QString viewMode READ viewMode WRITE setViewMode NOTIFY prefsChanged)
    Q_PROPERTY(int iconSize READ iconSize WRITE setIconSize NOTIFY prefsChanged)
    Q_PROPERTY(bool showPathBar READ showPathBar WRITE setShowPathBar NOTIFY prefsChanged)
    Q_PROPERTY(bool showStatusBar READ showStatusBar WRITE setShowStatusBar NOTIFY prefsChanged)
    Q_PROPERTY(bool showPreviewPane READ showPreviewPane WRITE setShowPreviewPane NOTIFY prefsChanged)
    Q_PROPERTY(int defaultFolderColor READ defaultFolderColor WRITE setDefaultFolderColor NOTIFY prefsChanged)

public:
    explicit FinderController(QObject* parent = nullptr);
    ~FinderController() override;

    void initialize(const QStringList& startupArgs);

    FileModel* model() { return &m_model; }
    QString currentPath() const;
    QString currentTitle() const;
    QVariantList breadcrumbs() const;
    bool canGoBack() const;
    bool canGoForward() const;
    bool canGoUp() const;

    QVariantList tabs() const;
    int activeTabIndex() const { return m_activeTab; }

    QVariantList favorites() const { return m_favorites; }
    QVariantList volumes() const { return m_volumes; }
    QVariantList tags() const;
    QVariantList folderColors() const;
    int trashCount() const { return m_trashCount; }
    QString freeSpaceText() const;

    QString clipboardMode() const { return m_clipboardCut ? QStringLiteral("cut") : QStringLiteral("copy"); }
    bool canPaste() const;

    bool searching() const { return m_searching; }
    QString searchQuery() const { return m_searchQuery; }

    QStringList columnPaths() const { return m_columnPaths; }
    QVariantList columnModels() const;
    QString columnPreviewPath() const { return m_columnPreviewPath; }

    bool darkMode() const { return m_darkMode; }
    void setDarkMode(bool v);

    bool tahoeMode() const { return m_tahoeMode; }
    void setTahoeMode(bool v);

    QString accentColor() const { return m_accentColor; }
    void setAccentColor(const QString& hex);

    QString viewMode() const { return m_viewMode; }
    void setViewMode(const QString& mode);

    int iconSize() const { return m_iconSize; }
    void setIconSize(int px);

    bool showPathBar() const { return m_showPathBar; }
    void setShowPathBar(bool v);

    bool showStatusBar() const { return m_showStatusBar; }
    void setShowStatusBar(bool v);

    bool showPreviewPane() const { return m_showPreviewPane; }
    void setShowPreviewPane(bool v);

    int defaultFolderColor() const { return m_defaultFolderColor; }
    void setDefaultFolderColor(int idx);

    // Navigation & onglets
    Q_INVOKABLE void navigate(const QString& path, bool recordHistory = true);
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void goUp();
    Q_INVOKABLE void newTab(const QString& path = {});
    Q_INVOKABLE void closeTab(int index);
    Q_INVOKABLE void switchTab(int index);
    Q_INVOKABLE void refreshAll();

    // Vue Colonnes (Miller)
    Q_INVOKABLE void selectInColumn(int colIndex, const QString& path);
    Q_INVOKABLE void rebuildColumns();

    // Barre latérale
    Q_INVOKABLE void addFavorite(const QString& path);
    Q_INVOKABLE void removeFavorite(const QString& path);
    Q_INVOKABLE void refreshSidebar();

    // Recherche récursive
    Q_INVOKABLE void startDeepSearch(const QString& query);
    Q_INVOKABLE void cancelDeepSearch();

    // Actions fichiers
    Q_INVOKABLE void openPath(const QString& path);
    Q_INVOKABLE void openInTerminal(const QString& dirPath = {});
    Q_INVOKABLE QString createFolder(const QString& baseName = {});
    Q_INVOKABLE QString createFile(const QString& baseName = {});
    Q_INVOKABLE QString renamePath(const QString& oldPath, const QString& newName);
    Q_INVOKABLE void duplicatePaths(const QStringList& paths);
    Q_INVOKABLE void copyToClipboard(const QStringList& paths);
    Q_INVOKABLE void cutToClipboard(const QStringList& paths);
    Q_INVOKABLE void pasteInto(const QString& destDir = {});
    Q_INVOKABLE void moveToTrash(const QStringList& paths);
    Q_INVOKABLE void restoreFromTrash(const QStringList& paths);
    Q_INVOKABLE void emptyTrash();
    Q_INVOKABLE void deletePermanently(const QStringList& paths);
    Q_INVOKABLE void movePathsTo(const QStringList& paths, const QString& destDir);
    Q_INVOKABLE void copyPathsTo(const QStringList& paths, const QString& destDir);
    Q_INVOKABLE void compressPaths(const QStringList& paths);
    Q_INVOKABLE void extractArchive(const QString& archivePath);
    Q_INVOKABLE void toggleTag(const QStringList& paths, int tagIndex);
    Q_INVOKABLE void setFolderColor(const QStringList& paths, int colorIndex);
    Q_INVOKABLE void copyPathText(const QString& path);

    // Inspecteur & Quick Look
    Q_INVOKABLE QVariantMap inspectPath(const QString& path);
    Q_INVOKABLE QString previewKind(const QString& path) const;
    Q_INVOKABLE QString readTextPreview(const QString& path) const;
    Q_INVOKABLE QString titleForPath(const QString& path) const;
    Q_INVOKABLE QString homePath() const;

signals:
    void navigationChanged();
    void tabsChanged();
    void sidebarChanged();
    void clipboardChanged();
    void searchingChanged();
    void columnsChanged();
    void themeChanged();
    void prefsChanged();
    void toastMessage(const QString& text, bool isError);
    void folderSizeReady(const QString& path, const QString& sizeText, int itemCount);

private:
    void loadSettings();
    void saveSettings() const;
    void syncAccentFromAnoShell();
    static QString settingsFilePath();
    static QString uniqueTargetPath(const QString& dirPath, const QString& desiredName);
    static bool copyRecursively(const QString& src, const QString& dst);
    void applyCurrentTabToModel();
    void clearColumns();

    FileModel m_model;
    std::vector<TabState> m_tabs;
    int m_activeTab = 0;
    int m_nextTabId = 1;

    QStringList m_customFavorites;
    QVariantList m_favorites;
    QVariantList m_volumes;
    int m_trashCount = 0;

    QStringList m_clipboardPaths;
    bool m_clipboardCut = false;

    std::atomic<std::uint64_t> m_searchGen{0};
    bool m_searching = false;
    QString m_searchQuery;

    std::atomic<std::uint64_t> m_sizeGen{0};

    QStringList m_columnPaths;
    std::vector<FileModel*> m_columnModels;
    QString m_columnPreviewPath;

    bool m_darkMode = true;
    bool m_tahoeMode = true;
    QString m_accentColor = QStringLiteral("#0A84FF");
    QString m_viewMode = QStringLiteral("icons");
    int m_iconSize = 84;
    bool m_showPathBar = true;
    bool m_showStatusBar = true;
    bool m_showPreviewPane = false;
    int m_defaultFolderColor = 0;

    QTimer m_volumeTimer;
};

} // namespace anofinder
