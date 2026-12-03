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
#include <QLocale>
#include <QCloseEvent>
#include <QFileSystemWatcher>
#include <QPalette>
#include <QStyleHints>
#include <QMenu>
#include <QMessageBox>
#include <QPainter>
#include <QProcess>
#include <QRegularExpression>
#include <QPushButton>
#include <QSaveFile>
#include <QScopedValueRollback>
#include <QSignalBlocker>
#include <QStandardPaths>
#include <QStyle>
#include <QStyleOptionButton>
#include <QStyleOptionFocusRect>
#include <QSystemTrayIcon>
#include <QTimer>
#include <QUrl>
#include <QVBoxLayout>
#include <QSocketNotifier>
#include <algorithm>
#include <cerrno>
#include <csignal>
#include <functional>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>

#ifndef POSITRON_DRIVE_VERSION
#define POSITRON_DRIVE_VERSION "dev"
#endif

// Loads every rendered size of the app icon so the tray and window decorations
// get a sharp pixmap instead of a scaled-down 256 px image.
// Loads an icon rendered at build time. "positron-drive" is the colour app
// icon; "positron-drive-tray-light" and "-dark" are the monochrome tray icons.
QIcon appIcon(const QString &appdir, const QString &name = "positron-drive")
{
    QIcon icon;
    const QString themeDir = appdir + "/usr/share/icons/hicolor";
    for (const int size : {16, 22, 24, 32, 48, 64, 128, 256}) {
        const QString file = QString("%1/%2x%2/apps/%3.png").arg(themeDir).arg(size).arg(name);
        if (QFileInfo::exists(file)) {
            icon.addFile(file, QSize(size, size));
        }
    }
    if (icon.isNull() && name == "positron-drive") {
        icon.addFile(appdir + "/positron-drive.png");
    }
    return icon;
}

// Whether the desktop uses a dark colour scheme, so the tray shows the light
// monochrome icon. Falls back to the palette when Qt cannot tell.
bool darkScheme()
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    const Qt::ColorScheme scheme = QGuiApplication::styleHints()->colorScheme();
    if (scheme != Qt::ColorScheme::Unknown) {
        return scheme == Qt::ColorScheme::Dark;
    }
#endif
    const QPalette palette = QGuiApplication::palette();
    return palette.color(QPalette::WindowText).lightness() > palette.color(QPalette::Window).lightness();
}

// The monochrome tray icon for the current colour scheme, or the colour icon
// when the tray icons are missing.
QIcon trayIcon(const QString &appdir)
{
    const QIcon icon = appIcon(appdir, darkScheme() ? "positron-drive-tray-dark" : "positron-drive-tray-light");
    return icon.isNull() ? appIcon(appdir) : icon;
}

// Calls onExit once when process pid has ended (at once if it already has),
// so the app can end with the AppImage process that started it. Uses a pidfd,
// which becomes readable when the process exits; where the kernel has none,
// checks every 2 s.
void watchExit(pid_t pid, QObject *context, std::function<void()> onExit)
{
    auto done = std::make_shared<bool>(false);
    auto finish = [done, onExit] {
        if (!*done) {
            *done = true;
            onExit();
        }
    };
#ifdef SYS_pidfd_open
    const int pidfd = static_cast<int>(syscall(SYS_pidfd_open, pid, 0));
    if (pidfd >= 0) {
        auto *notifier = new QSocketNotifier(pidfd, QSocketNotifier::Read, context);
        QObject::connect(notifier, &QSocketNotifier::activated, context, [notifier, pidfd, finish] {
            notifier->setEnabled(false);
            close(pidfd);
            finish();
        });
        return;
    }
#endif
    if (kill(pid, 0) != 0 && errno == ESRCH) {
        QTimer::singleShot(0, context, finish);
        return;
    }
    auto *timer = new QTimer(context);
    QObject::connect(timer, &QTimer::timeout, context, [timer, pid, finish] {
        if (kill(pid, 0) != 0 && errno == ESRCH) {
            timer->stop();
            finish();
        }
    });
    timer->start(2000);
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
    if (!config.startsWith('/')) {
        config = QDir::homePath() + "/.config";
    }
    return config + "/positron-drive/language";
}

// The saved choice: "en", "pt_BR", or "system" to follow the system locale.
QString saved()
{
    QFile file(settingPath());
    if (!file.open(QIODevice::ReadOnly)) {
        return "system";
    }
    static const QRegularExpression choicePattern(R"(\A[ \t]*(en|pt_BR)[ \t]*\n?\z)");
    const QString choice = choicePattern.match(QString::fromLatin1(file.readLine())).captured(1);
    return choice.isEmpty() ? QString("system") : choice;
}

