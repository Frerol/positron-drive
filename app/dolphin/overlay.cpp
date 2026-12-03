#include <KOverlayIconPlugin>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QGuiApplication>
#include <QPalette>
#include <QStyleHints>
#include <QHash>
#include <QSet>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QTimer>
#include <QUrl>
#include <QtConcurrentRun>
#include <algorithm>

namespace {
// Kept: whole file cached and pinned, so it stays and works offline.
// Temporary: whole file cached but not pinned; cleanup removes it an hour after
// its last use. Partial: only part of the file, or none of it, is cached.
// The Drive states badge ~/ProtonDrive itself, as the tray's circle does:
// mounted, not mounted, mounted but offline, and mounted with an expired
// session.
enum class Status { Hidden, Partial, Temporary, Kept, DriveMounted, DriveUnmounted, DriveOffline, DriveError };

QString mountPath() { return QDir::homePath() + "/ProtonDrive"; }

QString cachePath()
{
    const QString override = qEnvironmentVariable("POSITRON_DRIVE_CACHE_DIR");
    return override.isEmpty() ? QDir::homePath() + "/.local/share/positron-drive/cache"
                              : override;
}

// Whether Dolphin uses a dark colour scheme, decided as the tray does, so the
// drive badge matches the tray icon. Light without a GUI application.
bool darkScheme()
{
    if (!qGuiApp) {
        return false;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    const Qt::ColorScheme scheme = QGuiApplication::styleHints()->colorScheme();
    if (scheme != Qt::ColorScheme::Unknown) {
        return scheme == Qt::ColorScheme::Dark;
    }
#endif
    const QPalette palette = QGuiApplication::palette();
    return palette.color(QPalette::WindowText).lightness() > palette.color(QPalette::Window).lightness();
}

QStringList icons(Status status)
{
    if (status == Status::Hidden) {
        return {};
    }
    const QString name = status == Status::Kept ? "kept.svg"
        : status == Status::Temporary ? "temporary.svg"
        : status == Status::Partial ? "partial.svg"
        : QString("drive-%1-%2.svg")
              .arg(status == Status::DriveMounted ? "mounted"
                   : status == Status::DriveUnmounted ? "unmounted"
                   : status == Status::DriveOffline ? "offline"
                                                    : "error",
                   darkScheme() ? "dark" : "light");
    return {QDir::homePath() + "/.local/share/positron-drive/dolphin/" + name};
}

QByteArray mountId()
{
    QProcess findmnt;
    findmnt.start("/usr/bin/findmnt", {"-nr", "-o", "SOURCE,FSTYPE,ID", "--mountpoint", mountPath()});
    if (!findmnt.waitForFinished(1500) || findmnt.exitCode() != 0) {
        return {};
    }
    const auto fields = findmnt.readAllStandardOutput().simplified().split(' ');
    // fuse.positron-rclone since patches/mount-type.patch; fuse.rclone for a
    // mount an earlier version started.
    if (fields.size() != 3 || fields.at(0) != "positron-drive:"
        || (fields.at(1) != "fuse.positron-rclone" && fields.at(1) != "fuse.rclone")) {
        return {};
    }
    return fields.at(2);
}

// The badge of ~/ProtonDrive: whether our mount is there and, while it is,
// what the backend last reported (backendState is its state file's word).
Status driveStatus(bool mounted, const QString &backendState)
{
    if (!mounted) {
        return Status::DriveUnmounted;
    }
    if (backendState == "offline") {
        return Status::DriveOffline;
    }
    return backendState == "signin" ? Status::DriveError : Status::DriveMounted;
}

// The word the Proton Drive backend writes to the app's private runtime
// directory (ok, offline, signin or failed). Read directly: no rclone.
QString backendState()
{
    QFile file(qEnvironmentVariable("XDG_RUNTIME_DIR") + "/positron-drive/backend-state");
    if (qEnvironmentVariableIsEmpty("XDG_RUNTIME_DIR") || !file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(file.readLine(32)).trimmed();
}

// The pinned paths (relative to the mount) from rclone's pin list, the file the
// "Keep in cache" switch reads too. Read directly: no rclone, no network.
QSet<QString> pinnedPaths(const QString &cache)
{
    QSet<QString> pins;
    QFile file(cache + "/vfsPins/positron-drive.json");
    if (file.open(QIODevice::ReadOnly)) {
        const auto object = QJsonDocument::fromJson(file.readAll()).object();
        for (auto it = object.begin(); it != object.end(); ++it) {
            if (it.value().toBool()) {
                pins.insert(it.key());
            }
        }
    }
    return pins;
}

// Whether the cache holds the whole file: the data file has its size, the
// metadata reports the same size, and the cached ranges cover it.
bool complete(const QString &relative, const QString &cache, qint64 size)
{
    const QFileInfo data(cache + "/vfs/positron-drive/" + relative);
    QFile metadata(cache + "/vfsMeta/positron-drive/" + relative);
    if (!data.isFile() || data.size() != size || !metadata.open(QIODevice::ReadOnly)) {
        return false;
    }
    const auto info = QJsonDocument::fromJson(metadata.readAll()).object();
    if (info.value("Size").toInteger(-1) != size) {
        return false;
    }

    QList<QPair<qint64, qint64>> ranges;
    for (const auto &entry : info.value("Rs").toArray()) {
        const auto range = entry.toObject();
        const qint64 offset = range.value("Pos").toInteger(-1);
        const qint64 length = range.value("Size").toInteger(-1);
        if (offset < 0 || offset > size || length < 0 || length > size - offset) {
            return false;
        }
        ranges.append({offset, length});
    }
    std::sort(ranges.begin(), ranges.end());
    qint64 covered = 0;
    for (const auto &[offset, length] : ranges) {
        if (offset > covered) {
            break;
        }
        covered = std::max(covered, offset + length);
    }
    return covered == size;
}

Status inspect(const QString &path, const QString &cache, qint64 size, const QSet<QString> &pins)
{
    if (size < 0) {
        return Status::Hidden;
    }
    const QString relative = path.mid(mountPath().size() + 1);
    if (!complete(relative, cache, size)) {
        return Status::Partial;
    }
    return pins.contains(relative) ? Status::Kept : Status::Temporary;
}

QByteArray snapshotKey(const QByteArray &path)
{
    return QCryptographicHash::hash(path, QCryptographicHash::Sha256).toHex();
}

QJsonArray savedEntries(const QString &cache, const QString &directory)
{
    const QByteArray path = directory.toUtf8();
    // Match the snapshot store for the app's unfiltered, root-level remote.
    const QString filename = cache + "/vfsDirs/positron-drive/" + snapshotKey("positron-drive:")
                           + '/' + snapshotKey(path) + ".json";
    const QFileInfo info(filename);
    QFile file(filename);
    if (!info.isFile() || info.isSymLink() || !file.open(QIODevice::ReadOnly)) {
        return {};
    }
    constexpr qint64 maxSnapshotSize = 4 * 1024 * 1024;
    const QByteArray bytes = file.read(maxSnapshotSize + 1);
    if (bytes.size() > maxSnapshotSize) {
        return {};
    }
    const auto snapshot = QJsonDocument::fromJson(bytes).object();
    const auto encodedPath = snapshot.value("path").toString().toLatin1();
    const auto decodedPath = QByteArray::fromBase64Encoding(encodedPath, QByteArray::AbortOnBase64DecodingErrors);
    return snapshot.value("path").isString() && decodedPath && decodedPath.decoded == path
        ? snapshot.value("entries").toArray() : QJsonArray{};
}

Status inspectFolder(const QString &folder, const QString &cache, const QSet<QString> &pins)
{
    const QString dataRoot = cache + "/vfs/positron-drive/";
    const QString metaRoot = cache + "/vfsMeta/positron-drive/";
    const QString prefix = folder + '/';
    QSet<QString> directories{folder};
    QSet<QString> visited;
    QHash<QString, qint64> files;
    bool hasCacheOrPin = false;
    for (const auto &pin : pins) {
        if (pin.startsWith(prefix) && pin.size() > prefix.size()) {
            files.insert(pin, -1);
            for (qsizetype slash = pin.lastIndexOf('/'); slash >= prefix.size();
                 slash = pin.lastIndexOf('/', slash - 1)) {
                directories.insert(pin.left(slash));
            }
            hasCacheOrPin = true;
        }
    }

    // Each source can contain paths missing from the others. The saved listing
    // supplies the expected size when present, including zero-byte files.
    while (!directories.isEmpty()) {
        const QString directory = *directories.cbegin();
        directories.remove(directory);
        if (visited.contains(directory)) {
            continue;
        }
        visited.insert(directory);
        const QString parent = directory + '/';
        for (const auto &root : {dataRoot, metaRoot}) {
            const QDir local(root + directory);
            if (QFileInfo(local.path()).isSymLink()) {
                continue;
            }
            const auto children = local.entryInfoList(QDir::Files | QDir::Dirs | QDir::Hidden
                                                     | QDir::NoDotAndDotDot | QDir::NoSymLinks);
            for (const auto &child : children) {
                const QString relative = parent + child.fileName();
                if (child.isDir()) {
                    directories.insert(relative);
                } else {
                    hasCacheOrPin = true;
                    if (root == dataRoot || !files.contains(relative)) {
                        files.insert(relative, root == dataRoot ? child.size() : -1);
                    }
                }
            }
        }
        for (const auto &value : savedEntries(cache, directory)) {
            const auto entry = value.toObject();
            const auto decoded = QByteArray::fromBase64Encoding(entry.value("n").toString().toLatin1(),
                                                                 QByteArray::AbortOnBase64DecodingErrors);
            const QString name = QString::fromUtf8(decoded.decoded);
            if (!decoded || name.toUtf8() != decoded.decoded || name.isEmpty() || name == "."
                || name == ".." || name.contains('/') || name.contains(QChar::Null)) {
                continue;
            }
            const QString relative = parent + name;
            if (entry.value("d").toBool()) {
                directories.insert(relative);
            } else {
                files.insert(relative, entry.value("s").toInteger(entry.contains("s") ? -1 : 0));
            }
        }
    }

    if (!hasCacheOrPin) {
        return Status::Hidden;
    }
    Status worst = Status::Kept;
    for (auto it = files.cbegin(); it != files.cend(); ++it) {
        if (it.value() < 0 || !complete(it.key(), cache, it.value())) {
            return Status::Partial;
        }
        if (!pins.contains(it.key())) {
            worst = Status::Temporary;
        }
    }
    return worst;
}

struct Observation {
    QByteArray mount;
    qint64 size = -1;
    bool folder = false;
    Status status = Status::Hidden;
};

using Results = QHash<QString, Observation>;

Results inspectPaths(Results paths)
{
    const QByteArray mount = mountId();
    const QString cache = cachePath();
    const QSet<QString> pins = mount.isEmpty() ? QSet<QString>{} : pinnedPaths(cache);
    for (auto it = paths.begin(); it != paths.end(); ++it) {
        auto &entry = it.value();
        if (it.key() == mountPath()) {
            entry.status = driveStatus(!mount.isEmpty(), mount.isEmpty() ? QString{} : backendState());
            continue;
        }
        if (mount.isEmpty()) {
            entry = {};
            continue;
        }
        if (entry.mount != mount) {
            const QFileInfo item(it.key());
            entry.size = item.isFile() && !item.isSymLink() ? item.size() : -1;
            entry.folder = item.isDir() && !item.isSymLink();
            entry.mount = mount;
        }
        entry.status = entry.folder
            ? inspectFolder(it.key().mid(mountPath().size() + 1), cache, pins)
            : inspect(it.key(), cache, entry.size, pins);
    }
    return paths;
}
}

class PositronDriveOverlay : public KOverlayIconPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.kde.overlayicon.positrondrive")

public:
    PositronDriveOverlay()
    {
        refreshTimer.setInterval(3000);
        connect(&refreshTimer, &QTimer::timeout, this, [this] { refresh(true); });
        queueTimer.setSingleShot(true);
        queueTimer.setInterval(50);
        connect(&queueTimer, &QTimer::timeout, this, [this] { refresh(false); });
        connect(&watcher, &QFutureWatcher<Results>::finished, this, [this] {
            const auto results = watcher.result();
            for (auto it = results.cbegin(); it != results.cend(); ++it) {
                auto item = entries.find(it.key());
                if (item == entries.end()) {
                    continue;
                }
                const auto previous = item->observation.status;
                item->observation = it.value();
                if (previous != it->status) {
                    emit overlaysChanged(QUrl::fromLocalFile(it.key()), icons(it->status));
                }
            }
            if (!pending.isEmpty()) {
                queueTimer.start();
            }
        });
    }

    QStringList getOverlays(const QUrl &url) override
    {
        if (!url.isLocalFile()) {
            return {};
        }
        const QString path = QDir::cleanPath(url.toLocalFile());
        if (path != mountPath() && !path.startsWith(mountPath() + '/')) {
            return {};
        }

        auto item = entries.find(path);
        if (item == entries.end()) {
            if (entries.size() >= 4096) {
                const auto oldest = std::min_element(entries.begin(), entries.end(),
                    [](const Entry &left, const Entry &right) { return left.used < right.used; });
                pending.remove(oldest.key());
                entries.erase(oldest);
            }
            item = entries.insert(path, {});
            pending.insert(path);
            if (!queueTimer.isActive()) {
                queueTimer.start();
            }
            if (!refreshTimer.isActive()) {
                refreshTimer.start();
            }
        }
        item->used = ++sequence;
        return icons(item->observation.status);
    }

private:
    struct Entry {
        Observation observation;
        quint64 used = 0;
    };

    void refresh(bool all)
    {
        if (watcher.isRunning()) {
            return;
        }
        const QStringList paths = all ? entries.keys() : pending.values();
        if (!paths.isEmpty()) {
            pending.clear();
            Results observations;
            for (const auto &path : paths) {
                observations.insert(path, entries.value(path).observation);
            }
            watcher.setFuture(QtConcurrent::run(inspectPaths, std::move(observations)));
        }
    }

    QHash<QString, Entry> entries;
    QSet<QString> pending;
    quint64 sequence = 0;
    QTimer refreshTimer;
    QTimer queueTimer;
    QFutureWatcher<Results> watcher;
};

#include "overlay.moc"
