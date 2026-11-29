#define main protondrive_application_main
#include "../app/tray.cpp"
#undef main

#include <QFile>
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
    const QString bin = home.path() + "/.local/share/protondrive-suite/bin";
    if (!QDir().mkpath(bin)) {
        return 2;
    }
    QFile controller(bin + "/protondrive-suite-control");
    if (!controller.open(QIODevice::WriteOnly)) {
        return 3;
    }
    controller.write(R"(#!/bin/bash
set -eu
case "$1" in
    status)
        [[ -f "$HOME/mounted" ]] && drive=mounted || drive=unmounted
        [[ -f "$HOME/automatic" ]] && auto=enabled || auto=disabled
        printf '%s %s\n' "$drive" "$auto"
        ;;
    mount) touch "$HOME/mounted" ;;
    unmount) rm -f "$HOME/mounted" ;;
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

    // Choosing a language translates the window at once and saves the choice for
    // the other components; "System default" removes it again.
    const QString setting = home.path() + "/config/protondrive-suite/language";
    languageChoice->setCurrentIndex(languageChoice->findData("pt_BR"));
    QFile saved(setting);
    if (mount->text() != "Montar o Proton Drive" || !saved.open(QIODevice::ReadOnly)
        || saved.readAll().trimmed() != "pt_BR") {
        return 14;
    }
    saved.close();
    languageChoice->setCurrentIndex(languageChoice->findData("system"));
    if (mount->text() != "Mount Proton Drive" || QFile::exists(setting)) {
        return 15;
    }

    // Without a saved choice, a Portuguese system locale selects Portuguese.
    qputenv("LANG", "pt_BR.UTF-8");
    Settings portuguese(QIcon{});
    if (portuguese.findChild<QCheckBox *>("mount")->text() != "Montar o Proton Drive") {
        return 16;
    }
    return 0;
}
