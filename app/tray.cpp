#include <QAction>
#include <QApplication>
#include <QDesktopServices>
#include <QDir>
#include <QIcon>
#include <QLockFile>
#include <QMenu>
#include <QProcess>
#include <QStandardPaths>
#include <QSystemTrayIcon>
#include <QTimer>
#include <QUrl>

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    app.setApplicationName("Proton Drive Suite");
    app.setQuitOnLastWindowClosed(false);

    const QStringList arguments = app.arguments();
    if (arguments.contains("--available")) {
        return QSystemTrayIcon::isSystemTrayAvailable() ? 0 : 1;
    }
    if (arguments.size() != 2 || !QSystemTrayIcon::isSystemTrayAvailable()) {
        return 1;
    }

    const QString appdir = arguments.at(1);
    QLockFile lock(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
                   + "/protondrive-suite-tray.lock");
    if (!lock.tryLock()) {
        return 0;
    }

    QSystemTrayIcon tray(QIcon(appdir + "/protondrive-suite.png"));
    QMenu menu;
    QAction *status = menu.addAction("Drive status: checking");
    status->setEnabled(false);
    menu.addSeparator();
    QAction *settings = menu.addAction("Settings");
    QAction *open = menu.addAction("Open mounted folder");
    open->setEnabled(false);
    menu.addSeparator();
    QAction *quit = menu.addAction("Quit tray");
    tray.setContextMenu(&menu);
    tray.setToolTip("Proton Drive Suite");
    tray.show();

    QProcess settingsProcess;
    const auto showSettings = [&] {
        if (settingsProcess.state() == QProcess::NotRunning) {
            settingsProcess.start(appdir + "/AppRun", {"--settings"});
        }
    };
    QObject::connect(settings, &QAction::triggered, &app, showSettings);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &app, [&](auto reason) {
        if (reason == QSystemTrayIcon::Trigger) {
            showSettings();
        }
    });
    const QString mount = QDir::homePath() + "/ProtonDrive";
    QObject::connect(open, &QAction::triggered, &app, [&] {
        QDesktopServices::openUrl(QUrl::fromLocalFile(mount));
    });
    QObject::connect(quit, &QAction::triggered, &app, &QApplication::quit);

    QProcess check;
    const auto checkMount = [&] {
        if (check.state() == QProcess::NotRunning) {
            check.start("findmnt", {"-nr", "-o", "SOURCE", "--mountpoint", mount});
        }
    };
    QObject::connect(&check, &QProcess::finished, &app, [&](int code, QProcess::ExitStatus) {
        const bool mounted = code == 0 && check.readAllStandardOutput().trimmed() == "protondrive-suite:";
        status->setText(mounted ? "Drive status: mounted" : "Drive status: unmounted");
        tray.setToolTip(mounted ? "Proton Drive Suite — mounted" : "Proton Drive Suite — unmounted");
        open->setEnabled(mounted);
    });
    QTimer timer;
    QObject::connect(&timer, &QTimer::timeout, &app, checkMount);
    timer.start(3000);
    checkMount();
    showSettings();
    return app.exec();
}
