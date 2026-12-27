#include "homeassistantclient.h"

#include <QTcpServer>
#include <QTcpSocket>
#include <QtTest>

// Home Assistant stand-in that gives the same reply to every
// request for a path, and records what it received
class FakeServer : public QTcpServer
{
public:
    QMap<QByteArray, QByteArray> replies;
    QList<QByteArray> requests;

    FakeServer()
    {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this]() {
            QTcpSocket* socket = nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, this, [this, socket]() {
                QByteArray data = socket->property("data").toByteArray() + socket->readAll();
                socket->setProperty("data", data);
                int end = data.indexOf("\r\n\r\n");
                static const QRegularExpression lengthHeader("content-length: (\\d+)", QRegularExpression::CaseInsensitiveOption);
                int length = lengthHeader.match(QString::fromLatin1(data)).captured(1).toInt();
                if (end < 0 || data.size() < end + 4 + length) {
                    return;
                }
                requests.append(data);
                QByteArray reply = replies.value(data.split(' ')[1], "404 Not Found\r\n\r\n");
                if (!reply.isEmpty()) {
                    socket->write("HTTP/1.1 " + reply.replace("\r\n\r\n", "\r\nConnection: close\r\n\r\n"));
                    socket->disconnectFromHost();
                }
            });
        });
    }

    QString url() const { return QString("http://127.0.0.1:%1").arg(serverPort()); }
};

struct Result
{
    bool done = false;
    bool ok = false;
    QString error;
    QJsonObject body;
};

class TestHomeAssistant : public QObject
{
    Q_OBJECT

private:
    Result run(HomeAssistantClient& client, bool script = true)
    {
        Result result;
        auto callback = [&result](bool ok, const QString& error, const QJsonObject& body) {
            result = { true, ok, error, body };
        };
        if (script) {
            client.runScript("script.x", {{ "minutos", 30 }}, callback);
        }
        else {
            client.getState("script.x", callback);
        }
        [&]() { QTRY_VERIFY_WITH_TIMEOUT(result.done, 5000); }();
        return result;
    }

private slots:
    void runsScript()
    {
        FakeServer server;
        server.replies["/api/states/script.x"] = "200 OK\r\n\r\n{\"state\":\"off\"}";
        server.replies["/api/services/script/turn_on"] = "200 OK\r\n\r\n[]";
        HomeAssistantClient client;
        client.configure(server.url() + "/ ", " secreto ");
        QVERIFY(run(client).ok);
        QCOMPARE(server.requests.size(), 2);
        QVERIFY(server.requests[1].toLower().contains("authorization: bearer secreto\r\n"));
        QVERIFY(server.requests[1].endsWith("{\"entity_id\":\"script.x\",\"variables\":{\"minutos\":30}}"));
    }

    void reportsMissingEntityWithoutRunning()
    {
        FakeServer server;
        HomeAssistantClient client;
        client.configure(server.url(), "t");
        Result result = run(client);
        QVERIFY(!result.ok);
        QVERIFY(result.error.contains("script.x"));
        QCOMPARE(server.requests.size(), 1);
    }

    void reportsBadToken()
    {
        FakeServer server;
        server.replies["/api/states/script.x"] = "401 Unauthorized\r\n\r\n";
        HomeAssistantClient client;
        client.configure(server.url(), "secreto");
        Result result = run(client);
        QVERIFY(!result.ok);
        QVERIFY(result.error.contains("token"));
        QVERIFY(!result.error.contains("secreto"));
    }

    void doesNotFollowRedirects()
    {
        FakeServer other, server;
        server.replies["/api/states/script.x"] = "302 Found\r\nLocation: " + other.url().toUtf8() + "/\r\n\r\n";
        HomeAssistantClient client;
        client.configure(server.url(), "t");
        QVERIFY(!run(client).ok);
        QCOMPARE(other.requests.size(), 0);
    }

    void timesOut()
    {
        FakeServer server;
        server.replies["/api/states/script.x"] = "";
        HomeAssistantClient client;
        client.configure(server.url(), "t");
        client.setTimeout(500);
        Result result = run(client);
        QVERIFY(!result.ok);
        QVERIFY(!result.error.isEmpty());
    }

    void reportsUnreachable()
    {
        QString url;
        { FakeServer server; url = server.url(); }
        HomeAssistantClient client;
        client.configure(url, "t");
        QVERIFY(!run(client).ok);
    }

    void readsState()
    {
        FakeServer server;
        server.replies["/api/states/script.x"] = "200 OK\r\n\r\n{\"state\":\"active\"}";
        HomeAssistantClient client;
        client.configure(server.url(), "t");
        Result result = run(client, false);
        QVERIFY(result.ok);
        QCOMPARE(result.body["state"].toString(), "active");
    }

    void requiresConfiguration()
    {
        HomeAssistantClient client;
        QVERIFY(!client.isConfigured());
        client.configure("homeassistant.local:8123", "t");
        QVERIFY(!client.isConfigured());
        QVERIFY(!run(client).ok);
    }
};

QTEST_GUILESS_MAIN(TestHomeAssistant)
#include "tst_homeassistant.moc"
