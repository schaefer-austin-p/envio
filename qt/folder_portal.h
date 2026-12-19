// The desktop's folder picker through xdg-desktop-portal's FileChooser,
// called directly over QtDBus. Qt 5's Qt.labs.platform FolderDialog cannot
// be used with the portal: its `folder` is the folder the dialog started in,
// never the one the portal answered with (QQuickPlatformFolderDialog reads
// directory(), the portal's answer is only in selectedFiles()), so a save
// went nowhere. Registered for QML as Envio.Portal's FolderPortal and
// wrapped by qml/platform/PortalFolderDialog.qml, with the interface of
// bindle's Platform/FolderDialogExport.qml. No logic beyond the call.
#pragma once

#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QUrl>
#include <QtCore/QVariantMap>

class FolderPortal : public QObject {
    Q_OBJECT
    // The dialog's title; empty, the portal's own.
    Q_PROPERTY(QString title MEMBER m_title NOTIFY titleChanged)
    // Where the dialog starts (a file:// URL); empty, the portal's choice.
    Q_PROPERTY(QUrl folder MEMBER m_folder NOTIFY folderChanged)

public:
    explicit FolderPortal(QObject* parent = nullptr);
    ~FolderPortal() override;

    // Registers the type as Envio.Portal 1.0's FolderPortal (the app and
    // envio-qmltest both call it, so the QML tests load the real wrapper).
    static void registerQmlType();

    // The FileChooser version that can pick folders (the `directory` option).
    static constexpr unsigned int kMinVersion = 3;

    // Asks the portal for a folder; chosen() or cancelled() follows. False,
    // and no signal, when there is no FileChooser of version 3 or later on
    // the session bus, so the caller can try another dialog. A request still
    // open is closed first (no signal for it).
    Q_INVOKABLE bool start();
    // Closes an open request; no signal follows.
    Q_INVOKABLE void finish();

Q_SIGNALS:
    // The folder the user picked, as a local path.
    void chosen(const QString& path);
    void cancelled();
    void titleChanged();
    void folderChanged();

private Q_SLOTS:
    void onResponse(uint response, const QVariantMap& results);

private:
    void watch(const QString& handle);
    void unwatch();

    QString m_title;
    QUrl m_folder;
    // The open request's object path; empty when none is open.
    QString m_request;
};
