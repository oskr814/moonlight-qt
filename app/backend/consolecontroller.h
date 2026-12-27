#pragma once

#include "homeassistantclient.h"
#include "networktest.h"
#include "computermanager.h"
#include "streaming/session.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QQuickWindow>
#include <QTimer>
#include <QVariantList>

// Drives the console-like flow: power on the plug, wait for the host, start the
// configured app and, later, shut the host down and schedule the plug cut-off.
class ConsoleController : public QObject
{
    Q_OBJECT

public:
    enum Phase
    {
        PhaseMenu,
        PhaseChecking,
        PhasePoweringOn,
        PhaseWaitingHost,
        PhaseClosingApp,
        PhaseSettling,
        PhaseLaunching,
        PhaseStreaming,
        PhaseShuttingDown,
        PhaseScheduling,
        PhaseWaitingOffline,
        PhaseFailed,
    };
    Q_ENUM(Phase)

    Q_PROPERTY(Phase phase READ phase NOTIFY changed)
    // False while the token is being read from the keychain
    Q_PROPERTY(bool ready MEMBER m_Ready NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString notice READ notice NOTIFY changed)
    Q_PROPERTY(int elapsed READ elapsed NOTIFY changed)
    Q_PROPERTY(bool hostOnline READ hostOnline NOTIFY changed)
    Q_PROPERTY(bool appRunning READ appRunning NOTIFY changed)
    Q_PROPERTY(QString hostName READ hostName NOTIFY changed)
    Q_PROPERTY(bool configured READ configured NOTIFY changed)
    Q_PROPERTY(int cutoffSeconds READ cutoffSeconds NOTIFY changed)

    // Network test: "", "starting", "measuring", "done", "error",
    // or "busy" if the PC has another app open, whose name is in networkError
    Q_PROPERTY(QString networkState MEMBER m_NetworkState NOTIFY networkChanged)
    Q_PROPERTY(QString networkError MEMBER m_NetworkError NOTIFY networkChanged)
    // The resolutions tested, with: name, width, height, kbps, sent (Mbps), stalls, lost (%)
    // and quality ("" before its turn, "smooth", "uneven", "poor" or "unknown")
    Q_PROPERTY(QVariantList networkSteps MEMBER m_NetworkSteps NOTIFY networkChanged)
    Q_PROPERTY(int networkStep MEMBER m_NetworkStep NOTIFY networkChanged)
    // Best settings for this network: name, width, height, kbps, and whether it went smoothly
    Q_PROPERTY(QVariantMap networkPick MEMBER m_NetworkPick NOTIFY networkChanged)
    Q_PROPERTY(QString networkSummary MEMBER m_NetworkSummary NOTIFY networkChanged)
    Q_PROPERTY(int networkSeconds READ networkSeconds CONSTANT)

    // Names of the apps in Sunshine
    Q_PROPERTY(QStringList hostApps MEMBER m_HostApps NOTIFY hostAppsChanged)

    // Lower bitrate, in Mbps, to suggest after a session that lost frames. 0 if there's none.
    Q_PROPERTY(int suggestedBitrate MEMBER m_SuggestedBitrate NOTIFY changed)
    Q_PROPERTY(double lostFrames MEMBER m_LostFrames NOTIFY changed)

    // Settings
    Q_PROPERTY(QString networkAppName MEMBER m_NetworkAppName NOTIFY settingsChanged)
    Q_PROPERTY(bool networkHints MEMBER m_NetworkHints NOTIFY settingsChanged)
    Q_PROPERTY(QString haUrl MEMBER m_HaUrl NOTIFY settingsChanged)
    Q_PROPERTY(bool hasToken READ hasToken NOTIFY settingsChanged)
    Q_PROPERTY(QString powerOnScript MEMBER m_PowerOnScript NOTIFY settingsChanged)
    Q_PROPERTY(QString cutoffScript MEMBER m_CutoffScript NOTIFY settingsChanged)
    Q_PROPERTY(QString cutoffTimer MEMBER m_CutoffTimer NOTIFY settingsChanged)
    Q_PROPERTY(QString hostUuid MEMBER m_HostUuid NOTIFY settingsChanged)
    Q_PROPERTY(QString appName MEMBER m_AppName NOTIFY settingsChanged)
    Q_PROPERTY(QString shutdownAppName MEMBER m_ShutdownAppName NOTIFY settingsChanged)
    Q_PROPERTY(int cutoffMinutes MEMBER m_CutoffMinutes NOTIFY settingsChanged)
    Q_PROPERTY(int bootTimeout MEMBER m_BootTimeout NOTIFY settingsChanged)
    Q_PROPERTY(int settleSeconds MEMBER m_SettleSeconds NOTIFY settingsChanged)
    Q_PROPERTY(bool autoStart MEMBER m_AutoStart NOTIFY settingsChanged)
    Q_PROPERTY(bool tvEnabled MEMBER m_TvEnabled NOTIFY settingsChanged)
    Q_PROPERTY(QString tvScript MEMBER m_TvScript NOTIFY settingsChanged)
    Q_PROPERTY(QString tvMac MEMBER m_TvMac NOTIFY settingsChanged)

