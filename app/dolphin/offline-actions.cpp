#include <KAbstractFileItemActionPlugin>
#include <KFileItemListProperties>
#include <KPluginFactory>
#include <QAction>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QUrl>
#include <QWidget>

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

// Whether rclone's pin list (vfsPins/positron-drive.json, written by
// patches/vfs-pin-file.patch) protects this path, relative to the mount.
bool pinned(const QString &relative)
{
    const QString override = qEnvironmentVariable("POSITRON_DRIVE_CACHE_DIR");
    const QString cache = override.isEmpty()
        ? QDir::homePath() + "/.local/share/positron-drive/cache" : override;
    QFile file(cache + "/vfsPins/positron-drive.json");
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    return QJsonDocument::fromJson(file.readAll()).object().value(relative).toBool();
}

class PositronDriveActions : public KAbstractFileItemActionPlugin
{
    Q_OBJECT

public:
    explicit PositronDriveActions(QObject *parent, const QVariantList &)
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
        // The controller does the work and shows the result as a notification;
        // it runs detached so Dolphin never waits for the download.
        connect(action, &QAction::triggered, action, [path](bool keep) {
            QProcess::startDetached(QDir::homePath() + "/.local/share/positron-drive/bin/positron-drive-control",
                                    {keep ? "pin" : "unpin", "--notify", path});
        });
        return {action};
    }
};

K_PLUGIN_CLASS_WITH_JSON(PositronDriveActions, "offline-actions.json")
#include "offline-actions.moc"
