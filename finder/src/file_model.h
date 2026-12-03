#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QMimeDatabase>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>
#include <cstdint>
#include <vector>

namespace anofinder {

struct FileEntry {
    QString name;
    QString path;
    QString extension;
    QString mimeType;
    QString kindText;
    QString sizeText;
    QString modifiedText;
    QString iconSource;
    QString trashOriginalPath;
    QString trashDeletionDate;
    qint64 size = 0;
    qint64 modifiedMs = 0;
    std::uint32_t tagMask = 0U;
    int folderColor = -1;
    bool isDir = false;
    bool isSymlink = false;
    bool isHidden = false;
    bool isImage = false;
};

class FileModel final : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString directoryPath READ directoryPath WRITE setDirectoryPath NOTIFY directoryPathChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
    Q_PROPERTY(QStringList selectedPaths READ selectedPaths NOTIFY selectionChanged)
    Q_PROPERTY(QString primarySelectedPath READ primarySelectedPath NOTIFY selectionChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY optionsChanged)
    Q_PROPERTY(bool foldersFirst READ foldersFirst WRITE setFoldersFirst NOTIFY optionsChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY optionsChanged)
    Q_PROPERTY(bool sortAsc READ sortAsc WRITE setSortAsc NOTIFY optionsChanged)
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)
    Q_PROPERTY(bool darkMode READ darkMode WRITE setDarkMode NOTIFY darkModeChanged)
    Q_PROPERTY(int defaultFolderColor READ defaultFolderColor WRITE setDefaultFolderColor NOTIFY optionsChanged)
    Q_PROPERTY(bool isTrash READ isTrash NOTIFY directoryPathChanged)
    Q_PROPERTY(bool isVirtual READ isVirtual NOTIFY directoryPathChanged)

public:
    enum Roles {
        NameRole = Qt::UserRole + 1,
        PathRole,
        ExtensionRole,
        MimeTypeRole,
        KindTextRole,
        SizeRole,
        SizeTextRole,
        ModifiedMsRole,
        ModifiedTextRole,
        IconSourceRole,
        TagMaskRole,
        FolderColorRole,
        IsDirRole,
        IsSymlinkRole,
        IsHiddenRole,
        IsImageRole,
        SelectedRole,
        TrashOriginalPathRole,
        TrashDeletionDateRole,
    };

    explicit FileModel(QObject* parent = nullptr);

    int rowCount(const QModelIndex& parent = QModelIndex()) const override;
    QVariant data(const QModelIndex& index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString directoryPath() const { return m_directoryPath; }
    void setDirectoryPath(const QString& path);

    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool v);

    bool foldersFirst() const { return m_foldersFirst; }
    void setFoldersFirst(bool v);

    QString sortBy() const { return m_sortBy; }
    void setSortBy(const QString& mode);

    bool sortAsc() const { return m_sortAsc; }
    void setSortAsc(bool asc);

    QString filterText() const { return m_filterText; }
    void setFilterText(const QString& text);

    bool darkMode() const { return m_darkMode; }
    void setDarkMode(bool dark);

    int defaultFolderColor() const { return m_defaultFolderColor; }
    void setDefaultFolderColor(int colorIdx);

    bool isTrash() const;
    bool isVirtual() const;

    int selectedCount() const { return static_cast<int>(m_selected.size()); }
    QStringList selectedPaths() const;
    QString primarySelectedPath() const;

    Q_INVOKABLE void reload();
    Q_INVOKABLE void setCustomPaths(const QString& virtualUri, const QStringList& paths);
    Q_INVOKABLE void clearSelection();
    Q_INVOKABLE void selectOnly(int row);
    Q_INVOKABLE void selectPath(const QString& path);
    Q_INVOKABLE void toggleSelect(int row);
    Q_INVOKABLE void selectRangeTo(int row);
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE int indexOfPath(const QString& path) const;
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE void refreshMetaForPath(const QString& path);

    static QString formatSize(qint64 bytes);
    static QString formatModified(const QDateTime& dt);
    static QString describeKind(const QString& extLower, const QString& mime, bool isDir);
    static QString folderBadgeForPath(const QString& path);

signals:
    void directoryPathChanged();
    void countChanged();
    void selectionChanged();
    void optionsChanged();
    void filterTextChanged();
    void darkModeChanged();

private:
    FileEntry buildEntry(const QString& fullPath, const QString& trashOriginal = {}, const QString& trashDelDate = {}) const;
    QString makeIconUri(const FileEntry& entry) const;
    void applyFilterAndSort();
    void loadRealDirectory(const QString& dirPath);
    void loadTrash();
    void loadRecents();
    void loadTag(int tagIndex);
    void updateWatcher();

    QString m_directoryPath;
    bool m_showHidden = false;
    bool m_foldersFirst = true;
    QString m_sortBy = QStringLiteral("name");
    bool m_sortAsc = true;
    QString m_filterText;
    bool m_darkMode = true;
    int m_defaultFolderColor = 0;

    std::vector<FileEntry> m_allEntries;
    std::vector<FileEntry> m_entries;
    QSet<QString> m_selected;
    QString m_primarySelected;
    int m_anchorRow = -1;

    QMimeDatabase m_mimeDb;
    QFileSystemWatcher m_watcher;
    QTimer m_reloadDebounce;
};

} // namespace anofinder
