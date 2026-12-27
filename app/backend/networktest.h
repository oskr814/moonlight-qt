#pragma once

#include <QObject>
#include <QProcess>
#include <QString>

// Has the PC send data at a given rate, as a stream would, and measures how much of it
// arrives. It uses the iperf3 that comes with macOS, against an iperf3 server on the PC.
class NetworkTest : public QObject
{
    Q_OBJECT

public:
    struct Result
    {
        bool ok = false;
        QString error;
        double sentMbps = 0;
        double receivedMbps = 0;
        double lostPercent = 0;
        double jitterMs = 0;
        // Tenths of a second in which much of the data was missing: a hitch in the game
        int stalls = 0;

        // Whether the network carried it all
        bool enough() const { return ok && lostPercent < 0.5 && receivedMbps > sentMbps * 0.95; }

        enum Quality { Poor, Uneven, Smooth };
        Quality quality() const;
    };

    explicit NetworkTest(QObject* parent = nullptr);
    ~NetworkTest();

    // The server may take a moment to start, so failed connections are retried for a while
    void start(const QString& address, int mbps, int seconds, int port = 5201);
    void cancel();

    static Result parse(const QByteArray& output, double sentMbps);

signals:
    void finished(const NetworkTest::Result& result);

private:
    void attempt();

    QProcess m_Process;
    QStringList m_Arguments;
    int m_Mbps = 0;
    int m_AttemptsLeft = 0;
    // Incremented to forget about a retry
    int m_Run = 0;
};