    explicit ConsoleController(QObject* parent = nullptr);

    Q_INVOKABLE void initialize(ComputerManager* manager);

    Q_INVOKABLE void play();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void retry();
    Q_INVOKABLE void shutDown();
    Q_INVOKABLE void quitRunningAppAndPlay();

    // Called by the UI when a session created by us has ended.
    // error is empty if the user ended the stream normally.
    Q_INVOKABLE void sessionEnded(bool connected, const QString& error);

    // Asks Sunshine for its apps, since the known ones may be out of date
    Q_INVOKABLE void refreshHostApps();
    // closeApp closes whatever is open on the PC first
    Q_INVOKABLE void measureNetwork(bool closeApp = false);
    Q_INVOKABLE void cancelNetworkTest();
    // Changes the video settings to those of a resolution in networkSteps, or to networkPick if it's -1
    Q_INVOKABLE void useNetworkResult(int index = -1);
    // Sets the bitrate, in Mbps, if it isn't 0. Either way, the suggestion goes away.
    Q_INVOKABLE void answerSuggestion(int bitrate);

    Q_INVOKABLE void saveSettings();
    Q_INVOKABLE bool setToken(const QString& token);
    Q_INVOKABLE void testConnection();
    Q_INVOKABLE QVariantList pairedHosts() const;
    Q_INVOKABLE QString openHomeButtonSettings();
    Q_INVOKABLE void refreshCutoff();
    Q_INVOKABLE void coverScreen(QQuickWindow* window);

    Phase phase() const { return m_Phase; }
    QString error() const { return m_Error; }
    QString notice() const { return m_Notice; }
    int elapsed() const;
    bool hostOnline() const;
    bool appRunning() const;
    QString hostName() const;
    bool configured() const;
    int cutoffSeconds() const;
    int networkSeconds() const;
    bool hasToken() const { return !m_Token.isEmpty(); }

signals:
    void changed();
    void settingsChanged();
    void networkChanged();
    void hostAppsChanged();
    void sessionCreated(QString appName, Session* session);
    void otherAppRunning(QString appName);
    void connectionTested(bool ok, QString message);

private:
    NvComputer* findHost() const;
    static bool findApp(NvComputer* host, const QString& name, NvApp& app);
    void setPhase(Phase phase);
    void fail(const QString& error);
    void tick();
    static void launchCommand(NvHTTP& http, const NvComputer& host, int appId);
    void measureStep(bool closeApp);
    void finishNetworkTest();
    void failNetworkTest(const QString& error);
    void networkTestFinished(const NetworkTest::Result& result);
    void quitNetworkApp();
    void probeHost();
    void powerOn();
    void hostReady();
    void launch();
    void scheduleCutoff();
    void applyHaSettings();
    void tokenRead(const QString& token);
    void turnOnTv();
    void sendTvWakePacket();

    ComputerManager* m_ComputerManager = nullptr;
    HomeAssistantClient m_HomeAssistant;
    NetworkTest m_NetworkTest;
    // Incremented to discard the results of an abandoned test
    int m_NetworkRun = 0;
    int m_NetworkAppId = 0;
    QStringList m_HostApps;
    QString m_NetworkState;
    QString m_NetworkError;
    QVariantList m_NetworkSteps;
    int m_NetworkStep = 0;
    QVariantMap m_NetworkPick;
    double m_FirstReceivedMbps = 0;
    QString m_NetworkSummary;
    QString m_NetworkAppName;
    bool m_NetworkHints = true;
    int m_SuggestedBitrate = 0;
    double m_LostFrames = 0;
    QTimer m_Ticker;
    QElapsedTimer m_PhaseTimer;
    QElapsedTimer m_SequenceTimer;
    QDateTime m_CutoffAt;
    QTimer m_TvWakeTimer;
    QElapsedTimer m_TvRequested;
    int m_TvWakePackets = 0;

    Phase m_Phase = PhaseMenu;
    Phase m_FailedPhase = PhaseMenu;
    QString m_Error;
    QString m_Notice;

    // Incremented to discard the results of requests from an abandoned sequence
    int m_Run = 0;
    bool m_Ready = false;
    bool m_Probing = false;
    bool m_WasOffline = false;
    int m_LaunchAttempts = 0;

    QString m_Token;
    QString m_HaUrl;
    QString m_PowerOnScript;
    QString m_CutoffScript;
    QString m_CutoffTimer;
    QString m_HostUuid;
    QString m_AppName;
    QString m_ShutdownAppName;
    int m_CutoffMinutes;
    int m_BootTimeout;
    int m_SettleSeconds;
    bool m_AutoStart;
    bool m_TvEnabled;
    QString m_TvScript;
    QString m_TvMac;
};
