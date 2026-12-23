#ifdef POSITRON_DRIVE_VERSION
constexpr auto expectedAboutVersion = POSITRON_DRIVE_VERSION;
#else
constexpr auto expectedAboutVersion = "dev";
#endif

#define main positron_drive_application_main
#include "../app/tray.cpp"
#undef main

#include <QFile>
#include <QMessageBox>
#include <QTemporaryDir>
#include <QtTest/QTest>

int main(int argc, char **argv)
{
    QTemporaryDir home;
    if (!home.isValid()) {
        return 1;
    }
    qputenv("HOME", home.path().toUtf8());
    qputenv("XDG_CONFIG_HOME", (home.path() + "/config").toUtf8());
    for (const char *name : {"LANGUAGE", "LC_ALL", "LC_MESSAGES"}) {
        qunsetenv(name);
    }
    qputenv("LANG", "C");
    QApplication application(argc, argv);
    const QString bin = home.path() + "/.local/share/positron-drive/bin";
    if (!QDir().mkpath(bin)) {
        return 2;
    }
    QFile controller(bin + "/positron-drive-control");
    if (!controller.open(QIODevice::WriteOnly)) {
        return 3;
    }
    controller.write(R"(#!/bin/bash
set -eu
case "$1" in
    status)
        [[ -f "$HOME/mounted" ]] && drive=mounted || drive=unmounted
        [[ -f "$HOME/automatic" ]] && auto=enabled || auto=disabled
        uploads=0
        if [[ -f "$HOME/uploads" ]]; then uploads=$(cat "$HOME/uploads"); fi
        problem=none
        if [[ -f "$HOME/problem" ]]; then problem=$(cat "$HOME/problem"); fi
        printf '%s %s %s %s\n' "$drive" "$auto" "$uploads" "$problem"
        ;;
    mount)
        if [[ -f "$HOME/no-scope" ]]; then exit 7; fi
        touch "$HOME/mounted"
        ;;
    unmount)
        if [[ -f "$HOME/unmount-fails" ]]; then exit 1; fi
        if [[ -f "$HOME/uploads" && "${2:-}" != --force ]]; then cat "$HOME/uploads"; exit 5; fi
        rm -f "$HOME/mounted"
        ;;
    cache) if [[ -f "$HOME/cache" ]]; then cat "$HOME/cache"; else printf '%s\n' 'off - -'; fi ;;
    set-cache-limit)
        if [[ -f "$HOME/overpinned" ]]; then exit 4; fi
        printf '%s - -\n' "$2" > "$HOME/cache"
        printf '%s\n' 'Saved.'
        ;;
    dolphin) if [[ -f "$HOME/dolphin-state" ]]; then cat "$HOME/dolphin-state"; else printf '%s\n' absent; fi ;;
    set-dolphin) printf '%s\n' "$2" > "$HOME/dolphin-state" ;;
    auto-on) touch "$HOME/automatic" ;;
    auto-off)
        if [[ -f "$HOME/fail" ]]; then exit 1; fi
        rm -f "$HOME/automatic"
        ;;
