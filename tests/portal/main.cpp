// Test of qt/folder_portal.cpp against a fake org.freedesktop.portal
// FileChooser on a private session bus. tests/portal/run.sh starts that bus
// (dbus-run-session); the fake is a second connection to it, in this
// process. Refuses to run without ENVIO_PORTALTEST_PRIVATE_BUS=1, which only
// run.sh sets, so it never talks to a real bus (or pops a real dialog).
//
// Checks: no FileChooser, or one older than version 3, is start() false with
// no call; OpenFile asks for one folder with the title, a handle_token and
// the start folder; the Response on the predicted handle, or on another
// handle the portal returns, becomes chosen(path) (percent-decoded) or
// cancelled(); finish() closes the request and nothing follows.

#include "../../qt/folder_portal.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QDebug>
#include <QtCore/QElapsedTimer>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QAtomicInteger>
#include <QtCore/QMutex>
#include <QtCore/QMutexLocker>
#include <QtCore/QThread>
#include <QtCore/QVariant>
#include <QtCore/QVariantMap>
#include <QtDBus/QDBusArgument>
#include <QtDBus/QDBusConnection>
#include <QtDBus/QDBusConnectionInterface>
#include <QtDBus/QDBusMessage>
#include <QtDBus/QDBusObjectPath>
#include <QtDBus/QDBusVariant>
#include <QtDBus/QDBusVirtualObject>

namespace {

const char kService[] = "org.freedesktop.portal.Desktop";
const char kPath[] = "/org/freedesktop/portal/desktop";

int g_failures = 0;

void check(bool ok, const char* what)
{
    if (!ok) {
        ++g_failures;
        qWarning("FAIL: %s", what);
    } else {
        qInfo("ok: %s", what);
    }
}

template <typename F>
bool waitFor(F done, int ms = 2000)
{
    QElapsedTimer t;
    t.start();
    while (!done() && t.elapsed() < ms) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
    }
    return done();
}

// Lets queued D-Bus traffic arrive, for checks that nothing happened.
void settle()
{
    waitFor([] { return false; }, 300);
}

// Runs on its own thread (as a real portal is its own process): the glue's
// version probe blocks the main thread. Its fields are read under `lock`.
class FakePortal : public QDBusVirtualObject {
public:
    explicit FakePortal(QDBusConnection bus)
        : m_bus(bus)
    {
    }

    unsigned int version = 3;
    // Empty: answer OpenFile with the handle the token predicts.
    QString otherHandle;
    // Answer OpenFile with an error.
    bool failOpen = false;
    // Keep OpenFile's reply until release() sends it.
    bool holdReply = false;
    QDBusMessage held;
    // Counted after the fields it covers are written, so the main thread
    // reads them once it sees the count.
    QAtomicInt openCalls = 0;
    QString title;
    QVariantMap options;
    QString sender;
    QStringList closed;
    // The handle OpenFile answered with.
    QString handle;

    QMutex lock;

    QString introspect(const QString&) const override { return QString(); }

    bool handleMessage(const QDBusMessage& message, const QDBusConnection& connection) override
    {
        const QMutexLocker locked(&lock);
        if (message.member() == QLatin1String("Get")) {
            connection.send(message.createReply(QVariant::fromValue(QDBusVariant(version))));
            return true;
        }
        if (message.member() == QLatin1String("OpenFile")) {
            const QList<QVariant> args = message.arguments();
            title = args.value(1).toString();
            options = qdbus_cast<QVariantMap>(args.value(2));
            sender = message.service();
            QString escaped = sender;
            escaped.remove(0, 1).replace(QLatin1Char('.'), QLatin1Char('_'));
            handle = otherHandle.isEmpty()
                ? QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2")
                      .arg(escaped, options.value(QStringLiteral("handle_token")).toString())
                : otherHandle;
            const QDBusMessage reply = failOpen
                ? message.createErrorReply(QStringLiteral("org.freedesktop.DBus.Error.Failed"), QStringLiteral("no backend"))
                : message.createReply(QVariant::fromValue(QDBusObjectPath(handle)));
            if (holdReply) {
                held = reply;
            } else {
                connection.send(reply);
            }
            openCalls.fetchAndAddOrdered(1);
            return true;
        }
        if (message.member() == QLatin1String("Close")) {
            closed << message.path();
            connection.send(message.createReply());
            return true;
        }
        return false;
    }

    void release()
    {
        const QMutexLocker locked(&lock);
        m_bus.send(held);
    }

    bool closedContains(const QString& path)
    {
        const QMutexLocker locked(&lock);
        return closed.contains(path);
    }

    void respond(uint code, const QStringList& uris)
    {
        const QMutexLocker locked(&lock);
        QDBusMessage signal = QDBusMessage::createTargetedSignal(
            sender, handle, QStringLiteral("org.freedesktop.portal.Request"), QStringLiteral("Response"));
        QVariantMap results;
        if (!uris.isEmpty()) {
            results.insert(QStringLiteral("uris"), uris);
        }
        signal << code << results;
        m_bus.send(signal);
    }

private:
    QDBusConnection m_bus;
};

struct Spy {
    QStringList chosen;
    int cancelled = 0;
};

void listen(FolderPortal& portal, Spy& spy)
{
    QObject::connect(&portal, &FolderPortal::chosen, [&spy](const QString& p) { spy.chosen << p; });
    QObject::connect(&portal, &FolderPortal::cancelled, [&spy] { ++spy.cancelled; });
}

} // namespace

