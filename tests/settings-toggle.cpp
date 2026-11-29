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
    QCheckBox *mount = nullptr;
    QCheckBox *automatic = nullptr;
    for (auto *entry : window.findChildren<QCheckBox *>()) {
        if (entry->text() == "Mount Proton Drive") {
            mount = entry;
        } else if (entry->text() == "Mount at login") {
            automatic = entry;
        }
    }
    if (!mount || !automatic) {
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
    return 0;
}
