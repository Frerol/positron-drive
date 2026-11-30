#include <KOverlayIconPlugin>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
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
enum class Status { Hidden, Partial, Temporary, Kept };

QString mountPath() { return QDir::homePath() + "/ProtonDrive"; }

QString cachePath()
{
    const QString override = qEnvironmentVariable("POSITRON_DRIVE_CACHE_DIR");
    return override.isEmpty() ? QDir::homePath() + "/.local/share/positron-drive/cache"
                              : override;
}

QStringList icons(Status status)
{
    if (status == Status::Hidden) {
        return {};
    }
    const QString name = status == Status::Kept ? "kept.svg" : status == Status::Temporary ? "temporary.svg" : "partial.svg";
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
    if (fields.size() != 3 || fields.at(0) != "positron-drive:" || fields.at(1) != "fuse.rclone") {
        return {};
    }
    return fields.at(2);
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

struct Observation {
    QByteArray mount;
    qint64 size = -1;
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
        if (mount.isEmpty()) {
            entry = {};
            continue;
        }
        if (entry.mount != mount) {
            const QFileInfo item(it.key());
            entry.size = item.isFile() && !item.isSymLink() ? item.size() : -1;
            entry.mount = mount;
        }
        entry.status = inspect(it.key(), cache, entry.size, pins);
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
        if (!path.startsWith(mountPath() + '/')) {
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