int main(int argc, char* argv[])
{
    if (qgetenv("ENVIO_PORTALTEST_PRIVATE_BUS") != "1") {
        qCritical("run through tests/portal/run.sh: it starts a private session bus");
        return 2;
    }
    QCoreApplication app(argc, argv);

    {
        FolderPortal portal;
        check(!portal.start(), "no FileChooser on the bus: start() is false");
    }

    QDBusConnection fakeBus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, QStringLiteral("fake"));
    FakePortal fake(fakeBus);
    check(fakeBus.registerVirtualObject(QLatin1String(kPath), &fake, QDBusConnection::SubPath), "fake registered");
    check(fakeBus.registerService(QLatin1String(kService)), "fake owns the portal name");
    // After registering: registration gives the fake a child here.
    QThread fakeThread;
    fake.moveToThread(&fakeThread);
    fakeThread.start();

    {
        fake.version = 2;
        FolderPortal portal;
        check(!portal.start(), "FileChooser version 2 (no folders): start() is false");
        settle();
        check(fake.openCalls.loadAcquire() == 0, "and no OpenFile was sent");
        fake.version = 3;
    }

    {
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        portal.setProperty("title", QStringLiteral("Save attachment to"));
        portal.setProperty("folder", QUrl::fromLocalFile(QStringLiteral("/home/me/my dl")));
        check(portal.start(), "start() is true with a FileChooser of version 3");
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 1; }), "OpenFile was called once");
        check(fake.title == QLatin1String("Save attachment to"), "with the title");
        check(fake.options.value(QStringLiteral("directory")).toBool(), "asking for a folder");
        check(!fake.options.value(QStringLiteral("multiple")).toBool(), "just one");
        check(!fake.options.value(QStringLiteral("handle_token")).toString().isEmpty(), "with a handle_token");
        check(fake.options.value(QStringLiteral("current_folder")).toByteArray() == QByteArray("/home/me/my dl\0", 15),
              "starting in the folder, NUL-terminated");
        settle();
        const QString first = fake.handle;
        // A request left open (its dialog lost) must not leave Save dead.
        check(portal.start(), "a second start() while open is true");
        check(waitFor([&] { return fake.closedContains(first); }), "and closes the first request");
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 2; }), "and asks again");
        settle();
        fake.respond(0, {QStringLiteral("file:///tmp/Picked%20Folder")});
        check(waitFor([&] { return !spy.chosen.isEmpty(); }), "the Response arrives");
        check(spy.chosen == QStringList{QStringLiteral("/tmp/Picked Folder")}, "as chosen(path), decoded");
        check(spy.cancelled == 0, "not cancelled");
    }

    {
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        check(portal.start(), "start() again");
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 3; }), "OpenFile");
        check(!fake.options.contains(QStringLiteral("current_folder")), "no start folder: none is sent");
        settle();
        fake.respond(1, {QStringLiteral("file:///not/chosen")});
        check(waitFor([&] { return spy.cancelled == 1; }), "Response 1 is cancelled(), even with uris");
        check(spy.chosen.isEmpty(), "and nothing chosen");
    }

    {
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        portal.start();
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 4; }), "OpenFile");
        fake.respond(0, {QStringLiteral("sftp://host/dir")});
        check(waitFor([&] { return spy.cancelled == 1; }), "an answer that is no local folder is cancelled()");
        check(spy.chosen.isEmpty(), "never chosen(\"\")");
    }

    {
        // An older portal ignores handle_token and returns its own handle.
        fake.otherHandle = QStringLiteral("/org/freedesktop/portal/desktop/request/other/7");
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        portal.start();
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 5; }), "OpenFile");
        settle(); // the reply with the other handle reaches the portal object
        fake.respond(0, {QStringLiteral("file:///srv/a")});
        check(waitFor([&] { return !spy.chosen.isEmpty(); }), "a Response on the returned handle arrives");
        check(spy.chosen == QStringList{QStringLiteral("/srv/a")}, "as chosen(path)");
        fake.otherHandle.clear();
    }

    {
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        portal.start();
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 6; }), "OpenFile");
        settle();
        const QString handle = fake.handle;
        portal.finish();
        check(waitFor([&] { return fake.closedContains(handle); }), "finish() closes the request");
        fake.respond(0, {QStringLiteral("file:///late")});
        settle();
        check(spy.chosen.isEmpty() && spy.cancelled == 0, "and a late Response is ignored");
    }

    {
        // The portal fails the call (e.g. no FileChooser backend).
        fake.failOpen = true;
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        check(portal.start(), "start() with a failing OpenFile");
        check(waitFor([&] { return spy.cancelled == 1; }), "the error is cancelled()");
        check(spy.chosen.isEmpty(), "and nothing chosen");
        fake.failOpen = false;
    }

    {
        // finish() before OpenFile's reply: the reply must not reopen it.
        fake.holdReply = true;
        FolderPortal portal;
        Spy spy;
        listen(portal, spy);
        portal.start();
        check(waitFor([&] { return fake.openCalls.loadAcquire() == 8; }), "OpenFile, reply held");
        portal.finish();
        fake.release();
        settle();
        fake.respond(0, {QStringLiteral("file:///after/finish")});
        settle();
        check(spy.chosen.isEmpty() && spy.cancelled == 0, "a reply after finish() opens nothing");
        fake.holdReply = false;
    }

    fakeThread.quit();
    fakeThread.wait();
    if (g_failures != 0) {
        qCritical("%d check(s) failed", g_failures);
        return 1;
    }
    qInfo("all checks passed");
    return 0;
}
