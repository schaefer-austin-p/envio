// Native xdg-activation-v1 (Wayland), the one piece Qt 5.15 lacks: it reads
// no token and has no API for it (QWaylandWindow::setXdgActivationToken is
// Qt 6). Glue only; the Rust side holds the token per card.

#pragma once

#include <QtCore/QByteArray>

class QWindow;

// Asks the compositor to activate `window` with the notification server's
// token. False when it was not done: no Wayland, no xdg_activation_v1
// global (Lomiri's compositor has none), an empty token, or a build without
// the protocol (ENVIO_XDG_ACTIVATION off, as in the click build).
bool envioWaylandActivate(QWindow* window, const QByteArray& token);
