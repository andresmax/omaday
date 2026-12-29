#pragma once

#include "filepicker.h"

#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QVariantMap>

// Native Linux file and folder chooser over xdg-desktop-portal
// (org.freedesktop.portal.FileChooser), resilient to portal disconnects.
class PortalFilePicker : public FilePicker {
    Q_OBJECT

public:
    explicit PortalFilePicker(QObject *parent = nullptr);
    ~PortalFilePicker() override;

    void openFile(const QString &title, const QString &filterName, const QStringList &patterns) override;
    void openFolder(const QString &title) override;

private slots:
    void onPortalResponse(uint response, const QVariantMap &results);

private:
    void startRequest(const QString &title, bool directory, const QString &filterName, const QStringList &patterns);
    void cleanupRequest();

    QString m_requestPath;
    bool m_pickingDirectory = false;
    QDBusServiceWatcher m_portalWatcher;
    QDBusPendingCallWatcher *m_pendingCall = nullptr;
};
