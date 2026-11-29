#include <KAbstractFileItemActionPlugin>
#include <KFileItemListProperties>
#include <KPluginFactory>
#include <QAction>
#include <QDir>
#include <QFile>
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

        const QString path = QDir::cleanPath(urls.front().toLocalFile());
        if (!path.startsWith(QDir::homePath() + "/ProtonDrive/")) {
            return {};
        }

        const auto makeAction = [&](const QString &label, const char *operation) {
            auto *action = new QAction(label, parent);
            connect(action, &QAction::triggered, action, [path, operation] {
                QProcess::startDetached(QDir::homePath() + "/.local/bin/protondrive-dolphin-pin",
                                        {QString::fromLatin1(operation), path});
            });
            return action;
        };
        const bool pt = portuguese();
        return {makeAction(pt ? "Manter no cache" : "Keep in cache", "pin"),
                makeAction(pt ? "Deixar de manter no cache" : "Stop keeping in cache", "unpin")};
    }
};

K_PLUGIN_CLASS_WITH_JSON(ProtonDriveActions, "offline-actions.json")
#include "offline-actions.moc"
