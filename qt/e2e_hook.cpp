// See e2e_hook.h. Selectors: space-separated steps, each step matches a
// descendant of the previous match. A step is an objectName, with a trailing
// `*` for a prefix, and optional `[prop=value]` (equal) or `[prop~=value]`
// (contains) tests on its properties. Only visible items match.

#include "e2e_hook.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QKeyEvent>
#include <QLocalServer>
#include <QLocalSocket>
#include <QMetaObject>
#include <QMouseEvent>
#include <QObject>
#include <QPointF>
#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QString>
#include <QStringList>
#include <QVariant>
#include <QVector>

namespace {

struct Test {
    QString prop;
    QString value;
    bool contains;
};

struct Step {
    QString name;
    bool prefix = false;
    QVector<Test> tests;
};

QStringList splitSelector(const QString& sel)
{
    QStringList parts;
    QString cur;
    int depth = 0;
    for (const QChar c : sel) {
        if (c == QLatin1Char('[')) ++depth;
        if (c == QLatin1Char(']')) --depth;
        if (c == QLatin1Char(' ') && depth == 0) {
            if (!cur.isEmpty()) parts << cur;
            cur.clear();
        } else {
            cur += c;
        }
    }
    if (!cur.isEmpty()) parts << cur;
    return parts;
}

QVector<Step> parseSelector(const QString& sel)
{
    static const QRegularExpression stepRe(QStringLiteral(R"(^([A-Za-z0-9_\-]+)(\*?)((?:\[[^\]]+\])*)$)"));
    static const QRegularExpression testRe(QStringLiteral(R"(\[([A-Za-z0-9_.]+)(~?)=([^\]]*)\])"));
    QVector<Step> steps;
    for (const QString& part : splitSelector(sel)) {
        const QRegularExpressionMatch m = stepRe.match(part);
        if (!m.hasMatch()) return {};
        Step step;
        step.name = m.captured(1);
        step.prefix = m.captured(2) == QLatin1String("*");
        auto it = testRe.globalMatch(m.captured(3));
        while (it.hasNext()) {
            const QRegularExpressionMatch t = it.next();
            step.tests.append({t.captured(1), t.captured(3), t.captured(2) == QLatin1String("~")});
        }
        steps.append(step);
    }
    return steps;
}

bool matches(const QQuickItem* item, const Step& step)
{
    if (!item->isVisible()) return false;
    const QString name = item->objectName();
    if (step.prefix ? !name.startsWith(step.name) : name != step.name) return false;
    for (const Test& t : step.tests) {
        const QString v = item->property(t.prop.toUtf8().constData()).toString();
        if (t.contains ? !v.contains(t.value) : v != t.value) return false;
    }
    return true;
}

void collect(const QQuickItem* root, const Step& step, QVector<QQuickItem*>& out)
{
    for (QQuickItem* child : root->childItems()) {
        if (matches(child, step)) out.append(child);
        collect(child, step, out);
    }
}

QQuickWindow* mainWindow()
{
    const QList<QWindow*> windows = QGuiApplication::allWindows();
    for (QWindow* w : windows) {
        auto* q = qobject_cast<QQuickWindow*>(w);
        if (q != nullptr && q->isVisible() && q->transientParent() == nullptr) return q;
    }
    return nullptr;
}

QVector<QQuickItem*> find(QQuickWindow* window, const QString& sel)
{
    const QVector<Step> steps = parseSelector(sel);
    if (steps.isEmpty()) return {};
    QVector<QQuickItem*> level{window->contentItem()};
    for (const Step& step : steps) {
        QVector<QQuickItem*> next;
        for (const QQuickItem* root : level) collect(root, step, next);
        level = next;
    }
    return level;
}

QJsonObject describe(const QQuickItem* item)
{
    const QPointF topLeft = item->mapToScene(QPointF(0, 0));
    return {{QStringLiteral("name"), item->objectName()},
            {QStringLiteral("x"), topLeft.x()},
            {QStringLiteral("y"), topLeft.y()},
            {QStringLiteral("w"), item->width()},
            {QStringLiteral("h"), item->height()},
            {QStringLiteral("enabled"), item->isEnabled()}};
}

QJsonObject fail(const QString& why)
{
    return {{QStringLiteral("ok"), false}, {QStringLiteral("error"), why}};
}

QJsonObject ok(QJsonObject extra = {})
{
    extra.insert(QStringLiteral("ok"), true);
    return extra;
}

void sendKey(QQuickWindow* window, int key, const QString& text)
{
    QKeyEvent press(QEvent::KeyPress, key, Qt::NoModifier, text);
    QKeyEvent release(QEvent::KeyRelease, key, Qt::NoModifier, text);
    QCoreApplication::sendEvent(window, &press);
    QCoreApplication::sendEvent(window, &release);
}

int namedKey(const QString& name)
{
    static const QHash<QString, int> keys{{QStringLiteral("Return"), Qt::Key_Return},
                                          {QStringLiteral("Escape"), Qt::Key_Escape},
                                          {QStringLiteral("Tab"), Qt::Key_Tab},
                                          {QStringLiteral("Backspace"), Qt::Key_Backspace}};
    return keys.value(name, 0);
}

QJsonObject click(QQuickWindow* window, const QQuickItem* item)
{
    if (item->width() <= 0 || item->height() <= 0) return fail(QStringLiteral("the item has no size"));
    const QPointF at = item->mapToScene(QPointF(item->width() / 2, item->height() / 2));
    QMouseEvent move(QEvent::MouseMove, at, Qt::NoButton, Qt::NoButton, Qt::NoModifier);
    QMouseEvent press(QEvent::MouseButtonPress, at, Qt::LeftButton, Qt::LeftButton, Qt::NoModifier);
    QMouseEvent release(QEvent::MouseButtonRelease, at, Qt::LeftButton, Qt::NoButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &move);
    QCoreApplication::sendEvent(window, &press);
    QCoreApplication::sendEvent(window, &release);
    return ok();
}

QJsonObject typeText(QQuickWindow* window, QQuickItem* item, const QString& text, bool replace)
{
    QMetaObject::invokeMethod(item, "forceActiveFocus", Qt::DirectConnection);
    // Typing over a selection replaces it, as a person would after select-all.
    if (replace) QMetaObject::invokeMethod(item, "selectAll", Qt::DirectConnection);
    for (const QChar c : text) {
        if (c == QLatin1Char('\n')) {
            sendKey(window, Qt::Key_Return, QStringLiteral("\r"));
        } else {
            sendKey(window, 0, QString(c));
        }
    }
    return ok();
}

QJsonObject run(const QJsonObject& req)
{
    const QString cmd = req.value(QStringLiteral("cmd")).toString();
    QQuickWindow* window = mainWindow();
    if (window == nullptr) return fail(QStringLiteral("no window yet"));
    if (cmd == QLatin1String("ping")) return ok();
    if (cmd == QLatin1String("shot")) {
        const bool saved = window->grabWindow().save(req.value(QStringLiteral("path")).toString());
        return saved ? ok() : fail(QStringLiteral("could not save the screenshot"));
    }
    if (cmd == QLatin1String("key")) {
        const int key = namedKey(req.value(QStringLiteral("key")).toString());
        if (key == 0) return fail(QStringLiteral("unknown key"));
        sendKey(window, key, key == Qt::Key_Return ? QStringLiteral("\r") : QString());
        return ok();
    }
    const QString sel = req.value(QStringLiteral("sel")).toString();
    const QVector<QQuickItem*> items = find(window, sel);
    if (cmd == QLatin1String("find")) {
        QJsonArray list;
        for (int i = 0; i < items.size() && i < 50; ++i) list.append(describe(items[i]));
        return ok({{QStringLiteral("count"), items.size()}, {QStringLiteral("items"), list}});
    }
    const int nth = req.value(QStringLiteral("nth")).toInt(0);
    if (nth < 0 || nth >= items.size()) return fail(QStringLiteral("no visible item for ") + sel);
    QQuickItem* item = items[nth];
    if (cmd == QLatin1String("get")) {
        const QVariant v = item->property(req.value(QStringLiteral("prop")).toString().toUtf8().constData());
        const QJsonValue json = QJsonValue::fromVariant(v);
        return ok({{QStringLiteral("value"), json.isNull() ? QJsonValue(v.toString()) : json}});
    }
    if (cmd == QLatin1String("click")) return click(window, item);
    if (cmd == QLatin1String("type")) {
        return typeText(window, item, req.value(QStringLiteral("text")).toString(),
                        req.value(QStringLiteral("replace")).toBool());
    }
    return fail(QStringLiteral("unknown command ") + cmd);
}

class Hook : public QObject
{
public:
    Hook(const QString& path, QObject* parent) : QObject(parent)
    {
        QLocalServer::removeServer(path);
        server_.setSocketOptions(QLocalServer::UserAccessOption);
        if (!server_.listen(path)) qFatal("e2e hook: cannot listen on %s", qPrintable(path));
        QObject::connect(&server_, &QLocalServer::newConnection, this, [this] {
            QLocalSocket* socket = server_.nextPendingConnection();
            QObject::connect(socket, &QLocalSocket::readyRead, socket, [socket] {
                while (socket->canReadLine()) {
                    const QJsonDocument doc = QJsonDocument::fromJson(socket->readLine());
                    const QJsonObject reply =
                        doc.isObject() ? run(doc.object()) : fail(QStringLiteral("not a JSON object"));
                    socket->write(QJsonDocument(reply).toJson(QJsonDocument::Compact) + '\n');
                }
            });
            QObject::connect(socket, &QLocalSocket::disconnected, socket, &QObject::deleteLater);
        });
    }

private:
    QLocalServer server_;
};

} // namespace

void envioInstallE2eHook(QQmlApplicationEngine& engine)
{
    const QString path = qEnvironmentVariable("ENVIO_E2E_SOCKET");
    if (path.isEmpty()) return;
    new Hook(path, &engine);
}
