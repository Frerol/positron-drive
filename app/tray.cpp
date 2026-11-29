#include <QAction>
#include <QApplication>
#include <QCheckBox>
#include <QComboBox>
#include <QDesktopServices>
#include <QDialog>
#include <QDir>
#include <QFileDialog>
#include <QFile>
#include <QFileInfo>
#include <QHBoxLayout>
#include <QHash>
#include <QIcon>
#include <QLabel>
#include <QLockFile>
#include <QMenu>
#include <QMessageBox>
#include <QPainter>
#include <QProcess>
#include <QPushButton>
#include <QSaveFile>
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

// Loads every rendered size of the app icon so the tray and window decorations
// get a sharp pixmap instead of a scaled-down 256 px image.
QIcon appIcon(const QString &appdir)
{
    QIcon icon;
    const QString themeDir = appdir + "/usr/share/icons/hicolor";
    for (const int size : {16, 22, 24, 32, 48, 64, 128, 256}) {
        const QString file = QString("%1/%2x%2/apps/protondrive-suite.png").arg(themeDir).arg(size);
        if (QFileInfo::exists(file)) {
            icon.addFile(file, QSize(size, size));
        }
    }
    if (icon.isNull()) {
        icon.addFile(appdir + "/protondrive-suite.png");
    }
    return icon;
}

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

// Interface language. The choice is shared with the controller, the fallback menu and
// the Dolphin integration through one file; see docs/architecture.md, "Interface language".
namespace language {
QString settingPath()
{
    QString config = qEnvironmentVariable("XDG_CONFIG_HOME");
    if (!QDir::isAbsolutePath(config)) {
        config = QDir::homePath() + "/.config";
    }
    return config + "/protondrive-suite/language";
}

// The saved choice: "en", "pt_BR", or "system" to follow the system locale.
QString saved()
{
    QFile file(settingPath());
    if (!file.open(QIODevice::ReadOnly)) {
        return "system";
    }
    const QString choice = QString::fromUtf8(file.readLine()).trimmed();
    return choice == "en" || choice == "pt_BR" ? choice : QString("system");
}

QString fromEnvironment()
{
    for (const char *name : {"LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"}) {
        const QString value = qEnvironmentVariable(name).section(':', 0, 0);
        if (!value.isEmpty()) {
            return value.startsWith("pt") ? "pt_BR" : "en";
        }
    }
    return "en";
}

QString effective(const QString &choice) { return choice == "system" ? fromEnvironment() : choice; }

bool save(const QString &choice)
{
    const QString path = settingPath();
    if (choice == "system") {
        return !QFileInfo::exists(path) || QFile::remove(path);
    }
    if (!QDir().mkpath(QFileInfo(path).path())) {
        return false;
    }
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(choice.toUtf8() + '\n') > 0 && file.commit();
}

QString current = "en";
}

// Returns the text for the current language, choosing the singular or plural
// English key by count and filling in %1.
QString ui(const char *one, const char *many, int count);

