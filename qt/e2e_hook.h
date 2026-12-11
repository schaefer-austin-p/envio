// The end-to-end test hook (#527): a local socket the test harness
// (tools/e2e) drives the running app through. Compiled in only with
// -DENVIO_E2E_HOOK=ON (cargo make e2e-docker); the click and every other
// build leave it out, and tools/ci/app.sh checks that. Glue only: it finds
// items by objectName, acts on them as a finger would, and reads
// properties. Every decision stays in the test cases.

#pragma once

class QQmlApplicationEngine;

// Listens on the socket named by ENVIO_E2E_SOCKET; does nothing when it is
// unset. One JSON object a line in, one a line out; the commands are
// listed in tools/e2e/harness/hook.py.
void envioInstallE2eHook(QQmlApplicationEngine& engine);