QString fromEnvironment()
{
    for (const char *name : {"LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"}) {
        QString value = qEnvironmentVariable(name);
        if (qstrcmp(name, "LANGUAGE") == 0) {
            value = value.section(':', 0, 0);
        }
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
        {"Open at login", "Abrir ao iniciar a sessão"},
        {"Dolphin integration", "Integração com o Dolphin"},
        {"Log out and back in once so that Dolphin loads the Positron Drive integration.",
         "Saia e entre na sessão uma vez para que o Dolphin carregue a integração do Positron Drive."},
        {"Sign in and configure", "Entrar e configurar"},
        {"This is a third-party application not officially supported by Proton.",
         "Este é um aplicativo de terceiros, sem suporte oficial do Proton."},
        {"Open mounted folder", "Abrir pasta montada"},
        {"Free cached space", "Liberar espaço do cache"},
        {"Language", "Idioma"},
        {"Cache limit", "Limite do cache"},
        {"No limit", "Sem limite"},
        {"Cache: %1 in use (%2 kept)", "Cache: %1 em uso (%2 mantidos)"},
        {"Kept files use more space than this limit. Turn off \"Keep in cache\" for some of them first.",
         "Os arquivos mantidos ocupam mais espaço que esse limite. Desative \"Manter no cache\" em alguns deles "
         "antes."},
        {"System default", "Padrão do sistema"},
        {"Choose a file to free from the cache", "Escolha um arquivo para liberar do cache"},
        {"Sign-in and drive configuration completed.", "Login e configuração do drive concluídos."},
        {"Sign-in or setup failed. Check your browser, keyring and secret-tool.",
         "Falha no login ou na configuração. Verifique o navegador, o chaveiro e o secret-tool."},
        {"The file is open or pending upload. Close it or wait, then try again.",
         "O arquivo está aberto ou aguardando envio. Feche-o ou aguarde e tente novamente."},
        {"Turn off \"Keep in cache\" in Dolphin before freeing this file.",
         "Desmarque \"Manter no cache\" no Dolphin antes de liberar este arquivo."},
        {"Open Positron Drive to mount the drive. It stays mounted while the app is open.",
         "Abra o Positron Drive para montar o drive. Ele fica montado enquanto o app estiver aberto."},
        {"The action failed. Check setup, FUSE and network access. "
         "For mount details, run journalctl --user -u positron-drive.service.",
         "A ação falhou. Verifique a configuração, o FUSE e a conexão. "
         "Para detalhes da montagem, execute journalctl --user -u positron-drive.service."},
        {"Could not start the Positron Drive controller.", "Não foi possível iniciar o controlador do Positron Drive."},
        {"Could not check the Positron Drive settings.", "Não foi possível verificar as configurações do Positron Drive."},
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
        {"Positron Drive — uploading 1 file", "Positron Drive — enviando 1 arquivo"},
        {"Positron Drive — uploading %1 files", "Positron Drive — enviando %1 arquivos"},
        {"1 file is still waiting to be uploaded. If you unmount now, it will be uploaded the next time you mount the drive.",
         "1 arquivo ainda aguarda envio. Se desmontar agora, ele será enviado na próxima vez que você montar o drive."},
        {"%1 files are still waiting to be uploaded. If you unmount now, they will be uploaded the next time you mount the drive.",
         "%1 arquivos ainda aguardam envio. Se desmontar agora, eles serão enviados na próxima vez que você montar o drive."},
        {"Unmount anyway", "Desmontar mesmo assim"},
        {"No connection to Proton Drive. The drive will mount when the connection returns.",
         "Sem conexão com o Proton Drive. O drive será montado quando a conexão voltar."},
        {"No connection to Proton Drive. Files in the cache can be opened, but changes are blocked until the connection returns.",
         "Sem conexão com o Proton Drive. Os arquivos no cache podem ser abertos, mas alterações ficam bloqueadas até a conexão voltar."},
        {"The connection to Proton Drive is back. You can change files again.",
         "A conexão com o Proton Drive voltou. Você já pode alterar arquivos."},
        {"Your Proton session has expired. Choose Sign in and configure to sign in again.",
         "Sua sessão do Proton expirou. Use Entrar e configurar para entrar novamente."},
        {"Unmount the drive before signing in again.", "Desmonte o drive antes de entrar novamente."},
        {"The drive stopped because of an error. For details, run journalctl --user -u positron-drive.service.",
         "O drive parou por causa de um erro. Para ver os detalhes, execute journalctl --user -u positron-drive.service."},
        {"The drive is no longer mounted.", "O drive não está mais montado."},
        {"The drive is mounted again.", "O drive foi montado novamente."},
        {"Drive status: no connection", "Status do drive: sem conexão"},
        {"Drive status: sign-in needed", "Status do drive: é preciso entrar novamente"},
        {"Drive status: error", "Status do drive: erro"},
        {"Positron Drive — no connection", "Positron Drive — sem conexão"},
        {"Positron Drive — sign-in needed", "Positron Drive — é preciso entrar novamente"},
        {"Positron Drive — error", "Positron Drive — erro"},
        {"Keep mounted", "Manter montado"},
        {"Quit", "Sair"},
        {"Quitting Positron Drive unmounts the drive.", "Ao sair do Positron Drive, o drive é desmontado."},
        {"Quit and unmount", "Sair e desmontar"},
        {"Cancel", "Cancelar"},
        {"The drive could not be unmounted, so Positron Drive stays open.",
         "Não foi possível desmontar o drive, então o Positron Drive continua aberto."},
        {"Positron Drive — mounted", "Positron Drive — montado"},
        {"Positron Drive — unmounted", "Positron Drive — desmontado"},
        {"About", "Sobre"},
        {"About Positron Drive", "Sobre o Positron Drive"},
        {"Mounts Proton Drive as a folder and lets you free or keep its cache one file at a time.",
         "Monta o Proton Drive como uma pasta e permite liberar ou manter o cache um arquivo por vez."},
        {"This is a third-party application not officially supported by Proton. "
         "Positron Drive is an independent project. It is not affiliated with, endorsed by or related to "
         "Posit PBC or its Positron code editor.",
         "Este é um aplicativo de terceiros, sem suporte oficial do Proton. "
         "O Positron Drive é um projeto independente, sem vínculo, endosso ou relação com a "
         "Posit PBC ou com o editor de código Positron."},
        {"Free software under the MIT license.",
         "Software livre sob a licença MIT."},
        {"If Positron Drive is useful to you, you can support it on Ko-fi:",
         "Se o Positron Drive for útil para você, apoie o projeto no Ko-fi:"},
    };
    const QString key = QString::fromUtf8(english);
    return language::current == "pt_BR" ? portuguese.value(key, key) : key;
}