// Returns the text for the current language. English text is the key; a missing
// translation falls back to English.
QString ui(const char *english)
{
    static const QHash<QString, QString> portuguese{
        {"Mount Proton Drive", "Montar o Proton Drive"},
        {"Mount at login", "Montar ao iniciar a sessão"},
        {"Sign in and configure", "Entrar e configurar"},
        {"Open mounted folder", "Abrir pasta montada"},
        {"Free cached space", "Liberar espaço do cache"},
        {"Language", "Idioma"},
        {"System default", "Padrão do sistema"},
        {"Choose a file to free from the cache", "Escolha um arquivo para liberar do cache"},
        {"Sign-in and drive configuration completed.", "Login e configuração do drive concluídos."},
        {"Sign-in or setup failed. Check your browser, keyring and secret-tool.",
         "Falha no login ou na configuração. Verifique o navegador, o chaveiro e o secret-tool."},
        {"The file is open or pending upload. Close it or wait, then try again.",
         "O arquivo está aberto ou aguardando envio. Feche-o ou aguarde e tente novamente."},
        {"Turn off \"Keep in cache\" in Dolphin before freeing this file.",
         "Desmarque \"Manter no cache\" no Dolphin antes de liberar este arquivo."},
        {"The action failed. Check setup, FUSE and network access. "
         "For mount details, run journalctl --user -u protondrive-suite.service.",
         "A ação falhou. Verifique a configuração, o FUSE e a conexão. "
         "Para detalhes da montagem, execute journalctl --user -u protondrive-suite.service."},
        {"Could not start the Proton Drive controller.", "Não foi possível iniciar o controlador do Proton Drive."},
        {"Could not check the Proton Drive settings.", "Não foi possível verificar as configurações do Proton Drive."},
        {"Could not save the language setting.", "Não foi possível salvar a preferência de idioma."},
        {"Complete sign-in in your browser.", "Conclua o login no navegador."},
        {"Updating…", "Atualizando…"},
        {"Drive status: checking", "Status do drive: verificando"},
        {"Drive status: mounted", "Status do drive: montado"},
        {"Drive status: unmounted", "Status do drive: desmontado"},
        {"Settings", "Configurações"},
        {"Uploading 1 file…", "Enviando 1 arquivo…"},
        {"Uploading %1 files…", "Enviando %1 arquivos…"},
        {"Drive status: mounted, uploading 1 file", "Status do drive: montado, enviando 1 arquivo"},
        {"Drive status: mounted, uploading %1 files", "Status do drive: montado, enviando %1 arquivos"},
        {"Proton Drive Suite — uploading 1 file", "Proton Drive Suite — enviando 1 arquivo"},
        {"Proton Drive Suite — uploading %1 files", "Proton Drive Suite — enviando %1 arquivos"},
        {"1 file is still waiting to be uploaded. If you unmount now, it will be uploaded the next time you mount the drive.",
         "1 arquivo ainda aguarda envio. Se desmontar agora, ele será enviado na próxima vez que você montar o drive."},
        {"%1 files are still waiting to be uploaded. If you unmount now, they will be uploaded the next time you mount the drive.",
         "%1 arquivos ainda aguardam envio. Se desmontar agora, eles serão enviados na próxima vez que você montar o drive."},
        {"Unmount anyway", "Desmontar mesmo assim"},
        {"Keep mounted", "Manter montado"},
        {"Quit tray", "Sair da bandeja"},
        {"Proton Drive Suite — mounted", "Proton Drive Suite — montado"},
        {"Proton Drive Suite — unmounted", "Proton Drive Suite — desmontado"},
    };
    const QString key = QString::fromUtf8(english);
    return language::current == "pt_BR" ? portuguese.value(key, key) : key;
}

QString ui(const char *one, const char *many, int count)
{
    return count == 1 ? ui(one) : ui(many).arg(count);
}

