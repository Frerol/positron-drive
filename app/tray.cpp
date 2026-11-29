#include <QAction>
#include <QApplication>
#include <QCheckBox>
#include <QDesktopServices>
#include <QDialog>
#include <QDir>
#include <QFileDialog>
#include <QIcon>
#include <QLabel>
#include <QLockFile>
#include <QMenu>
#include <QPainter>
#include <QProcess>
#include <QPushButton>
#include <QSignalBlocker>
#include <QStandardPaths>
#include <QStyle>
#include <QStyleOptionButton>
#include <QStyleOptionFocusRect>
#include <QSystemTrayIcon>
#include <QTimer>
#include <QUrl>
#include <QVBoxLayout>
#include <algorithm>
#include <functional>

class Toggle final : public QCheckBox
{
public:
    explicit Toggle(const QString &text) : QCheckBox(text) {}

    QSize sizeHint() const override
    {
        const auto base = QCheckBox::sizeHint();
        return {base.width() + 28, std::max(base.height(), 32)};
    }

protected:
    bool hitButton(const QPoint &position) const override { return rect().contains(position); }

    void paintEvent(QPaintEvent *) override
    {
        QStyleOptionButton option;
        initStyleOption(&option);
        QPainter painter(this);
        painter.setRenderHint(QPainter::Antialiasing);
        QRect track = QStyle::visualRect(layoutDirection(), rect(), {2, (height() - 22) / 2, 38, 22});
        const QPalette::ColorGroup group = isEnabled() ? QPalette::Active : QPalette::Disabled;
        painter.setPen(option.palette.color(group, isChecked() ? QPalette::Highlight : QPalette::Mid));
        painter.setBrush(option.palette.color(group, isChecked() ? QPalette::Highlight : QPalette::Base));
        painter.drawRoundedRect(track, 11, 11);
        const bool atRight = isChecked() != (layoutDirection() == Qt::RightToLeft);
        painter.setPen(Qt::NoPen);
        painter.setBrush(option.palette.color(group, isChecked() ? QPalette::HighlightedText : QPalette::Text));
        painter.drawEllipse(atRight ? track.right() - 17 : track.left() + 4, track.top() + 4, 14, 14);

        option.rect = QStyle::visualRect(layoutDirection(), rect(), rect().adjusted(50, 0, 0, 0));
        style()->drawControl(QStyle::CE_CheckBoxLabel, &option, &painter, this);
        if (hasFocus()) {
            QStyleOptionFocusRect focus;
            focus.initFrom(this);
            focus.rect = rect().adjusted(0, 0, -1, -1);
            style()->drawPrimitive(QStyle::PE_FrameFocusRect, &focus, &painter, this);
        }
    }
};

class Settings final : public QDialog
{
public:
    explicit Settings(const QIcon &icon)
    {
        setWindowTitle("Proton Drive Suite");
        setWindowIcon(icon);
        setMinimumWidth(380);

        auto *layout = new QVBoxLayout(this);
        layout->setContentsMargins(20, 18, 20, 18);
        layout->setSpacing(10);
        layout->addWidget(&mounted);
        layout->addWidget(&automatic);
        layout->addSpacing(4);
        layout->addWidget(&login);
        layout->addWidget(&open);
        layout->addWidget(&release);
        feedback.setWordWrap(true);
        feedback.setVisible(false);
        layout->addWidget(&feedback);

        connect(&mounted, &QCheckBox::toggled, this, [this](bool on) {
            run(on ? "mount" : "unmount");
        });
        connect(&automatic, &QCheckBox::toggled, this, [this](bool on) {
            run(on ? "auto-on" : "auto-off");
        });
        connect(&login, &QPushButton::clicked, this, [this] { run("login"); });
        connect(&open, &QPushButton::clicked, this, [this] { openFolder(); });
        connect(&release, &QPushButton::clicked, this, [this] {
            const QString file = QFileDialog::getOpenFileName(this, "Choose a file to free from the cache",
                                                             mountPath);
            if (!file.isEmpty()) {
                run("release", {file});
            }
        });
        connect(&task, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            const QString output = QString::fromUtf8(task.readAllStandardOutput()).trimmed();
            if (code == 0 && status == QProcess::NormalExit) {
                if (action == "release") {
                    showFeedback(output);
                } else if (action == "login") {
                    showFeedback("Sign-in and drive configuration completed.");
                } else {
                    showFeedback({});
                }
            } else if (action == "login") {
                showFeedback("Sign-in or setup failed. Check your browser, keyring and secret-tool.");
            } else if (action == "release" && code == 3) {
                showFeedback("The file is open or pending upload. Close it or wait, then try again.");
            } else if (action == "release" && code == 4) {
                showFeedback("Unpin this file in Dolphin before freeing its cache.");
            } else {
                showFeedback("The action failed. Check setup, FUSE and network access. "
                             "For mount details, run journalctl --user -u protondrive-suite.service.");
            }
            action.clear();
            refresh();
        });
        connect(&task, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                action.clear();
                showFeedback("Could not start the Proton Drive controller.");
                refresh();
            }
        });
        connect(&probe, &QProcess::finished, this, [this](int code, QProcess::ExitStatus) {
            const auto state = probe.readAllStandardOutput().simplified().split(' ');
            if (!action.isEmpty()) {
                return;
            }
            known = code == 0 && state.size() == 2;
            if (known) {
                const QSignalBlocker first(&mounted);
                const QSignalBlocker second(&automatic);
                mounted.setChecked(state.at(0) == "mounted");
                automatic.setChecked(state.at(1) == "enabled");
                if (onMountStatus) {
                    onMountStatus(mounted.isChecked());
                }
            }
            updateControls();
        });
        connect(&probe, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                known = false;
                showFeedback("Could not check the Proton Drive settings.");
                updateControls();
            }
        });
        connect(&timer, &QTimer::timeout, this, [this] { refresh(); });
        timer.start(3000);
        updateControls();
        refresh();
    }

    void openFolder() const { QDesktopServices::openUrl(QUrl::fromLocalFile(mountPath)); }

    std::function<void(bool)> onMountStatus;

