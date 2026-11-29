#include <KAbstractFileItemActionPlugin>
#include <KFileItemListProperties>
#include <KPluginFactory>
#include <QAction>
#include <QDir>
#include <QProcess>
#include <QUrl>
#include <QWidget>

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
        return {makeAction("Manter no cache", "pin"), makeAction("Deixar de manter no cache", "unpin")};
    }
};

K_PLUGIN_CLASS_WITH_JSON(ProtonDriveActions, "offline-actions.json")
#include "offline-actions.moc"
