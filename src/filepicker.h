#pragma once

#include <QObject>
#include <QString>
#include <QStringList>

// Abstract native file/folder picker so tests can inject a fake without touching D-Bus.
class FilePicker : public QObject {
    Q_OBJECT

public:
    explicit FilePicker(QObject *parent = nullptr) : QObject(parent) {}
    ~FilePicker() override = default;

    virtual void openFile(const QString &title, const QString &filterName, const QStringList &patterns) = 0;
    virtual void openFolder(const QString &title) = 0;

signals:
    void fileSelected(const QString &path);
    void folderSelected(const QString &path);
    void cancelled();
    void failed(const QString &error);
};
