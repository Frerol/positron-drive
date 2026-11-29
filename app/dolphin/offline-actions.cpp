#include <KAbstractFileItemActionPlugin>
#include <KFileItemListProperties>
#include <KPluginFactory>
#include <QAction>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QUrl>
#include <QWidget>

namespace {
// Same rule as language::effective() in app/tray.cpp and ui_language in the controller.
bool portuguese()
{
    QString config = qEnvironmentVariable("XDG_CONFIG_HOME");
    if (!QDir::isAbsolutePath(config)) {
        config = QDir::homePath() + "/.config";
    }
    QFile file(config + "/protondrive-suite/language");
    if (file.open(QIODevice::ReadOnly)) {
        const QByteArray choice = file.readLine().trimmed();
        if (choice == "en" || choice == "pt_BR") {
            return choice == "pt_BR";
        }
    }
    for (const char *name : {"LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"}) {
        const QString value = qEnvironmentVariable(name).section(':', 0, 0);
        if (!value.isEmpty()) {
            return value.startsWith("pt");
        }
    }
    return false;
}
}

// Whether rclone's pin list (vfsPins/protondrive-suite.json, written by
// patches/vfs-pin-file.patch) protects this path, relative to the mount.
bool pinned(const QString &relative)
{
    const QString override = qEnvironmentVariable("PROTONDRIVE_SUITE_CACHE_DIR");
    const QString cache = override.isEmpty()
        ? QDir::homePath() + "/.local/share/protondrive-suite/cache" : override;
    QFile file(cache + "/vfsPins/protondrive-suite.json");
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    return QJsonDocument::fromJson(file.readAll()).object().value(relative).toBool();
}

class ProtonDriveActions : public KAbstractFileItemActionPlugin
{
    Q_OBJECT

public:
    explicit ProtonDriveActions(QObject *parent, const QVariantList &)
        : KAbstractFileItemActionPlugin(parent) {}

    QList<QAction *> actions(const KFileItemListProperties &items, QWidget *parent) override
    {
        const auto urls = items.urlList();
        if (!items.isFile() || urls.size() != 1 || !urls.front().isLocalFile()) {
            return {};
        }

        const QString mount = QDir::homePath() + "/ProtonDrive/";
        const QString path = QDir::cleanPath(urls.front().toLocalFile());
        if (!path.startsWith(mount)) {
            return {};
        }

        // One switch: checked while the file is kept in the cache.
        auto *action = new QAction(portuguese() ? "Manter no cache" : "Keep in cache", parent);
        action->setCheckable(true);
        action->setChecked(pinned(path.mid(mount.size())));
        connect(action, &QAction::triggered, action, [path](bool keep) {
            QProcess::startDetached(QDir::homePath() + "/.local/bin/protondrive-dolphin-pin",
                                    {keep ? "pin" : "unpin", path});
        });
        return {action};
    }
};

K_PLUGIN_CLASS_WITH_JSON(ProtonDriveActions, "offline-actions.json")
#include "offline-actions.moc"