class Settings final : public QDialog
{
public:
    explicit Settings(const QIcon &icon)
    {
        language::current = language::effective(language::saved());
        setWindowTitle("Proton Drive Suite");
        setWindowIcon(icon);
        setMinimumWidth(380);
        mounted.setObjectName("mount");
        automatic.setObjectName("automatic");
        languageChoice.setObjectName("language");

        auto *layout = new QVBoxLayout(this);
        layout->setContentsMargins(20, 18, 20, 18);
        layout->setSpacing(10);
        layout->addWidget(&mounted);
        layout->addWidget(&automatic);
        uploadStatus.setVisible(false);
        layout->addWidget(&uploadStatus);
        layout->addSpacing(4);
        layout->addWidget(&login);
        layout->addWidget(&open);
        layout->addWidget(&release);
        layout->addSpacing(4);
        auto *languageRow = new QHBoxLayout;
        languageRow->addWidget(&languageLabel);
        languageRow->addWidget(&languageChoice, 1);
        layout->addLayout(languageRow);
        feedback.setWordWrap(true);
        feedback.setVisible(false);
        layout->addWidget(&feedback);

        languageChoice.addItem(QString{}, "system");
        languageChoice.addItem("English", "en");
        languageChoice.addItem("Português (Brasil)", "pt_BR");
        languageChoice.setCurrentIndex(languageChoice.findData(language::saved()));
        languageLabel.setBuddy(&languageChoice);
        retranslate();

        connect(&languageChoice, &QComboBox::currentIndexChanged, this, [this] {
            const QString choice = languageChoice.currentData().toString();
            if (!language::save(choice)) {
                const QSignalBlocker blocker(&languageChoice);
                languageChoice.setCurrentIndex(languageChoice.findData(language::saved()));
                showFeedback(ui("Could not save the language setting."));
                return;
            }
            language::current = language::effective(choice);
            showFeedback({});
            retranslate();
            if (onLanguageChanged) {
                onLanguageChanged();
            }
        });
        connect(&mounted, &QCheckBox::toggled, this, [this](bool on) {
            run(on ? "mount" : "unmount");
        });
        connect(&automatic, &QCheckBox::toggled, this, [this](bool on) {
            run(on ? "auto-on" : "auto-off");
        });
        connect(&login, &QPushButton::clicked, this, [this] { run("login"); });
        connect(&open, &QPushButton::clicked, this, [this] { openFolder(); });
        connect(&release, &QPushButton::clicked, this, [this] {
            const QString file = QFileDialog::getOpenFileName(this, ui("Choose a file to free from the cache"),
                                                             mountPath);
            if (!file.isEmpty()) {
                run("release", {file});
            }
        });
        connect(&task, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            const QString output = QString::fromUtf8(task.readAllStandardOutput()).trimmed();
            if (action == "unmount" && code == 5 && status == QProcess::NormalExit) {
                action.clear();
                showFeedback({});
                if (confirmUnmount(output.toInt())) {
                    run("unmount", {"--force"});
                } else {
                    refresh();
                }
                return;
            }
            if (code == 0 && status == QProcess::NormalExit) {
                if (action == "release") {
                    showFeedback(output); // already in the interface language
                } else if (action == "login") {
                    showFeedback(ui("Sign-in and drive configuration completed."));
                } else {
                    showFeedback({});
                }
            } else if (action == "login") {
                showFeedback(ui("Sign-in or setup failed. Check your browser, keyring and secret-tool."));
            } else if (action == "release" && code == 3) {
                showFeedback(ui("The file is open or pending upload. Close it or wait, then try again."));
            } else if (action == "release" && code == 4) {
                showFeedback(ui("Turn off \"Keep in cache\" in Dolphin before freeing this file."));
            } else {
                showFeedback(ui("The action failed. Check setup, FUSE and network access. "
                                "For mount details, run journalctl --user -u protondrive-suite.service."));
            }
            action.clear();
            refresh();
        });
        connect(&task, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                action.clear();
                showFeedback(ui("Could not start the Proton Drive controller."));
                refresh();
            }
        });
        connect(&probe, &QProcess::finished, this, [this](int code, QProcess::ExitStatus) {
            const auto state = probe.readAllStandardOutput().simplified().split(' ');
            if (!action.isEmpty()) {
                return;
            }
            known = code == 0 && (state.size() == 2 || state.size() == 3);
            if (known) {
                const QSignalBlocker first(&mounted);
                const QSignalBlocker second(&automatic);
                mounted.setChecked(state.at(0) == "mounted");
                automatic.setChecked(state.at(1) == "enabled");
                uploads = state.size() == 3 ? std::max(0, state.at(2).toInt()) : 0;
                showUploads();
                if (onStatus) {
                    onStatus(mounted.isChecked(), uploads);
                }
            }
            updateControls();
        });
        connect(&probe, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                known = false;
                showFeedback(ui("Could not check the Proton Drive settings."));
                updateControls();
            }
        });
        connect(&timer, &QTimer::timeout, this, [this] { refresh(); });
        timer.start(3000);
        updateControls();
        refresh();
    }

    void openFolder() const { QDesktopServices::openUrl(QUrl::fromLocalFile(mountPath)); }

    std::function<void(bool mounted, int uploads)> onStatus;
    std::function<void()> onLanguageChanged;

