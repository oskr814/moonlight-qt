#include "homeassistantclient.h"

#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>

HomeAssistantClient::HomeAssistantClient(QObject* parent)
    : QObject(parent)
{
}

void HomeAssistantClient::configure(const QString& baseUrl, const QString& token)
{
    QString url = baseUrl.trimmed();
    while (url.endsWith('/')) {
        url.chop(1);
    }

    m_BaseUrl = QUrl(url, QUrl::StrictMode);
    m_Token = token.trimmed();
}

bool HomeAssistantClient::isConfigured() const
{
    return m_BaseUrl.isValid() && !m_BaseUrl.host().isEmpty() &&
            (m_BaseUrl.scheme() == "http" || m_BaseUrl.scheme() == "https") &&
            !m_Token.isEmpty();
}

void HomeAssistantClient::getState(const QString& entityId, Callback callback)
{
    send("/api/states/" + entityId, nullptr,
         [entityId, callback](bool ok, const QString& error, const QJsonObject& body) {
        if (!ok && error.isEmpty()) {
            callback(false, tr("Home Assistant no tiene la entidad %1.").arg(entityId), body);
        }
        else {
            callback(ok, error, body);
        }
    });
}

void HomeAssistantClient::runScript(const QString& entityId, const QJsonObject& variables, Callback callback)
{
    getState(entityId, [this, entityId, variables, callback](bool ok, const QString& error, const QJsonObject& state) {
        if (!ok) {
            callback(false, error, {});
            return;
        }
        if (state["state"].toString() == "unavailable") {
            callback(false, tr("%1 no está disponible en Home Assistant.").arg(entityId), {});
            return;
        }

        QByteArray body = QJsonDocument(QJsonObject {
            { "entity_id", entityId },
            { "variables", variables },
        }).toJson(QJsonDocument::Compact);
        send("/api/services/script/turn_on", &body, callback);
    });
}

void HomeAssistantClient::send(const QString& path, const QByteArray* postBody, Callback callback)
{
    if (!isConfigured()) {
        callback(false, tr("Falta configurar la URL o el token de Home Assistant."), {});
        return;
    }

    QUrl url(m_BaseUrl);
    url.setPath(m_BaseUrl.path() + path);

    QNetworkRequest request(url);
    request.setRawHeader("Authorization", "Bearer " + m_Token.toUtf8());
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setTransferTimeout(m_TimeoutMs);
    // Never forward the token to wherever a redirect points
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);

    QNetworkReply* reply = postBody ? m_Nam.post(request, *postBody) : m_Nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [reply, callback]() {
        reply->deleteLater();

        int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 401 || status == 403) {
            callback(false, tr("Home Assistant rechazó el token."), {});
        }
        else if (status == 404) {
            // An empty error tells getState() that the entity is missing
            callback(false, QString(), {});
        }
        else if (status >= 300 && status < 400) {
            callback(false, tr("Home Assistant redirige a otra dirección. Revisa la URL."), {});
        }
        else if (status == 0) {
            callback(false, tr("No se pudo conectar con Home Assistant: %1").arg(reply->errorString()), {});
        }
        else if (status < 200 || status >= 300 || reply->error() != QNetworkReply::NoError) {
            callback(false, tr("Home Assistant devolvió el error %1.").arg(status), {});
        }
        else {
            callback(true, QString(), QJsonDocument::fromJson(reply->readAll()).object());
        }
    });
}
