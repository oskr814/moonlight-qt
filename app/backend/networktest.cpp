#include "networktest.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>

#define IPERF_PATH "/usr/bin/iperf3-darwin"
#define MAX_ATTEMPTS 6
#define RETRY_DELAY_MS 1500

NetworkTest::NetworkTest(QObject* parent)
    : QObject(parent)
{
    connect(&m_Process, &QProcess::finished, this, [this]() {
        Result result = parse(m_Process.readAllStandardOutput(), m_Mbps);
        if (!result.ok && result.error.contains("unable to connect") && --m_AttemptsLeft > 0) {
            int run = m_Run;
            QTimer::singleShot(RETRY_DELAY_MS, this, [this, run]() {
                if (run == m_Run) {
                    attempt();
                }
            });
            return;
        }
        emit finished(result);
    });
    connect(&m_Process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        // Any other error also ends the process, which is handled above
        if (error == QProcess::FailedToStart) {
            Result result;
            result.error = m_Process.errorString();
            emit finished(result);
        }
    });
}

NetworkTest::~NetworkTest()
{
    cancel();
}

void NetworkTest::start(const QString& address, int mbps, int seconds, int port)
{
    cancel();
    m_Mbps = mbps;
    m_AttemptsLeft = MAX_ATTEMPTS;
    // Datagrams as big as those of the video, sent by the PC
    m_Arguments = { "--client", address, "--port", QString::number(port), "--udp", "--reverse",
                    "--bitrate", QString::number(mbps) + "M", "--length", "1392",
                    "--time", QString::number(seconds), "--interval", "0.1", "--connect-timeout", "3000", "--json" };
    attempt();
}

void NetworkTest::attempt()
{
    m_Process.start(IPERF_PATH, m_Arguments);
}

void NetworkTest::cancel()
{
    m_Run++;
    if (m_Process.state() != QProcess::NotRunning) {
        QSignalBlocker blocker(m_Process);
        m_Process.kill();
        m_Process.waitForFinished(1000);
        m_Process.readAllStandardOutput();
    }
}

NetworkTest::Result::Quality NetworkTest::Result::quality() const
{
    if (!ok || lostPercent >= 2 || receivedMbps < sentMbps * 0.9) {
        return Poor;
    }
    return enough() && stalls == 0 && jitterMs < 5 ? Smooth : Uneven;
}

NetworkTest::Result NetworkTest::parse(const QByteArray& output, double sentMbps)
{
    Result result;
    result.sentMbps = sentMbps;

    QJsonObject root = QJsonDocument::fromJson(output).object();
    result.error = root["error"].toString();
    QJsonObject sum = root["end"].toObject()["sum"].toObject();
    if (!result.error.isEmpty() || sum["packets"].toDouble() <= 0) {
        if (result.error.isEmpty()) {
            result.error = "no data received";
        }
        return result;
    }

    result.ok = true;
    result.lostPercent = sum["lost_percent"].toDouble();
    result.jitterMs = sum["jitter_ms"].toDouble();
    // The total may be what was sent, so take the losses into account
    result.receivedMbps = qMin(sum["bits_per_second"].toDouble() / 1e6, sentMbps * (1 - result.lostPercent / 100));

    const QJsonArray intervals = root["intervals"].toArray();
    // The first one includes the start of the test, and the last one may be too short
    for (int i = 1; i < intervals.size(); i++) {
        QJsonObject slot = intervals[i].toObject()["sum"].toObject();
        if (slot["seconds"].toDouble() > 0.05 &&
                (slot["bits_per_second"].toDouble() / 1e6 < sentMbps * 0.7 || slot["lost_percent"].toDouble() > 5)) {
            result.stalls++;
        }
    }
    return result;
}