private:
    // Asks whether to unmount while files still wait to be uploaded.
    bool confirmUnmount(int count)
    {
        QMessageBox question(QMessageBox::Warning, "Proton Drive Suite",
                             ui("1 file is still waiting to be uploaded. If you unmount now, it will be uploaded "
                                "the next time you mount the drive.",
                                "%1 files are still waiting to be uploaded. If you unmount now, they will be "
                                "uploaded the next time you mount the drive.",
                                count),
                             QMessageBox::NoButton, this);
        question.setObjectName("uploadsQuestion");
        QPushButton *unmount = question.addButton(ui("Unmount anyway"), QMessageBox::DestructiveRole);
        question.setDefaultButton(question.addButton(ui("Keep mounted"), QMessageBox::RejectRole));
        question.exec();
        return question.clickedButton() == unmount;
    }

    void showUploads()
    {
        uploadStatus.setText(ui("Uploading 1 file…", "Uploading %1 files…", uploads));
        uploadStatus.setVisible(mounted.isChecked() && uploads > 0);
    }

    void retranslate()
    {
        showUploads();
        mounted.setText(ui("Mount Proton Drive"));
        automatic.setText(ui("Mount at login"));
        login.setText(ui("Sign in and configure"));
        open.setText(ui("Open mounted folder"));
        release.setText(ui("Free cached space"));
        languageLabel.setText(ui("Language"));
        languageChoice.setItemText(0, ui("System default"));
    }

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
        showFeedback(name == "login" ? ui("Complete sign-in in your browser.") : ui("Updating…"));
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
    Toggle mounted{QString{}};
    Toggle automatic{QString{}};
    QPushButton login;
    QPushButton open;
    QPushButton release;
    QLabel languageLabel;
    QComboBox languageChoice;
    QLabel uploadStatus;
    QLabel feedback;
    QProcess task;
    QProcess probe;
    QTimer timer;
    QString action;
    bool known = false;
    int uploads = 0;
};

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    app.setApplicationName("Proton Drive Suite");
    const QStringList arguments = app.arguments();
    if (arguments.size() != 2) {
        return 1;
    }

    const QIcon icon = appIcon(arguments.at(1));
    app.setWindowIcon(icon);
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
    QAction *status = menu.addAction(QString{});
    status->setEnabled(false);
    menu.addSeparator();
    QAction *settings = menu.addAction(QString{});
    QAction *open = menu.addAction(QString{});
    open->setEnabled(false);
    menu.addSeparator();
    QAction *quit = menu.addAction(QString{});
    tray.setContextMenu(&menu);

    int mountState = -1; // -1 unknown, 0 unmounted, 1 mounted
    int uploads = 0;
    const auto retranslate = [&] {
        if (mountState == 1 && uploads > 0) {
            status->setText(ui("Drive status: mounted, uploading 1 file",
                               "Drive status: mounted, uploading %1 files", uploads));
            tray.setToolTip(ui("Proton Drive Suite — uploading 1 file",
                               "Proton Drive Suite — uploading %1 files", uploads));
        } else {
            status->setText(mountState < 0 ? ui("Drive status: checking")
                            : mountState ? ui("Drive status: mounted")
                                         : ui("Drive status: unmounted"));
            tray.setToolTip(mountState < 0 ? QString("Proton Drive Suite")
                            : mountState ? ui("Proton Drive Suite — mounted")
                                         : ui("Proton Drive Suite — unmounted"));
        }
        settings->setText(ui("Settings"));
        open->setText(ui("Open mounted folder"));
        quit->setText(ui("Quit tray"));
    };
    retranslate();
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
    window.onStatus = [&](bool mounted, int pending) {
        mountState = mounted ? 1 : 0;
        uploads = pending;
        open->setEnabled(mounted);
        retranslate();
    };
    window.onLanguageChanged = retranslate;
    showSettings();
    return app.exec();
}