private:
    void refresh()
    {
        if (action.isEmpty() && probe.state() == QProcess::NotRunning) {
            probe.start(controller, {"status"});
        }
    }

    void run(const QString &name, const QStringList &arguments = {})
    {
        action = name;
        known = false;
        if (probe.state() != QProcess::NotRunning) {
            probe.kill();
        }
        updateControls();
        showFeedback(name == "login" ? "Complete sign-in in your browser." : "Updating…");
        task.start(controller, QStringList{name} + arguments);
    }

    void updateControls()
    {
        const bool idle = action.isEmpty() && known;
        mounted.setEnabled(idle);
        automatic.setEnabled(idle);
        login.setEnabled(idle && !mounted.isChecked());
        open.setEnabled(idle && mounted.isChecked());
        release.setEnabled(idle && mounted.isChecked());
    }

    void showFeedback(const QString &text)
    {
        feedback.setText(text);
        feedback.setVisible(!text.isEmpty());
    }

    const QString mountPath = QDir::homePath() + "/ProtonDrive";
    const QString controller = QDir::homePath()
        + "/.local/share/protondrive-suite/bin/protondrive-suite-control";
    Toggle mounted{"Mount Proton Drive"};
    Toggle automatic{"Mount at login"};
    QPushButton login{"Sign in and configure"};
    QPushButton open{"Open mounted folder"};
    QPushButton release{"Free cached space"};
    QLabel feedback;
    QProcess task;
    QProcess probe;
    QTimer timer;
    QString action;
    bool known = false;
};

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    app.setApplicationName("Proton Drive Suite");
    const QStringList arguments = app.arguments();
    if (arguments.size() != 2) {
        return 1;
    }

    const QString appdir = arguments.at(1);
    const QIcon icon(appdir + "/protondrive-suite.png");
    Settings window(icon);
    if (!QSystemTrayIcon::isSystemTrayAvailable()) {
        window.show();
        return app.exec();
    }

    QLockFile lock(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
                   + "/protondrive-suite-tray.lock");
    if (!lock.tryLock()) {
        return 0;
    }

    app.setQuitOnLastWindowClosed(false);
    QMenu menu;
    QSystemTrayIcon tray(icon);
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

    const auto showSettings = [&] {
        window.showNormal();
        window.raise();
        window.activateWindow();
    };
    QObject::connect(settings, &QAction::triggered, &app, showSettings);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &app, [&](auto reason) {
        if (reason == QSystemTrayIcon::Trigger) {
            showSettings();
        }
    });
    QObject::connect(open, &QAction::triggered, &window, &Settings::openFolder);
    QObject::connect(quit, &QAction::triggered, &app, &QApplication::quit);
    window.onMountStatus = [&](bool mounted) {
        status->setText(mounted ? "Drive status: mounted" : "Drive status: unmounted");
        tray.setToolTip(mounted ? "Proton Drive Suite — mounted" : "Proton Drive Suite — unmounted");
        open->setEnabled(mounted);
    };
    showSettings();
    return app.exec();
}