esac
)");
    controller.close();
    if (!controller.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner)) {
        return 4;
    }

    Settings window(QIcon{});
    window.show();
    auto *mount = window.findChild<QCheckBox *>("mount");
    auto *automatic = window.findChild<QCheckBox *>("automatic");
    auto *languageChoice = window.findChild<QComboBox *>("language");
    if (!mount || !automatic || !languageChoice || mount->text() != "Mount Proton Drive"
        || languageChoice->currentData() != "system") {
        return 5;
    }
    auto *aboutButton = window.findChild<QPushButton *>("about");
    if (!aboutButton || aboutButton->text() != "About" || !aboutButton->isEnabled()) {
        return 26;
    }
    auto *thirdParty = window.findChild<QLabel *>("thirdParty");
    const QString notice = "This is a third-party application not officially supported by Proton.";
    if (!thirdParty || !thirdParty->isVisible() || !thirdParty->wordWrap()
        || thirdParty->text() != notice) {
        return 29;
    }
    // "Free cached space" moved to Dolphin's context menu.
    for (auto *button : window.findChildren<QPushButton *>()) {
        if (button->text() == "Free cached space") {
            return 109;
        }
    }

    const auto waitState = [&](bool mounted, bool enabled) {
        for (int elapsed = 0; elapsed < 5000; elapsed += 20) {
            QTest::qWait(20);
            if (mount->isEnabled() && automatic->isEnabled()
                && mount->isChecked() == mounted && automatic->isChecked() == enabled) {
                return true;
            }
        }
        return false;
    };
    if (!waitState(false, false)) {
        return 6;
    }
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(true, false)) {
        return 7;
    }
    QTest::mouseClick(automatic, Qt::LeftButton);
    if (!waitState(true, true)) {
        return 8;
    }
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(false, true)) {
        return 9;
    }

    QFile failure(home.path() + "/fail");
    if (!failure.open(QIODevice::WriteOnly)) {
        return 10;
    }
    failure.close();
    QTest::mouseClick(automatic, Qt::LeftButton);
    if (!waitState(false, true)) {
        return 11;
    }
    if (!failure.remove()) {
        return 12;
    }
    QTest::mouseClick(automatic, Qt::LeftButton);
    if (!waitState(false, false)) {
        return 13;
    }

    // With uploads pending the window shows them, and unmounting asks first:
    // "Keep mounted" leaves the drive mounted, "Unmount anyway" forces it.
    QFile pending(home.path() + "/uploads");
    if (!pending.open(QIODevice::WriteOnly) || pending.write("2\n") != 2) {
        return 17;
    }
    pending.close();
    const auto showsUploads = [&] {
        for (auto *label : window.findChildren<QLabel *>()) {
            if (label->isVisible() && label->text() == "Uploading 2 files…") {
                return true;
            }
        }
        return false;
    };
    const auto answer = [&](const QString &choice) {
        auto clicked = std::make_shared<bool>(false);
        auto poll = std::make_shared<std::function<void()>>();
        *poll = [choice, clicked, poll] {
            if (auto *box = qobject_cast<QMessageBox *>(QApplication::activeModalWidget());
                box && box->objectName() == "uploadsQuestion") {
                for (auto *button : box->buttons()) {
                    if (button->text() == choice) {
                        *clicked = true;
                        button->click();
                        return;
                    }
                }
            }
            QTimer::singleShot(20, *poll);
        };
        QTimer::singleShot(20, *poll);
        return clicked;
    };
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(true, false) || !showsUploads()) {
        return 18;
    }
    auto kept = answer("Keep mounted");
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(true, false) || !*kept) {
        return 19;
    }
    auto forced = answer("Unmount anyway");
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(false, false) || !*forced || showsUploads()) {
        return 20;
    }
    pending.remove();

    // A problem is shown and announced once; recovering, and a drop the user
    // did not ask for, are announced too; the user's own unmount is not.
    QStringList alerts;
    window.onAlert = [&](const QString &message) { alerts << message; };
    const auto waitFor = [&](const std::function<bool()> &condition) {
        for (int elapsed = 0; elapsed < 5000; elapsed += 20) {
            QTest::qWait(20);
            if (condition()) {
                return true;
            }
        }
        return false;
    };
    const auto writeFile = [&](const QString &name, const QByteArray &data) {
        QFile file(home.path() + "/" + name);
        return file.open(QIODevice::WriteOnly) && file.write(data) == data.size();
    };
    auto *problem = window.findChild<QLabel *>("problem");
    const QString expired = "Your Proton session has expired. Choose Sign in and configure to sign in again.";
    if (!problem || !writeFile("problem", "signin\n")
        || !waitFor([&] { return problem->isVisible() && problem->text() == expired; })
        || alerts != QStringList{expired}) {
        return 21;
    }
    QTest::qWait(3500); // another probe with the same problem must not announce again
    if (alerts.size() != 1 || !QFile::remove(home.path() + "/problem") || !writeFile("mounted", {})
        || !waitFor([&] { return alerts.size() == 2; }) || alerts.last() != "The drive is mounted again."
        || problem->isVisible()) {
        return 22;
    }
    if (!QFile::remove(home.path() + "/mounted") || !waitFor([&] { return alerts.size() == 3; })
        || alerts.last() != "The drive is no longer mounted.") {
        return 23;
    }
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(true, false)) {
        return 24;
    }
    QTest::mouseClick(mount, Qt::LeftButton);
    if (!waitState(false, false) || (QTest::qWait(3500), alerts.size() != 3)) {
        return 25;
    }

    // Mounted read-only before reaching Proton: the offline text says so, and
    // reaching Proton later is announced.
    const QString readOnly = "No connection to Proton Drive. Files in the cache can be opened, but changes are "
                             "blocked until the connection returns.";
    if (!writeFile("mounted", {}) || (QTest::qWait(3500), alerts.size() != 3) || !writeFile("problem", "offline\n")
        || !waitFor([&] { return alerts.size() == 4; }) || alerts.last() != readOnly
        || !problem->isVisible() || problem->text() != readOnly) {
        return 61;
    }
    if (!QFile::remove(home.path() + "/problem") || !waitFor([&] { return alerts.size() == 5; })
        || alerts.last() != "The connection to Proton Drive is back. You can change files again."
        || problem->isVisible()) {
        return 62;
    }
    // Losing the connection while mounted keeps the drive writable, and says so.
    const QString disconnected = "No connection to Proton Drive. Files in the cache can be opened and edited; the changes are uploaded when the connection returns.";
    if (!writeFile("problem", "disconnected\n") || !waitFor([&] { return alerts.size() == 6; })
        || alerts.last() != disconnected || !problem->isVisible() || problem->text() != disconnected) {
        return 121;
    }
    if (!QFile::remove(home.path() + "/problem") || !waitFor([&] { return alerts.size() == 7; })
        || alerts.last() != "The connection to Proton Drive is back." || problem->isVisible()) {
        return 122;
    }
    if (!QFile::remove(home.path() + "/mounted") || !waitFor([&] { return alerts.size() == 8; })
        || alerts.last() != "The drive is no longer mounted.") {
        return 63;
    }

    // The cache limit follows the controller, shows the cache use while
    // mounted, and a refused limit leaves the choice at the real one.
    auto *cacheLimit = window.findChild<QComboBox *>("cacheLimit");
    auto *cacheUsage = window.findChild<QLabel *>("cacheUsage");
    if (!cacheLimit || !cacheUsage || cacheLimit->currentData() != "off" || cacheLimit->currentText() != "No limit"
        || cacheUsage->isVisible()) {
        return 32;
    }
    if (!writeFile("cache", "10 3435973836 1181116006\n") || !writeFile("mounted", {})
        || !waitFor([&] {
               return cacheLimit->currentData() == "10" && cacheUsage->isVisible()
                   && cacheUsage->text() == "Cache: 3.2 GB in use (1.1 GB kept)";
           })) {
        return 33;
    }
    const auto showsFeedback = [&](const QString &text) {
        for (auto *label : window.findChildren<QLabel *>()) {
            if (label->isVisible() && label->text() == text) {
                return true;
            }
        }
        return false;
    };
    if (!writeFile("overpinned", {})) {
        return 34;
    }
    cacheLimit->setCurrentIndex(cacheLimit->findData("5"));
    if (!waitFor([&] {
            return cacheLimit->isEnabled() && cacheLimit->currentData() == "10"
                && showsFeedback("Kept files use more space than this limit. Turn off \"Keep in cache\" for "
                                 "some of them first.");
        })) {
        return 35;
    }
    if (!QFile::remove(home.path() + "/overpinned")) {
        return 36;
    }
    cacheLimit->setCurrentIndex(cacheLimit->findData("20"));
    QFile chosen(home.path() + "/cache");
    if (!waitFor([&] { return cacheLimit->isEnabled() && showsFeedback("Saved."); })
        || !chosen.open(QIODevice::ReadOnly) || chosen.readAll() != "20 - -\n") {
        return 37;
    }
    chosen.close();
    if (!writeFile("cache", "7 - -\n")
        || !waitFor([&] { return cacheLimit->currentText() == "7 GB" && !cacheUsage->isVisible(); })) {
        return 38;
    }
    if (!QFile::remove(home.path() + "/cache") || !QFile::remove(home.path() + "/mounted")
        || !waitState(false, false)) {
        return 39;
    }

    // The Dolphin switch is hidden without Dolphin, follows the controller, and
    // asks for a new session while this one has not loaded the integration.
    qunsetenv("QT_PLUGIN_PATH");
    auto *dolphinSwitch = window.findChild<QCheckBox *>("dolphin");
    auto *dolphinHint = window.findChild<QLabel *>("dolphinHint");
    if (!dolphinSwitch || !dolphinHint || dolphinSwitch->isVisible() || dolphinSwitch->text() != "Dolphin integration") {
        return 57;
    }
    if (!writeFile("dolphin-state", "on\n")
        || !waitFor([&] { return dolphinSwitch->isVisible() && dolphinSwitch->isChecked() && dolphinHint->isVisible(); })) {
        return 58;
    }
    QTest::mouseClick(dolphinSwitch, Qt::LeftButton);
    QFile dolphinChoice(home.path() + "/dolphin-state");
    if (!waitFor([&] { return dolphinSwitch->isEnabled() && !dolphinSwitch->isChecked() && !dolphinHint->isVisible(); })
        || !dolphinChoice.open(QIODevice::ReadOnly) || dolphinChoice.readAll() != "off\n") {
        return 59;
    }
    dolphinChoice.close();
    if (!QFile::remove(home.path() + "/dolphin-state") || !waitFor([&] { return !dolphinSwitch->isVisible(); })) {
        return 60;
    }

    // Quitting ends the app only once the drive is unmounted: not mounted, it
    // quits at once; mounted, it asks, and "Cancel", "Keep mounted" (pending
    // uploads) or a failed unmount keep the app open. Without a tray, closing
    // the window or pressing Escape asks the same.
    bool quitCalled = false;
    window.onQuit = [&] { quitCalled = true; };
    const QString mountedFile = home.path() + "/mounted";
    const auto answerBox = [&](const QString &name, const QString &choice) {
        auto clicked = std::make_shared<bool>(false);
        auto poll = std::make_shared<std::function<void()>>();
        *poll = [name, choice, clicked, poll] {
            if (auto *box = qobject_cast<QMessageBox *>(QApplication::activeModalWidget());
                box && box->objectName() == name) {
                for (auto *button : box->buttons()) {
                    if (button->text() == choice) {
                        *clicked = true;
                        button->click();
                        return;
                    }
                }
            }
            QTimer::singleShot(20, *poll);
        };
        QTimer::singleShot(20, *poll);
        return clicked;
    };
    window.requestQuit();
    if (!quitCalled) {
        return 46;
    }
    quitCalled = false;
    if (!writeFile("mounted", {}) || !waitState(true, false)) {
        return 47;
    }
    auto cancelled = answerBox("quitQuestion", "Cancel");
    window.requestQuit();
    if (!*cancelled || quitCalled || !QFile::exists(mountedFile)) {
        return 48;
    }
    auto confirmed = answerBox("quitQuestion", "Quit and unmount");
    window.requestQuit();
    if (!*confirmed || !waitFor([&] { return quitCalled; }) || QFile::exists(mountedFile)) {
        return 49;
    }
    quitCalled = false;
    if (!writeFile("mounted", {}) || !waitState(true, false) || !writeFile("uploads", "3\n")) {
        return 50;
    }
    auto quitWithUploads = answerBox("quitQuestion", "Quit and unmount");
    auto keptMounted = answerBox("uploadsQuestion", "Keep mounted");
    window.requestQuit();
    if (!*quitWithUploads || !waitFor([&] { return *keptMounted; }) || (QTest::qWait(500), quitCalled)
        || !QFile::exists(mountedFile) || !QFile::remove(home.path() + "/uploads")) {
        return 51;
    }
    if (!writeFile("unmount-fails", {}) || !waitState(true, false)) {
        return 52;
    }
    auto quitFailing = answerBox("quitQuestion", "Quit and unmount");
    window.requestQuit();
    if (!*quitFailing
        || !waitFor([&] { return showsFeedback("The drive could not be unmounted, so Positron Drive stays open."); })
        || quitCalled || !QFile::exists(mountedFile) || !QFile::remove(home.path() + "/unmount-fails")) {
        return 53;
    }
    window.closeQuits = true;
    if (!waitState(true, false)) {
        return 54;
    }
    auto closeCancelled = answerBox("quitQuestion", "Cancel");
    window.close();
    auto escapeCancelled = answerBox("quitQuestion", "Cancel");
    QTest::keyClick(&window, Qt::Key_Escape);
    if (!*closeCancelled || !*escapeCancelled || !window.isVisible() || quitCalled) {
        return 55;
    }
    window.closeQuits = false;
    if (!QFile::remove(mountedFile) || !waitState(false, false)) {
        return 56;
    }

    // A quit requested while mounting must use the post-action status.
    if (!writeFile("uploads", "3\n")) {
        return 57;
    }
    auto deferredQuit = answerBox("quitQuestion", "Quit and unmount");
    auto forceUnmount = answerBox("uploadsQuestion", "Unmount anyway");
    window.mountAtStart();
    window.requestQuit();
    if (quitCalled || !waitFor([&] { return quitCalled; }) || !*deferredQuit || !*forceUnmount
        || QFile::exists(mountedFile) || !QFile::remove(home.path() + "/uploads")) {
        return 58;
    }
    if (!waitState(false, false) || !writeFile("no-scope", {})) {
        return 59;
    }
    quitCalled = false;
    window.mountAtStart();
    window.requestQuit();
    if (quitCalled || !waitFor([&] { return quitCalled; })
        || !showsFeedback("Open Positron Drive to mount the drive. It stays mounted while the app is open.")
        || !QFile::remove(home.path() + "/no-scope")) {
        return 60;
    }

    // Choosing a language translates the window at once and saves the choice for
    // the other components; "System default" removes it again.
    const QString setting = home.path() + "/config/positron-drive/language";
    languageChoice->setCurrentIndex(languageChoice->findData("pt_BR"));
    if (thirdParty->text() != "Este é um aplicativo de terceiros, sem suporte oficial do Proton.") {
        return 30;
    }
    QFile saved(setting);
    if (mount->text() != "Montar o Proton Drive" || !saved.open(QIODevice::ReadOnly)
        || saved.readAll().trimmed() != "pt_BR") {
        return 14;
    }
    saved.close();
    languageChoice->setCurrentIndex(languageChoice->findData("system"));
    if (thirdParty->text() != notice) {
        return 31;
    }
    if (mount->text() != "Mount Proton Drive" || QFile::exists(setting)) {
        return 15;
    }

    // Without a saved choice, a Portuguese system locale selects Portuguese.
    qputenv("LANG", "pt_BR.UTF-8");
    Settings portuguese(QIcon{});
    if (portuguese.findChild<QCheckBox *>("mount")->text() != "Montar o Proton Drive") {
        return 16;
    }

    // About shows the version, notices and Ko-fi link in the interface language.
    auto *portugueseAbout = portuguese.findChild<QPushButton *>("about");
    if (!portugueseAbout || portugueseAbout->text() != "Sobre") {
        return 27;
    }
    QString aboutTitle, aboutText;
    QTimer::singleShot(50, [&] {
        if (auto *box = qobject_cast<QMessageBox *>(QApplication::activeModalWidget());
            box && box->objectName() == "about") {
            aboutTitle = box->windowTitle();
            aboutText = box->text();
            box->close();
        }
    });
    portugueseAbout->click();
    if (aboutTitle != "Sobre o Positron Drive" || !aboutText.contains("https://ko-fi.com/P2S82BD7LL")
        || !aboutText.contains("sem suporte oficial do Proton") || !aboutText.contains("Posit PBC")) {
        return 28;
    }
    const QString aboutHeading = QString("<h3>Positron Drive %1</h3>").arg(expectedAboutVersion);
    if (!aboutText.startsWith(aboutHeading)) {
        qCritical().noquote() << "Expected About to start with" << aboutHeading
                              << "but got" << aboutText.section("</h3>", 0, 0) + "</h3>";
        return 45;
    }

    // The tray shows the monochrome icon for the colour scheme: the light glyph
    // on dark schemes, the dark glyph on light ones, and the colour icon when
    // the tray icons are missing.
    const QString appdir = home.path() + "/appdir";
    const QString icons = appdir + "/usr/share/icons/hicolor/22x22/apps";
    if (!QDir().mkpath(icons)) {
        return 40;
    }
    for (const auto &[name, color] : {std::pair{"positron-drive", Qt::green},
                                      std::pair{"positron-drive-tray-light", Qt::black},
                                      std::pair{"positron-drive-tray-dark", Qt::white}}) {
        QImage image(22, 22, QImage::Format_ARGB32);
        image.fill(color);
        if (!image.save(icons + "/" + name + ".png")) {
            return 41;
        }
    }
    const auto trayColor = [&] { return trayIcon(appdir).pixmap(22, 22).toImage().pixelColor(11, 11); };
    const auto useScheme = [&](bool dark) {
#if QT_VERSION >= QT_VERSION_CHECK(6, 8, 0)
        QGuiApplication::styleHints()->setColorScheme(dark ? Qt::ColorScheme::Dark : Qt::ColorScheme::Light);
#endif
        QPalette palette;
        palette.setColor(QPalette::Window, dark ? QColor(0x20, 0x20, 0x20) : QColor(0xEF, 0xF0, 0xF1));
        palette.setColor(QPalette::WindowText, dark ? QColor(0xFC, 0xFC, 0xFC) : QColor(0x23, 0x26, 0x29));
        QGuiApplication::setPalette(palette);
    };
    useScheme(true);
    if (!darkScheme() || trayColor() != QColor(Qt::white)) {
        return 42;
    }
    useScheme(false);
    if (darkScheme() || trayColor() != QColor(Qt::black)) {
        return 43;
    }
    for (const char *name : {"positron-drive-tray-light", "positron-drive-tray-dark"}) {
        QFile::remove(icons + "/" + name + ".png");
    }
    if (trayColor() != QColor(Qt::green)) {
        return 44;
    }

    // The circle shows the state: green plus mounted, red minus unmounted,
    // amber plus offline, red exclamation mark for errors; the mark is cut
    // out and the spiral keeps its colour. Before the first probe it is the
    // plain icon. Checked at the tray's 22 px grid and at twice that.
    for (const int size : {22, 44}) {
        QPixmap plain(size, size);
        plain.fill(Qt::black);
        const QIcon base(plain);
        const qreal k = size / 22.0;
        const auto at = [&](const QIcon &icon, qreal x, qreal y) {
            return icon.pixmap(size, size).toImage().pixelColor(int(x * k), int(y * k));
        };
        const auto filled = [&](const QIcon &icon, qreal x, qreal y, const QColor &color) {
            const QColor c = at(icon, x, y);
            return c.alpha() == 255 && c.rgb() == color.rgb();
        };
        const auto cut = [&](const QIcon &icon, qreal x, qreal y) { return at(icon, x, y).alpha() < 64; };
        const QIcon mounted = stateIcon(base, 1, "none");
        const QIcon unmounted = stateIcon(base, 0, "none");
        const QIcon offline = stateIcon(base, 0, "offline");
        const QIcon expired = stateIcon(base, 1, "signin");
        const QIcon failed = stateIcon(base, 0, "failed");
        if (!filled(stateIcon(base, -1, "none"), 18, 7, Qt::black) || !filled(mounted, 3, 15, Qt::black)
            || !filled(mounted, 18, 7, stateGreen) || !cut(mounted, 16, 5) || !cut(mounted, 16, 6)
            || !filled(unmounted, 18, 7, stateRed) || !cut(unmounted, 15, 5) || !filled(unmounted, 16, 7, stateRed)
            || !filled(stateIcon(base, 1, "disconnected"), 18, 7, stateAmber)
            || !filled(offline, 18, 7, stateAmber) || !cut(offline, 16, 6)
            || !filled(expired, 18, 7, stateRed) || !cut(expired, 16, 4) || !filled(expired, 14, 5, stateRed)
            || !filled(failed, 18, 7, stateRed) || !cut(failed, 16, 4)) {
            return 64 + size;
        }
    }
    return 0;
}
