#include "portalfilepicker.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QList>
#include <QUrl>
#include <QUuid>

namespace {

struct FilterRule {
    uint type = 0; // 0 = glob pattern
    QString pattern;
};

struct PortalFilter {
    QString name;
    QList<FilterRule> rules;
};

} // namespace

Q_DECLARE_METATYPE(FilterRule)
Q_DECLARE_METATYPE(QList<FilterRule>)
Q_DECLARE_METATYPE(PortalFilter)
Q_DECLARE_METATYPE(QList<PortalFilter>)

static QDBusArgument &operator<<(QDBusArgument &arg, const FilterRule &rule) {
    arg.beginStructure();
    arg << rule.type << rule.pattern;
    arg.endStructure();
    return arg;
}

static const QDBusArgument &operator>>(const QDBusArgument &arg, FilterRule &rule) {
    arg.beginStructure();
    arg >> rule.type >> rule.pattern;
    arg.endStructure();
    return arg;
}

static QDBusArgument &operator<<(QDBusArgument &arg, const PortalFilter &filter) {
    arg.beginStructure();
    arg << filter.name << filter.rules;
    arg.endStructure();
    return arg;
}

static const QDBusArgument &operator>>(const QDBusArgument &arg, PortalFilter &filter) {
    arg.beginStructure();
    arg >> filter.name >> filter.rules;
    arg.endStructure();
    return arg;
}

namespace {

constexpr char kPortalService[] = "org.freedesktop.portal.Desktop";
constexpr char kPortalPath[] = "/org/freedesktop/portal/desktop";
constexpr char kFileChooserIface[] = "org.freedesktop.portal.FileChooser";
constexpr char kRequestIface[] = "org.freedesktop.portal.Request";

void registerPortalMetaTypes() {
    static const bool registered = [] {
        qDBusRegisterMetaType<FilterRule>();
        qDBusRegisterMetaType<QList<FilterRule>>();
        qDBusRegisterMetaType<PortalFilter>();
        qDBusRegisterMetaType<QList<PortalFilter>>();
        return true;
    }();
    Q_UNUSED(registered);
}

} // namespace

PortalFilePicker::PortalFilePicker(QObject *parent)
    : FilePicker(parent),
      m_portalWatcher(kPortalService, QDBusConnection::sessionBus(), QDBusServiceWatcher::WatchForUnregistration) {
    registerPortalMetaTypes();
    connect(&m_portalWatcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        if (!m_requestPath.isEmpty() || m_pendingCall) {
            cleanupRequest();
            emit failed(QStringLiteral("Desktop file picker portal disconnected."));
        }
    });
}

PortalFilePicker::~PortalFilePicker() {
    cleanupRequest();
}

void PortalFilePicker::cleanupRequest() {
    if (m_pendingCall) {
        m_pendingCall->disconnect();
        m_pendingCall->deleteLater();
        m_pendingCall = nullptr;
    }
    if (!m_requestPath.isEmpty()) {
        QDBusConnection::sessionBus().disconnect(
            kPortalService, m_requestPath, kRequestIface, "Response",
            this, SLOT(onPortalResponse(uint,QVariantMap)));
        m_requestPath.clear();
    }
}

void PortalFilePicker::openFile(const QString &title, const QString &filterName, const QStringList &patterns) {
    startRequest(title, false, filterName, patterns);
}

void PortalFilePicker::openFolder(const QString &title) {
    startRequest(title, true, {}, {});
}

void PortalFilePicker::startRequest(const QString &title, bool directory,
                                    const QString &filterName, const QStringList &patterns) {
    cleanupRequest();
    m_pickingDirectory = directory;

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        emit failed(QStringLiteral("Session D-Bus is not available."));
        return;
    }

    const QString token = "omaday_" + QUuid::createUuid().toString(QUuid::Id128);
    QString sender = bus.baseService();
    if (sender.startsWith(':'))
        sender.remove(0, 1);
    sender.replace('.', '_');
    m_requestPath = QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token);

    bus.connect(kPortalService, m_requestPath, kRequestIface, "Response",
                this, SLOT(onPortalResponse(uint,QVariantMap)));

    QVariantMap options;
    options.insert("handle_token", token);
    options.insert("modal", true);
    options.insert("multiple", false);
    if (directory) {
        options.insert("directory", true);
    } else if (!patterns.isEmpty()) {
        PortalFilter filter;
        filter.name = filterName.isEmpty() ? QStringLiteral("Files") : filterName;
        for (const QString &pat : patterns)
            filter.rules.append(FilterRule{0, pat});
        QList<PortalFilter> filters{filter};
        options.insert("filters", QVariant::fromValue(filters));
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(kPortalService, kPortalPath, kFileChooserIface, "OpenFile");
    msg << QString() << title << options;

    QDBusPendingCall call = bus.asyncCall(msg);
    m_pendingCall = new QDBusPendingCallWatcher(call, this);
    connect(m_pendingCall, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        if (w == m_pendingCall)
            m_pendingCall = nullptr;
        const QDBusPendingReply<QDBusObjectPath> reply = *w;
        if (reply.isError()) {
            cleanupRequest();
            emit failed(QStringLiteral("Could not open file chooser: %1").arg(reply.error().message()));
            return;
        }
        const QString actualPath = reply.value().path();
        if (!actualPath.isEmpty() && actualPath != m_requestPath) {
            QDBusConnection bus = QDBusConnection::sessionBus();
            bus.disconnect(kPortalService, m_requestPath, kRequestIface, "Response",
                           this, SLOT(onPortalResponse(uint,QVariantMap)));
            m_requestPath = actualPath;
            bus.connect(kPortalService, m_requestPath, kRequestIface, "Response",
                        this, SLOT(onPortalResponse(uint,QVariantMap)));
        }
    });
}

void PortalFilePicker::onPortalResponse(uint response, const QVariantMap &results) {
    const bool dir = m_pickingDirectory;
    cleanupRequest();
    if (response != 0) {
        emit cancelled();
        return;
    }
    const QStringList uris = results.value("uris").toStringList();
    if (uris.isEmpty()) {
        emit cancelled();
        return;
    }
    const QString localPath = QUrl(uris.first()).toLocalFile();
    if (localPath.isEmpty()) {
        emit failed(QStringLiteral("Selected path is not a local path."));
        return;
    }
    if (dir)
        emit folderSelected(localPath);
    else
        emit fileSelected(localPath);
}
