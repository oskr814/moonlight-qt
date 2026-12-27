#pragma once

#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QUrl>

#include <functional>

// Minimal client for the Home Assistant REST API
class HomeAssistantClient : public QObject
{
    Q_OBJECT

public:
    // On failure, error holds a message suitable for display. It never contains the token.
    using Callback = std::function<void(bool ok, const QString& error, const QJsonObject& body)>;

    explicit HomeAssistantClient(QObject* parent = nullptr);

    void configure(const QString& baseUrl, const QString& token);

    bool isConfigured() const;

    void getState(const QString& entityId, Callback callback);

    // Checks that the script exists first, because Home Assistant
    // reports success when asked to run a script that doesn't.
    void runScript(const QString& entityId, const QJsonObject& variables, Callback callback);

    void setTimeout(int timeoutMs) { m_TimeoutMs = timeoutMs; }

private:
    void send(const QString& path, const QByteArray* postBody, Callback callback);

    QNetworkAccessManager m_Nam;
    QUrl m_BaseUrl;
    QString m_Token;
    int m_TimeoutMs = 8000;
};
