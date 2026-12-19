// See folder_portal.h. The request's handle is predicted from a
// handle_token and watched before OpenFile is sent, as the portal
// documentation asks, so a fast Response is not missed; a portal that
// returns another handle gets that one watched instead.

#include "folder_portal.h"

#include <QtQml/qqml.h>

#include <QtCore/QByteArray>
#include <QtCore/QDebug>
#include <QtCore/QStringList>
#include <QtCore/QVariant>
#include <QtDBus/QDBusConnection>
#include <QtDBus/QDBusMessage>
#include <QtDBus/QDBusObjectPath>
#include <QtDBus/QDBusPendingCallWatcher>
#include <QtDBus/QDBusPendingReply>
#include <QtDBus/QDBusVariant>

namespace {

const char kService[] = "org.freedesktop.portal.Desktop";
const char kPath[] = "/org/freedesktop/portal/desktop";
const char kFileChooser[] = "org.freedesktop.portal.FileChooser";
const char kRequest[] = "org.freedesktop.portal.Request";
// The version probe blocks the UI thread; never longer than this.
const int kProbeTimeoutMs = 1000;

unsigned int g_tokens = 0;

// The FileChooser's version, 0 when there is none (or it does not answer).
unsigned int fileChooserVersion()
{
    QDBusMessage get = QDBusMessage::createMethodCall(QLatin1String(kService), QLatin1String(kPath),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Get"));
    get << QLatin1String(kFileChooser) << QStringLiteral("version");
    const QDBusMessage reply = QDBusConnection::sessionBus().call(get, QDBus::Block, kProbeTimeoutMs);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return 0;
    }
    return reply.arguments().constFirst().value<QDBusVariant>().variant().toUInt();
}

} // namespace

FolderPortal::FolderPortal(QObject* parent)
    : QObject(parent)
{
}

FolderPortal::~FolderPortal()
{
    finish();
}

bool FolderPortal::start()
{
    // A request still open (its dialog lost, or the portal gone without an
    // answer) would leave Save dead: close it and ask again.
    finish();
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || fileChooserVersion() < kMinVersion) {
        return false;
    }

    const QString token = QStringLiteral("envio%1").arg(++g_tokens);
    QString sender = bus.baseService();
    sender.remove(0, 1).replace(QLatin1Char('.'), QLatin1Char('_'));
    watch(QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token));

    QVariantMap options;
    options.insert(QStringLiteral("handle_token"), token);
    options.insert(QStringLiteral("directory"), true);
    options.insert(QStringLiteral("multiple"), false);
    options.insert(QStringLiteral("modal"), true);
    if (m_folder.isLocalFile()) {
        // A byte string with its NUL, as the portal documents it.
        options.insert(QStringLiteral("current_folder"), m_folder.toLocalFile().toLocal8Bit().append('\0'));
    }
    QDBusMessage open = QDBusMessage::createMethodCall(QLatin1String(kService), QLatin1String(kPath),
                                                       QLatin1String(kFileChooser), QStringLiteral("OpenFile"));
    // No parent window handle: Qt 5 cannot export a Wayland one.
    open << QString() << m_title << options;
    const QString asked = m_request;
    auto* call = new QDBusPendingCallWatcher(bus.asyncCall(open), this);
    connect(call, &QDBusPendingCallWatcher::finished, this, [this, asked](QDBusPendingCallWatcher* w) {
        w->deleteLater();
        const QDBusPendingReply<QDBusObjectPath> reply = *w;
        if (m_request != asked) {
            return; // finished, or answered, before this reply came
        }
        if (reply.isError()) {
            qWarning() << "The folder portal did not open:" << reply.error().message();
            unwatch();
            Q_EMIT cancelled();
            return;
        }
        const QString handle = reply.value().path();
        if (handle != m_request) {
            unwatch();
            watch(handle);
        }
    });
    return true;
}

void FolderPortal::finish()
{
    if (m_request.isEmpty()) {
        return;
    }
    const QDBusMessage close = QDBusMessage::createMethodCall(QLatin1String(kService), m_request,
                                                              QLatin1String(kRequest), QStringLiteral("Close"));
    unwatch();
    QDBusConnection::sessionBus().asyncCall(close);
}

void FolderPortal::onResponse(uint response, const QVariantMap& results)
{
    if (m_request.isEmpty()) {
        return;
    }
    unwatch();
    // 0: the user chose; 1: cancelled; 2: ended another way.
    const QStringList uris = results.value(QStringLiteral("uris")).toStringList();
    const QString path = response == 0 && !uris.isEmpty() ? QUrl(uris.constFirst()).toLocalFile() : QString();
    if (path.isEmpty()) {
        if (response == 0) {
            qWarning() << "The folder portal answered with no local folder:" << uris;
        }
        Q_EMIT cancelled();
        return;
    }
    Q_EMIT chosen(path);
}

void FolderPortal::watch(const QString& handle)
{
    m_request = handle;
    QDBusConnection::sessionBus().connect(QLatin1String(kService), handle, QLatin1String(kRequest),
                                          QStringLiteral("Response"), this,
                                          SLOT(onResponse(uint, QVariantMap)));
}

void FolderPortal::unwatch()
{
    QDBusConnection::sessionBus().disconnect(QLatin1String(kService), m_request, QLatin1String(kRequest),
                                             QStringLiteral("Response"), this,
                                             SLOT(onResponse(uint, QVariantMap)));
    m_request.clear();
}

void FolderPortal::registerQmlType()
{
    qmlRegisterType<FolderPortal>("Envio.Portal", 1, 0, "FolderPortal");
}
