// Whether to ask Qt for the xdg-desktop-portal platform theme (#494). A pure
// function of the session's environment, so tests/theme can check it
// without a Qt app; qt/main.cpp reads the environment and applies it.

#pragma once

#include <QByteArray>

// True on a desktop session where nothing chose a theme: QT_QPA_PLATFORMTHEME
// is empty, and this is not a Lomiri session (GRID_UNIT_PX positive, APP_ID
// or MIR_SOCKET set).
inline bool wantsPortalTheme(const QByteArray &currentTheme, int lomiriGridUnit, bool hasAppId, bool hasMirSocket)
{
    return currentTheme.isEmpty() && lomiriGridUnit <= 0 && !hasAppId && !hasMirSocket;
}
