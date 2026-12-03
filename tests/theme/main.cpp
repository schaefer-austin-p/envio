// Test of wantsPortalTheme() (qt/portal_theme.h, #494): the choice of the
// xdg-desktop-portal platform theme. QtCore only; run by tests/theme/run.sh.

#include "../../qt/portal_theme.h"

#include <cstdio>

namespace {
int failures = 0;

void check(bool got, bool want, const char *what)
{
    if (got != want) {
        std::fprintf(stderr, "FAIL: %s\n", what);
        ++failures;
    }
}
} // namespace

int main()
{
    check(wantsPortalTheme({}, 0, false, false), true, "plain desktop session gets the portal theme");
    check(wantsPortalTheme("gtk3", 0, false, false), false, "a theme the user chose is kept");
    check(wantsPortalTheme("xdgdesktopportal", 0, false, false), false, "an already set portal theme is left alone");
    check(wantsPortalTheme({}, 8, false, false), false, "GRID_UNIT_PX set: Lomiri session");
    check(wantsPortalTheme({}, 0, true, false), false, "APP_ID set: confined Lomiri app");
    check(wantsPortalTheme({}, 0, false, true), false, "MIR_SOCKET set: Lomiri session");
    check(wantsPortalTheme({}, -3, false, false), true, "a non-positive grid unit is not Lomiri");
    if (failures == 0) {
        std::puts("theme: all checks passed");
    }
    return failures == 0 ? 0 : 1;
}
