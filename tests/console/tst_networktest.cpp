// Runs the network test against the iperf3 that comes with macOS
#include "networktest.h"

#include <QSignalSpy>
#include <QTest>
#include <QTimer>

class TestNetworkTest : public QObject
{
    Q_OBJECT

    static const int k_Port = 45201;

    static NetworkTest::Result wait(NetworkTest& test, int timeout)
    {
        NetworkTest::Result result;
        bool done = false;
        connect(&test, &NetworkTest::finished, &test, [&](const NetworkTest::Result& r) { result = r; done = true; });
        if (!QTest::qWaitFor([&]() { return done; }, timeout)) {
            result.error = "timeout";
        }
        return result;
    }

private slots:
    void measures()
    {
        QProcess server;
        // It starts late, like the one on the PC
        QTimer::singleShot(1000, &server, [&]() { server.start("/usr/bin/iperf3-darwin", { "-s", "-1", "-p", QString::number(k_Port) }); });
        NetworkTest test;
        test.start("127.0.0.1", 60, 2, k_Port);
        auto result = wait(test, 15000);
        QVERIFY2(result.ok, qPrintable(result.error));
        QVERIFY(result.enough());
        QCOMPARE(result.stalls, 0);
        QCOMPARE(result.quality(), NetworkTest::Result::Smooth);
        QVERIFY(result.receivedMbps > 57 && result.receivedMbps <= 60);
        // The server leaves after one test
        QVERIFY(server.state() == QProcess::NotRunning || server.waitForFinished(3000));
    }

    void reportsMissingServer()
    {
        NetworkTest test;
        test.start("127.0.0.1", 60, 2, k_Port + 1);
        auto result = wait(test, 20000);
        QVERIFY(!result.ok);
        QVERIFY2(result.error.contains("unable to connect"), qPrintable(result.error));
    }

    void cancels()
    {
        NetworkTest test;
        QSignalSpy spy(&test, &NetworkTest::finished);
        test.start("127.0.0.1", 60, 2, k_Port + 2);
        QTest::qWait(300);
        test.cancel();
        QTest::qWait(2500);
        QCOMPARE(spy.count(), 0);
    }

    void grades_data()
    {
        QTest::addColumn<QList<double>>("slots_");
        QTest::addColumn<double>("lost");
        QTest::addColumn<int>("stalls");
        QTest::addColumn<int>("quality");
        QTest::newRow("smooth") << QList<double> { 60, 60, 59, 61 } << 0.1 << 0 << int(NetworkTest::Result::Smooth);
        QTest::newRow("start doesn't count") << QList<double> { 10, 60, 60, 60 } << 0.0 << 0 << int(NetworkTest::Result::Smooth);
        QTest::newRow("hitches") << QList<double> { 60, 20, 100, 60, 0, 120 } << 0.0 << 2 << int(NetworkTest::Result::Uneven);
        QTest::newRow("some losses") << QList<double> { 60, 60, 60 } << 1.0 << 0 << int(NetworkTest::Result::Uneven);
        QTest::newRow("many losses") << QList<double> { 60, 60, 60 } << 8.0 << 0 << int(NetworkTest::Result::Poor);
    }

    void grades()
    {
        QFETCH(QList<double>, slots_);
        QFETCH(double, lost);
        QFETCH(int, stalls);
        QFETCH(int, quality);
        QStringList intervals;
        for (double mbps : slots_) {
            intervals << QString(R"({"sum":{"seconds":0.1,"bits_per_second":%1,"lost_percent":0}})").arg(mbps * 1e6, 0, 'f', 0);
        }
        QByteArray json = QString(R"({"intervals":[%1],"end":{"sum":{"bits_per_second":6e7,"packets":100,"lost_percent":%2,"jitter_ms":0.1}}})")
                              .arg(intervals.join(',')).arg(lost).toUtf8();
        auto result = NetworkTest::parse(json, 60);
        QCOMPARE(result.stalls, stalls);
        QCOMPARE(int(result.quality()), quality);
    }

    void parses_data()
    {
        QTest::addColumn<QByteArray>("json");
        QTest::addColumn<bool>("ok");
        QTest::addColumn<bool>("enough");
        QTest::addColumn<double>("received");
        QTest::newRow("clean") << QByteArray(R"({"end":{"sum":{"bits_per_second":6e7,"packets":100,"lost_percent":0,"jitter_ms":0.1}}})") << true << true << 60.0;
        QTest::newRow("losses") << QByteArray(R"({"end":{"sum":{"bits_per_second":6e7,"packets":100,"lost_percent":25,"jitter_ms":3}}})") << true << false << 45.0;
        QTest::newRow("slow") << QByteArray(R"({"end":{"sum":{"bits_per_second":3e7,"packets":100,"lost_percent":0,"jitter_ms":3}}})") << true << false << 30.0;
        QTest::newRow("nothing arrived") << QByteArray(R"({"end":{"sum":{"bits_per_second":0,"packets":0,"lost_percent":0}}})") << false << false << 0.0;
        QTest::newRow("error") << QByteArray(R"({"end":{},"error":"the server is busy"})") << false << false << 0.0;
        QTest::newRow("garbage") << QByteArray("hello") << false << false << 0.0;
    }

    void parses()
    {
        QFETCH(QByteArray, json);
        QFETCH(bool, ok);
        QFETCH(bool, enough);
        QFETCH(double, received);
        auto result = NetworkTest::parse(json, 60);
        QCOMPARE(result.ok, ok);
        QCOMPARE(result.enough(), enough);
        QCOMPARE(result.receivedMbps, received);
        QCOMPARE(result.error.isEmpty(), ok);
    }
};

QTEST_GUILESS_MAIN(TestNetworkTest)
#include "tst_networktest.moc"