QString ui(const char *one, const char *many, int count)
{
    return count == 1 ? ui(one) : ui(many).arg(count);
}

// The explanation shown for a problem reported by `control status`.
QString problemText(const QString &problem, bool mounted)
{
    if (problem == "offline") {
        if (mounted) {
            return ui("No connection to Proton Drive. Files in the cache can be opened, but changes are blocked until the connection returns.");
        }
        return ui("No connection to Proton Drive. The drive will mount when the connection returns.");
    }
    if (problem == "signin") {
        if (mounted) {
            return ui("Your Proton session has expired. Choose Sign in and configure to sign in again.")
                   + " " + ui("Unmount the drive before signing in again.");
        }
        return ui("Your Proton session has expired. Choose Sign in and configure to sign in again.");
    }
    if (problem == "failed") {
        return ui("The drive stopped because of an error. For details, run journalctl --user -u positron-drive.service.");
    }
    return {};
}

const char *const supportUrl = "https://ko-fi.com/P2S82BD7LL";

// Shows what the app is, its notices and where to support it.
void showAbout(QWidget *parent, const QIcon &icon)
{
    QMessageBox about(parent);
    about.setObjectName("about");
    about.setWindowTitle(ui("About Positron Drive"));
    about.setIconPixmap(icon.pixmap(64, 64));
    about.setTextFormat(Qt::RichText);
    about.setText(QString("<h3>Positron Drive " POSITRON_DRIVE_VERSION "</h3><p>%1</p><p>%2</p><p>%3</p><p>%4<br><a href=\"%5\">%5</a></p>")
                      .arg(ui("Mounts Proton Drive as a folder and lets you free or keep its cache one file at a time."),
                           ui("This is a third-party application not officially supported by Proton. "
                              "Positron Drive is an independent project. It is not affiliated with, endorsed by "
                              "or related to Posit PBC or its Positron code editor."),
                           ui("Free software under the MIT license."),
                           ui("If Positron Drive is useful to you, you can support it on Ko-fi:"),
                           QString(supportUrl)));
    about.setTextInteractionFlags(Qt::TextBrowserInteraction);
    about.setStandardButtons(QMessageBox::Close);
    about.exec();
}

// The tray's state colours: Breeze's positive, negative and neutral colours.
const QColor stateGreen(0x27, 0xAE, 0x60);
const QColor stateRed(0xDA, 0x44, 0x53);
const QColor stateAmber(0xF6, 0x74, 0x00);

enum class StateMark { Plus, Minus, Exclamation };

// The tray icon with its circle in colour and a mark cut out of it, so the
// panel shows through the mark as in the monochrome icon. The circle covers
// the monochrome one of the tray icons (22 px grid: centre 16.6, 5.4;
// radius 4.2), scaled to each size.
QIcon withState(const QIcon &icon, const QColor &color, StateMark mark)
{
    QIcon result;
    for (const QSize &size : icon.availableSizes()) {
        // Clearing the mark needs an alpha channel, whatever the source has.
        QImage image = icon.pixmap(size).toImage().convertToFormat(QImage::Format_ARGB32_Premultiplied);
        const qreal s = size.width() / 22.0;
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setPen(Qt::NoPen);
        painter.setBrush(color);
        painter.drawEllipse(QPointF(16.6 * s, 5.4 * s), 4.4 * s, 4.4 * s);
        painter.setCompositionMode(QPainter::CompositionMode_Clear);
        painter.setPen(QPen(Qt::black, 1.4 * s, Qt::SolidLine, Qt::RoundCap));
        if (mark == StateMark::Exclamation) {
            painter.drawLine(QPointF(16.6 * s, 3.2 * s), QPointF(16.6 * s, 5.8 * s));
            painter.drawPoint(QPointF(16.6 * s, 7.6 * s));
        } else {
            painter.drawLine(QPointF(14.5 * s, 5.4 * s), QPointF(18.7 * s, 5.4 * s));
            if (mark == StateMark::Plus) {
                painter.drawLine(QPointF(16.6 * s, 3.3 * s), QPointF(16.6 * s, 7.5 * s));
            }
        }
        painter.end();
        result.addPixmap(QPixmap::fromImage(image));
    }
    return result;
}

