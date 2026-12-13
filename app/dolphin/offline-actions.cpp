#include <KAbstractFileItemActionPlugin>
#include <KFileItem>
#include <KFileItemListProperties>
#include <KPluginFactory>
#include <QAction>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QUrl>
#include <QWidget>
#include <QtConcurrentRun>

#include <algorithm>

namespace {
// Same rule as language::effective() in app/tray.cpp and ui_language in the controller.
bool portuguese()
{
    QString config = qEnvironmentVariable("XDG_CONFIG_HOME");
    if (!config.startsWith('/')) {
        config = QDir::homePath() + "/.config";
    }
    QFile file(config + "/positron-drive/language");
    if (file.open(QIODevice::ReadOnly)) {
        static const QRegularExpression choicePattern(R"(\A[ \t]*(en|pt_BR)[ \t]*\n?\z)");
        const QString choice = choicePattern.match(QString::fromLatin1(file.readLine())).captured(1);
        if (!choice.isEmpty()) {
            return choice == "pt_BR";
        }
    }
    for (const char *name : {"LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"}) {
        QString value = qEnvironmentVariable(name);
        if (qstrcmp(name, "LANGUAGE") == 0) {
            value = value.section(':', 0, 0);
        }
        if (!value.isEmpty()) {
            return value.startsWith("pt");
        }
    }
    return false;
}
}

QString cachePath()
{
    const QString override = qEnvironmentVariable("POSITRON_DRIVE_CACHE_DIR");
    return override.isEmpty() ? QDir::homePath() + "/.local/share/positron-drive/cache" : override;
}

bool allPinned(const QStringList &paths, qsizetype mountLength)
{
    const QString cache = cachePath();
    QFile file(cache + "/vfsPins/positron-drive.json");
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    const auto pins = QJsonDocument::fromJson(file.readAll()).object();
    return std::all_of(paths.cbegin(), paths.cend(), [&](const QString &path) {
        return pins.value(path.mid(mountLength)).toBool();
    });
}

// Whether the cache folder holds content for at least one selected file. It
// reads only the app's cache, never the mount and never rclone, as the badges
// do; whether the copy is complete does not matter for freeing it.
bool anyCached(const QStringList &paths, qsizetype mountLength)
{
    const QString root = cachePath() + "/vfs/positron-drive/";
    return std::any_of(paths.cbegin(), paths.cend(), [&](const QString &path) {
        const QFileInfo data(root + path.mid(mountLength));
        return data.isFile() && !data.isSymLink();
    });
}

class PositronDriveActions : public KAbstractFileItemActionPlugin
{
    Q_OBJECT

public:
    explicit PositronDriveActions(QObject *parent, const QVariantList &)
        : KAbstractFileItemActionPlugin(parent) {}

    QList<QAction *> actions(const KFileItemListProperties &items, QWidget *parent) override
    {
        const auto selection = items.items();
        if (selection.isEmpty()) {
            return {};
        }

        const QString mount = QDir::homePath() + "/ProtonDrive/";
        QStringList paths;
        for (const auto &item : selection) {
            const auto url = item.url();
            if (!url.isLocalFile()) {
                return {};
            }
            const auto path = QDir::cleanPath(url.toLocalFile());
            if (!path.startsWith(mount) || item.isLink() || !item.isRegularFile()) {
                return {};
            }
            paths.append(path);
        }

        auto *action = new QAction(portuguese() ? "Manter no cache" : "Keep in cache", parent);
        action->setCheckable(true);
        action->setEnabled(false);
        auto *watcher = new QFutureWatcher<bool>(action);
        connect(watcher, &QFutureWatcher<bool>::finished, action, [action, watcher] {
            action->setChecked(watcher->result());
            action->setEnabled(true);
            watcher->deleteLater();
        });
        watcher->setFuture(QtConcurrent::run(allPinned, paths, mount.size()));
        // The controller does the work and shows the result as a notification;
        // it runs detached so Dolphin never waits for the download.
        const QString control = QDir::homePath() + "/.local/share/positron-drive/bin/positron-drive-control";
        connect(action, &QAction::triggered, action, [paths, control](bool keep) {
            QStringList args{keep ? "pin" : "unpin", "--notify"};
            args.append(paths);
            QProcess::startDetached(control, args);
        });

        // Freeing frees kept files too, so it does not depend on the pin list:
        // it is offered as soon as the cache holds content for one of them.
        auto *release = new QAction(portuguese() ? "Liberar espaço do cache" : "Free cached space", parent);
        release->setEnabled(false);
        auto *freeWatcher = new QFutureWatcher<bool>(release);
        connect(freeWatcher, &QFutureWatcher<bool>::finished, release, [release, freeWatcher] {
            release->setEnabled(freeWatcher->result());
            freeWatcher->deleteLater();
        });
        freeWatcher->setFuture(QtConcurrent::run(anyCached, paths, mount.size()));
        connect(release, &QAction::triggered, release, [paths, control] {
            QStringList args{"release", "--notify"};
            args.append(paths);
            QProcess::startDetached(control, args);
        });
        return {action, release};
    }
};

K_PLUGIN_CLASS_WITH_JSON(PositronDriveActions, "offline-actions.json")
#include "offline-actions.moc"
