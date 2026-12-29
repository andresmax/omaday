#pragma once

#include "filepicker.h"

#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QVariantMap>

// Native Linux file chooser over xdg-desktop-portal (org.freedesktop.portal.FileChooser),
// resilient to a portal that stops answering or restarts mid-dialog.
class PortalFilePicker : public FilePicker {
    Q_OBJECT

public:
    explicit PortalFilePicker(QObject *parent = nullptr);
    ~PortalFilePicker() override;

    void openFile(const QString &title, const QString &filterName, const QStringList &patterns) override;

private slots:
    void onPortalResponse(uint response, const QVariantMap &results);

private:
    void cleanupRequest();

    QString m_requestPath;
    QDBusServiceWatcher m_portalWatcher;
    QDBusPendingCallWatcher *m_pendingCall = nullptr;
};