// The tray icon for the state `control status` reports: a green plus while
// mounted, a red minus while unmounted, an amber plus while offline and a red
// exclamation mark when the session expired or the drive failed. Until the
// first probe (mountState -1) it is the plain monochrome icon.
QIcon stateIcon(const QIcon &base, int mountState, const QString &problem)
{
    if (problem == "offline") {
        return withState(base, stateAmber, StateMark::Plus);
    }
    if (problem == "signin" || problem == "failed") {
        return withState(base, stateRed, StateMark::Exclamation);
    }
    if (mountState < 0) {
        return base;
    }
    return mountState ? withState(base, stateGreen, StateMark::Plus) : withState(base, stateRed, StateMark::Minus);
}

class Settings final : public QDialog
{
public:
    explicit Settings(const QIcon &icon) : icon(icon)
    {
        language::current = language::effective(language::saved());
        setWindowTitle("Positron Drive");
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
        dolphin.setObjectName("dolphin");
        dolphin.setVisible(false);
        layout->addWidget(&dolphin);
        dolphinHint.setObjectName("dolphinHint");
        dolphinHint.setWordWrap(true);
        dolphinHint.setVisible(false);
        layout->addWidget(&dolphinHint);
        uploadStatus.setVisible(false);
        layout->addWidget(&uploadStatus);
        problemStatus.setObjectName("problem");
        problemStatus.setWordWrap(true);
        problemStatus.setVisible(false);
        layout->addWidget(&problemStatus);
        layout->addSpacing(4);
        layout->addWidget(&login);
        thirdParty.setObjectName("thirdParty");
        thirdParty.setWordWrap(true);
        QFont noticeFont = thirdParty.font();
        if (noticeFont.pointSizeF() > 0) {
            noticeFont.setPointSizeF(noticeFont.pointSizeF() * 0.9);
        } else {
            noticeFont.setPixelSize(std::max(1, qRound(noticeFont.pixelSize() * 0.9)));
        }
        thirdParty.setFont(noticeFont);
        layout->addWidget(&thirdParty);
        layout->addWidget(&open);
        layout->addWidget(&release);
        layout->addSpacing(4);
        cacheLimit.setObjectName("cacheLimit");
        cacheUsage.setObjectName("cacheUsage");
        cacheUsage.setVisible(false);
        auto *cacheRow = new QHBoxLayout;
        cacheRow->addWidget(&cacheLimitLabel);
        cacheRow->addWidget(&cacheLimit, 1);
        layout->addLayout(cacheRow);
        layout->addWidget(&cacheUsage);
        auto *languageRow = new QHBoxLayout;
        languageRow->addWidget(&languageLabel);
        languageRow->addWidget(&languageChoice, 1);
        layout->addLayout(languageRow);
        about.setObjectName("about");
        auto *aboutRow = new QHBoxLayout;
        aboutRow->addStretch(1);
        aboutRow->addWidget(&about);
        layout->addLayout(aboutRow);
        feedback.setWordWrap(true);
        feedback.setVisible(false);
        layout->addWidget(&feedback);

        languageChoice.addItem(QString{}, "system");
        languageChoice.addItem("English", "en");
        languageChoice.addItem("Português (Brasil)", "pt_BR");
        languageChoice.setCurrentIndex(languageChoice.findData(language::saved()));
        languageLabel.setBuddy(&languageChoice);
        cacheLimit.addItem(QString{}, "off");
        for (const char *size : {"5", "10", "20", "50"}) {
            cacheLimit.addItem(QString("%1 GB").arg(size), size);
        }
        cacheLimitLabel.setBuddy(&cacheLimit);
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
        connect(&cacheLimit, &QComboBox::currentIndexChanged, this, [this] {
            run("set-cache-limit", {cacheLimit.currentData().toString()});
        });
        connect(&mounted, &QCheckBox::toggled, this, [this](bool on) {
            run(on ? "mount" : "unmount");
        });
        connect(&dolphin, &QCheckBox::toggled, this, [this](bool on) {
            run("set-dolphin", {on ? "on" : "off"});
        });
        connect(&automatic, &QCheckBox::toggled, this, [this](bool on) {
            run(on ? "auto-on" : "auto-off");
        });
        connect(&login, &QPushButton::clicked, this, [this] { run("login"); });
        connect(&open, &QPushButton::clicked, this, [this] { openFolder(); });
        connect(&about, &QPushButton::clicked, this, [this] { showAbout(this, this->icon); });
        connect(&release, &QPushButton::clicked, this, [this] {
            const QString file = QFileDialog::getOpenFileName(this, ui("Choose a file to free from the cache"),
                                                             mountPath);
            if (!file.isEmpty()) {
                run("release", {file});
            }
        });
        connect(&task, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            const QString output = QString::fromUtf8(task.readAllStandardOutput()).trimmed();
            const QString finished = action;
            const bool succeeded = code == 0 && status == QProcess::NormalExit;
            if (action == "unmount" && (code != 0 || status != QProcess::NormalExit)) {
                unmountRequested = false; // the drive stays mounted, so a later drop is unexpected
            }
            if (action == "unmount" && code == 5 && status == QProcess::NormalExit) {
                showFeedback({});
                const bool force = confirmUnmount(output.toInt());
                action.clear();
                if (force) {
                    run("unmount", {"--force"});
                } else {
                    quitAfterUnmount = false; // "Keep mounted" also keeps the app open
                    refresh();
                }
                return;
            }
            if (code == 0 && status == QProcess::NormalExit) {
                if (action == "release" || action == "set-cache-limit" || action == "set-dolphin") {
                    showFeedback(output); // already in the interface language
                } else if (action == "login") {
                    showFeedback(ui("Sign-in and drive configuration completed."));
                } else {
                    showFeedback({});
                }
            } else if (action == "login") {
                showFeedback(ui("Sign-in or setup failed. Check your browser, keyring and secret-tool."));
            } else if (action == "mount" && code == 7 && status == QProcess::NormalExit) {
                showFeedback(ui("Open Positron Drive to mount the drive. It stays mounted while the app is open."));
            } else if (action == "release" && code == 3) {
                showFeedback(ui("The file is open or pending upload. Close it or wait, then try again."));
            } else if (action == "set-cache-limit" && code == 4) {
                showFeedback(ui("Kept files use more space than this limit. Turn off \"Keep in cache\" for some "
                                "of them first."));
            } else if (action == "release" && code == 4) {
                showFeedback(ui("Turn off \"Keep in cache\" in Dolphin before freeing this file."));
            } else {
                showFeedback(ui("The action failed. Check setup, FUSE and network access. "
                                "For mount details, run journalctl --user -u positron-drive.service."));
            }
            action.clear();
            if (finished == "unmount" && quitAfterUnmount) {
                quitAfterUnmount = false;
                if (succeeded) {
                    if (onQuit) {
                        onQuit();
                    }
                    return;
                }
                showFeedback(ui("The drive could not be unmounted, so Positron Drive stays open."));
                showNormal();
                raise();
                activateWindow();
            } else if (!succeeded && !isVisible() && onAlert) {
                onAlert(feedback.text()); // for example mounting at login, with the window closed
            }
            refresh();
        });
        connect(&task, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                action.clear();
                quitAfterUnmount = false;
                showFeedback(ui("Could not start the Positron Drive controller."));
                refresh();
            }
        });
        connect(&probe, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            const auto state = probe.readAllStandardOutput().simplified().split(' ');
            if (probeObsolete) {
                probeObsolete = false;
                refresh();
                return;
            }
            if (!action.isEmpty()) {
                return;
            }
            known = status == QProcess::NormalExit && code == 0 && state.size() >= 2 && state.size() <= 4;
            if (known) {
                const QSignalBlocker first(&mounted);
                const QSignalBlocker second(&automatic);
                mounted.setChecked(state.at(0) == "mounted");
                automatic.setChecked(state.at(1) == "enabled");
                uploads = state.size() >= 3 ? std::max(0, state.at(2).toInt()) : 0;
                const QString previousProblem = problem;
                problem = state.size() == 4 ? QString::fromUtf8(state.at(3)) : QString("none");
                showUploads();
                showProblem();
                alertOnChange(previousProblem);
                if (onStatus) {
                    onStatus(mounted.isChecked(), uploads, problem);
                }
                if (cacheProbe.state() == QProcess::NotRunning) {
                    cacheProbe.start(controller, {"cache"});
                }
            }
            updateControls();
            quitIfRequested();
        });
        // "LIMIT USED PINNED"; USED and PINNED are "-" while not mounted.
        connect(&cacheProbe, &QProcess::finished, this, [this](int code, QProcess::ExitStatus) {
            const auto cache = cacheProbe.readAllStandardOutput().simplified().split(' ');
            if (!action.isEmpty() || code != 0 || cache.size() != 3) {
                return;
            }
            const QString limit = QString::fromUtf8(cache.at(0));
            int index = cacheLimit.findData(limit);
            const QSignalBlocker blocker(&cacheLimit);
            if (index < 0) { // a limit set outside the window
                cacheLimit.addItem(QString("%1 GB").arg(limit), limit);
                index = cacheLimit.count() - 1;
            }
            cacheLimit.setCurrentIndex(index);
            bool used = false;
            bool pinned = false;
            usedBytes = cache.at(1).toLongLong(&used);
            pinnedBytes = cache.at(2).toLongLong(&pinned);
            usageKnown = used && pinned;
            showCacheUsage();
            if (dolphinProbe.state() == QProcess::NotRunning) {
                dolphinProbe.start(controller, {"dolphin"});
            }
        });
        // "absent" (no Dolphin: the switch is hidden), "on" or "off".
        connect(&dolphinProbe, &QProcess::finished, this, [this](int code, QProcess::ExitStatus) {
            const QString state = QString::fromUtf8(dolphinProbe.readAllStandardOutput()).trimmed();
            if (!action.isEmpty() || code != 0) {
                return;
            }
            dolphinState = state == "on" || state == "off" ? state : QString("absent");
            const QSignalBlocker blocker(&dolphin);
            dolphin.setChecked(dolphinState == "on");
            showDolphin();
        });
        connect(&probe, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                probeObsolete = false;
                known = false;
                showFeedback(ui("Could not check the Positron Drive settings."));
                updateControls();
                if (action.isEmpty()) {
                    quitIfRequested();
                }
            }
        });
        connect(&timer, &QTimer::timeout, this, [this] { refresh(); });
        timer.start(3000);
        updateControls();
        refresh();
    }

    void openFolder() const { QDesktopServices::openUrl(QUrl::fromLocalFile(mountPath)); }

    // Ends the app through onQuit. The drive is unmounted when the app ends,
    // so when it is (or may be) mounted, ask first, then unmount, asking about
    // pending uploads as turning the switch off does. The app stays open when
    // the user cancels, chooses "Keep mounted", or unmounting fails.
    void requestQuit()
    {
        if (quitRequested || quitQuestionOpen) {
            return;
        }
        if (!action.isEmpty()) {
            quitRequested = !quitAfterUnmount;
            return;
        }
        if (known && !mounted.isChecked()) {
            if (onQuit) {
                onQuit();
            }
            return;
        }
        const QScopedValueRollback guard(quitQuestionOpen, true);
        QMessageBox question(QMessageBox::Question, "Positron Drive", ui("Quitting Positron Drive unmounts the drive."),
                             QMessageBox::NoButton, isVisible() ? this : nullptr);
        question.setObjectName("quitQuestion");
        QPushButton *quitButton = question.addButton(ui("Quit and unmount"), QMessageBox::DestructiveRole);
        question.setDefaultButton(question.addButton(ui("Cancel"), QMessageBox::RejectRole));
        question.exec();
        if (question.clickedButton() != quitButton) {
            return;
        }
        quitAfterUnmount = true;
        run("unmount");
    }

    // Mounts the drive when the app opens at login (--autostart).
    void mountAtStart() { run("mount"); }

    // Called to end the app, once quitting is confirmed and the drive unmounted.
    std::function<void()> onQuit;
    // Without a system tray the window is the app: closing it quits.
    bool closeQuits = false;

    std::function<void(bool mounted, int uploads, const QString &problem)> onStatus;
    // Called with a message when the drive drops or recovers without the
    // user asking, so the tray can notify.
    std::function<void(const QString &message)> onAlert;
    std::function<void()> onLanguageChanged;

protected:
    void closeEvent(QCloseEvent *event) override
    {
        if (closeQuits) {
            event->ignore();
            requestQuit();
            return;
        }
        QDialog::closeEvent(event);
    }

    // Escape closes a dialog without a close event; treat it the same way.
    void reject() override
    {
        if (closeQuits) {
            requestQuit();
            return;
        }
        QDialog::reject();
    }

private:
    void quitIfRequested()
    {
        if (quitRequested) {
            quitRequested = false;
            requestQuit();
        }
    }

    // Asks whether to unmount while files still wait to be uploaded.
    bool confirmUnmount(int count)
    {
        QMessageBox question(QMessageBox::Warning, "Positron Drive",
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

    void showProblem()
    {
        problemStatus.setText(problemText(problem, mounted.isChecked()));
        problemStatus.setVisible(!problemStatus.text().isEmpty());
    }

    void alertOnChange(const QString &previousProblem)
    {
        const int now = mounted.isChecked() ? 1 : 0;
        const int before = lastMounted;
        lastMounted = now;
        if (now == 0 && unmountRequested) {
            unmountRequested = false;
            return;
        }
        if (!onAlert || before < 0) {
            return;
        }
        if (problem != previousProblem && problem != "none") {
            onAlert(problemText(problem, now == 1));
        } else if (before == 1 && now == 1 && previousProblem == "offline" && problem == "none") {
            onAlert(ui("The connection to Proton Drive is back. You can change files again."));
        } else if (before == 1 && now == 0) {
            onAlert(ui("The drive is no longer mounted."));
        } else if (before == 0 && now == 1 && previousProblem != "none") {
            onAlert(ui("The drive is mounted again."));
        }
    }

    void showCacheUsage()
    {
        const QLocale locale(language::current == "pt_BR" ? QLocale(QLocale::Portuguese, QLocale::Brazil)
                                                          : QLocale(QLocale::English));
        const auto size = [&](qint64 bytes) {
            return locale.formattedDataSize(bytes, 1, QLocale::DataSizeTraditionalFormat);
        };
        cacheUsage.setText(ui("Cache: %1 in use (%2 kept)").arg(size(usedBytes), size(pinnedBytes)));
        cacheUsage.setVisible(usageKnown && mounted.isChecked());
    }

    void showDolphin()
    {
        dolphin.setVisible(dolphinState != "absent");
        // The integration loads through QT_PLUGIN_PATH from environment.d,
        // which only a new session reads; this app inherited the session's.
        const QString plugins = QDir::homePath() + "/.local/share/positron-drive/dolphin/plugins";
        const bool loaded = qEnvironmentVariable("QT_PLUGIN_PATH").split(':').contains(plugins);
        dolphinHint.setVisible(dolphinState == "on" && !loaded);
    }

    void showUploads()
    {
        uploadStatus.setText(ui("Uploading 1 file…", "Uploading %1 files…", uploads));
        uploadStatus.setVisible(mounted.isChecked() && uploads > 0);
    }

    void retranslate()
    {
        showUploads();
        showProblem();
        mounted.setText(ui("Mount Proton Drive"));
        automatic.setText(ui("Open at login"));
        dolphin.setText(ui("Dolphin integration"));
        dolphinHint.setText(ui("Log out and back in once so that Dolphin loads the Positron Drive integration."));
        login.setText(ui("Sign in and configure"));
        thirdParty.setText(ui("This is a third-party application not officially supported by Proton."));
        open.setText(ui("Open mounted folder"));
        release.setText(ui("Free cached space"));
        languageLabel.setText(ui("Language"));
        cacheLimitLabel.setText(ui("Cache limit"));
        cacheLimit.setItemText(0, ui("No limit"));
        showCacheUsage();
        languageChoice.setItemText(0, ui("System default"));
        about.setText(ui("About"));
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
        if (name == "unmount") {
            unmountRequested = true;
        }
        known = false;
        if (probe.state() != QProcess::NotRunning) {
            probeObsolete = true;
            probe.kill();
        }
        if (cacheProbe.state() != QProcess::NotRunning) {
            cacheProbe.kill();
        }
        if (dolphinProbe.state() != QProcess::NotRunning) {
            dolphinProbe.kill();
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
        cacheLimit.setEnabled(idle);
        dolphin.setEnabled(idle);
    }

    void showFeedback(const QString &text)
    {
        feedback.setText(text);
        feedback.setVisible(!text.isEmpty());
    }

    const QString mountPath = QDir::homePath() + "/ProtonDrive";
    const QString controller = QDir::homePath()
        + "/.local/share/positron-drive/bin/positron-drive-control";
    Toggle mounted{QString{}};
    Toggle automatic{QString{}};
    Toggle dolphin{QString{}};
    QLabel dolphinHint;
    QPushButton login;
    QLabel thirdParty;
    QPushButton open;
    QPushButton release;
    QPushButton about;
    const QIcon icon;
    QLabel languageLabel;
    QComboBox languageChoice;
    QLabel cacheLimitLabel;
    QComboBox cacheLimit;
    QLabel cacheUsage;
    QLabel uploadStatus;
    QLabel problemStatus;
    QLabel feedback;
    QProcess task;
    QProcess probe;
    QProcess cacheProbe;
    QProcess dolphinProbe;
    QTimer timer;
    QString action;
    bool known = false;
    bool probeObsolete = false;
    int uploads = 0;
    qint64 usedBytes = 0;
    qint64 pinnedBytes = 0;
    bool usageKnown = false;
    QString dolphinState = "absent";
    QString problem = "none";
    int lastMounted = -1; // -1 unknown, 0 unmounted, 1 mounted
    bool unmountRequested = false;
    bool quitRequested = false;
    bool quitQuestionOpen = false;
    bool quitAfterUnmount = false;
};

int main(int argc, char **argv)
{
    // The app is AppImage runtime -> AppRun -> this tray, in one systemd scope
    // the mount is bound to. Killing any of them must end the app and so
    // unmount the drive. If AppRun ends, the kernel sends this process SIGKILL
    // (not SIGTERM, which may be ignored by whatever started the app, and an
    // ignored signal is inherited); the tray keeps no state to save. If AppRun
    // is already gone, end now.
    bool parentNumber = false;
    const pid_t appRun = qEnvironmentVariableIntValue("POSITRON_DRIVE_APPRUN_PID", &parentNumber);
    if (parentNumber && appRun > 1) {
        prctl(PR_SET_PDEATHSIG, SIGKILL);
        if (getppid() != appRun) {
            return 0;
        }
    }
    QApplication app(argc, argv);
    app.setApplicationName("Positron Drive");
    const QStringList arguments = app.arguments();
    // positron-drive-tray APPDIR [--autostart]
    const bool autostart = arguments.size() == 3 && arguments.at(2) == "--autostart";
    if (arguments.size() != 2 && !autostart) {
        return 1;
    }

    const QIcon icon = appIcon(arguments.at(1));
    app.setWindowIcon(icon);
    Settings window(icon);
    // exit(), not quit(): in Qt 6 quit() first asks every window to close, and
    // without a tray the window answers a close by asking to quit again.
    window.onQuit = [&] { app.exit(0); };
    // The AppImage runtime (outside the scope) is what a system monitor shows
    // as the app: when it ends, end too, without asking.
    bool runtimeNumber = false;
    const pid_t runtime = qEnvironmentVariableIntValue("POSITRON_DRIVE_RUNTIME_PID", &runtimeNumber);
    if (runtimeNumber && runtime > 1) {
        watchExit(runtime, &app, [&] { app.exit(0); });
    }
    const auto showSettings = [&] {
        window.showNormal();
        window.raise();
        window.activateWindow();
    };
    // AppRun keeps one instance per session (the systemd scope). A second
    // launch leaves a "show" file here instead of starting another app.
    const QString requests = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
                             + "/positron-drive-app";
    QDir().mkpath(requests);
    QFile::setPermissions(requests, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    QFileSystemWatcher watcher({requests});
    const auto takeShowRequest = [&] {
        if (QFile::remove(requests + "/show")) {
            showSettings();
        }
    };
    QObject::connect(&watcher, &QFileSystemWatcher::directoryChanged, &app, takeShowRequest);
    QFile::remove(requests + "/show"); // left by an app that ended before taking it

    if (!QSystemTrayIcon::isSystemTrayAvailable()) {
        window.closeQuits = true;
        window.show();
        if (autostart) {
            window.mountAtStart();
        }
        return app.exec();
    }

    app.setQuitOnLastWindowClosed(false);
    QMenu menu;
    QIcon trayBase = trayIcon(arguments.at(1));
    QSystemTrayIcon tray(trayBase);
    QAction *status = menu.addAction(QString{});
    status->setEnabled(false);
    menu.addSeparator();
    QAction *settings = menu.addAction(QString{});
    QAction *open = menu.addAction(QString{});
    open->setEnabled(false);
    menu.addSeparator();
    QAction *about = menu.addAction(QString{});
    QAction *quit = menu.addAction(QString{});
    tray.setContextMenu(&menu);

    int mountState = -1; // -1 unknown, 0 unmounted, 1 mounted
    int uploads = 0;
    QString problem = "none";
    const auto showTrayIcon = [&] { tray.setIcon(stateIcon(trayBase, mountState, problem)); };
    // Follow the colour scheme when the user switches it, for example from
    // Breeze to Breeze Dark (Qt 6.5 and later; older Qt picks it at start).
    [[maybe_unused]] const auto reloadTrayIcon = [&] {
        trayBase = trayIcon(arguments.at(1));
        showTrayIcon();
    };
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    QObject::connect(QGuiApplication::styleHints(), &QStyleHints::colorSchemeChanged, &app, reloadTrayIcon);
#endif
    const auto retranslate = [&] {
        if (problem == "offline" || problem == "signin" || problem == "failed") {
            status->setText(problem == "offline" ? ui("Drive status: no connection")
                            : problem == "signin" ? ui("Drive status: sign-in needed")
                                                  : ui("Drive status: error"));
            tray.setToolTip(problem == "offline" ? ui("Positron Drive — no connection")
                            : problem == "signin" ? ui("Positron Drive — sign-in needed")
                                                  : ui("Positron Drive — error"));
        } else if (mountState == 1 && uploads > 0) {
            status->setText(ui("Drive status: mounted, uploading 1 file",
                               "Drive status: mounted, uploading %1 files", uploads));
            tray.setToolTip(ui("Positron Drive — uploading 1 file",
                               "Positron Drive — uploading %1 files", uploads));
        } else {
            status->setText(mountState < 0 ? ui("Drive status: checking")
                            : mountState ? ui("Drive status: mounted")
                                         : ui("Drive status: unmounted"));
            tray.setToolTip(mountState < 0 ? QString("Positron Drive")
                            : mountState ? ui("Positron Drive — mounted")
                                         : ui("Positron Drive — unmounted"));
        }
        settings->setText(ui("Settings"));
        open->setText(ui("Open mounted folder"));
        about->setText(ui("About"));
        quit->setText(ui("Quit"));
    };
    retranslate();
    tray.show();

    QObject::connect(settings, &QAction::triggered, &app, showSettings);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &app, [&](auto reason) {
        if (reason == QSystemTrayIcon::Trigger) {
            showSettings();
        }
    });
    QObject::connect(open, &QAction::triggered, &window, &Settings::openFolder);
    QObject::connect(about, &QAction::triggered, &app, [&] { showAbout(nullptr, icon); });
    QObject::connect(quit, &QAction::triggered, &window, &Settings::requestQuit);
    window.onStatus = [&](bool mounted, int pending, const QString &current) {
        const bool changed = current != problem || (mounted ? 1 : 0) != mountState;
        mountState = mounted ? 1 : 0;
        uploads = pending;
        problem = current;
        if (changed) {
            showTrayIcon();
        }
        open->setEnabled(mounted);
        retranslate();
    };
    window.onAlert = [&](const QString &message) {
        tray.showMessage("Positron Drive", message, icon, 10000);
    };
    QObject::connect(&tray, &QSystemTrayIcon::messageClicked, &app, showSettings);
    window.onLanguageChanged = retranslate;
    if (autostart) {
        window.mountAtStart(); // open in the tray only, and mount
    } else {
        showSettings();
    }
    return app.exec();
}
