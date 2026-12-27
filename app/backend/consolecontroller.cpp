#include "consolecontroller.h"
#include "macintegration.h"

#include <Limelight.h>
#include <openssl/rand.h>

#include <QGuiApplication>
#include <QNetworkInterface>
#include <QRegularExpression>
#include <QSettings>
#include <QThreadPool>
#include <QUdpSocket>

// Time for the first poll to tell us whether the host is already up
#define CHECK_TIMEOUT_MS 6000
#define APP_LIST_TIMEOUT_MS 20000
#define OFFLINE_TIMEOUT_MS 180000
#define RETRY_DELAY_MS 8000
#define MAX_LAUNCH_ATTEMPTS 5
// A TV in standby can miss a packet, and this Mac's network may still be waking up
#define TV_WAKE_PACKETS 10
#define TV_WAKE_INTERVAL_MS 2000
// The script's power key would turn off a TV that these packets had just woken up
#define TV_WAKE_DELAY_MS 5000
// Opening the app, activating it and playing usually happen together
#define TV_REPEAT_MS 60000
// For each resolution
#define NETWORK_TEST_SECONDS 6
// Games come in bursts, so the network should carry this much more than the bitrate
#define NETWORK_HEADROOM 1.5
// About a minute of video, to leave out sessions that say little about the network
#define MIN_FRAMES_FOR_HINT 3600
#define MIN_LOST_PERCENT_FOR_HINT 1.0

// In steps of 5 Mbps, like the setting
static int roundBitrate(double mbps)
{
    return qMax(5, int(mbps / 5) * 5);
}

// Accepts any separator. Returns an empty array if the address isn't valid.
static QByteArray parseMac(const QString& text)
{
    static const QRegularExpression separators("[\\s:.-]");
    static const QRegularExpression valid("^[0-9A-Fa-f]{12}$");
    QString digits = QString(text).remove(separators);
    return valid.match(digits).hasMatch() ? QByteArray::fromHex(digits.toLatin1()) : QByteArray();
}

ConsoleController::ConsoleController(QObject* parent)
    : QObject(parent)
{
    QSettings settings;
    settings.beginGroup("console");
    m_HaUrl = settings.value("haurl", "http://homeassistant.local:8123").toString();
    m_PowerOnScript = settings.value("poweronscript", "script.pc_encender").toString();
    m_CutoffScript = settings.value("cutoffscript", "script.pc_programar_corte").toString();
    m_CutoffTimer = settings.value("cutofftimer", "timer.pc_corte").toString();
    m_HostUuid = settings.value("hostuuid").toString();
    m_AppName = settings.value("app", "Steam Big Picture").toString();
    m_ShutdownAppName = settings.value("shutdownapp", "Apagar PC").toString();
    m_CutoffMinutes = settings.value("cutoffminutes", 30).toInt();
    m_BootTimeout = settings.value("boottimeout", 180).toInt();
    m_SettleSeconds = settings.value("settleseconds", 15).toInt();
    m_AutoStart = settings.value("autostart", true).toBool();
    m_NetworkAppName = settings.value("networkapp", "Medir red").toString();
    m_NetworkHints = settings.value("networkhints", true).toBool();
    m_NetworkSummary = settings.value("networksummary").toString();
    m_TvEnabled = settings.value("tvenabled", false).toBool();
    m_TvScript = settings.value("tvscript", "script.tv_encender").toString();
    m_TvMac = settings.value("tvmac").toString();
    // The simulator provides its own token to leave the keychain alone
    m_Token = qEnvironmentVariable("CONSOLA_HA_TOKEN");
    m_Ready = !m_Token.isEmpty();
    applyHaSettings();
    connect(&m_NetworkTest, &NetworkTest::finished, this, &ConsoleController::networkTestFinished);

    m_Ticker.setInterval(1000);
    connect(&m_Ticker, &QTimer::timeout, this, &ConsoleController::tick);

    m_TvWakeTimer.setInterval(TV_WAKE_INTERVAL_MS);
    connect(&m_TvWakeTimer, &QTimer::timeout, this, &ConsoleController::sendTvWakePacket);
}

void ConsoleController::initialize(ComputerManager* manager)
{
    if (m_ComputerManager) {
        return;
    }

    m_ComputerManager = manager;
    connect(manager, &ComputerManager::computerStateChanged, this, &ConsoleController::changed);
    m_Ticker.start();
    // The home button brings the app to the front if it was already open
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state == Qt::ApplicationActive && m_Ready && m_Phase != PhaseStreaming) {
            turnOnTv();
        }
    });

    if (m_Ready) {
        tokenRead(QString());
        return;
    }
    // macOS may ask the user for permission first, and that must not freeze the window
    QThreadPool::globalInstance()->start([this]() {
        QString token = MacIntegration::readToken();
        QMetaObject::invokeMethod(this, [this, token]() { tokenRead(token); }, Qt::QueuedConnection);
    });
}

void ConsoleController::tokenRead(const QString& token)
{
    // The user may have entered another one in the meantime
    if (m_Token.isEmpty()) {
        m_Token = token;
        applyHaSettings();
    }
    m_Ready = true;
    refreshCutoff();
    turnOnTv();
    emit settingsChanged();
    emit changed();
}

// Covers the screen without the full screen mode of macOS. That one moves the window to a
// space of its own and, when the stream replaces it, macOS gives the focus to another app.
void ConsoleController::coverScreen(QQuickWindow* window)
{
    MacIntegration::coverScreen(window);
}

void ConsoleController::applyHaSettings()
{
    m_HomeAssistant.configure(m_HaUrl, m_Token);
}

void ConsoleController::saveSettings()
{
    // The A button types a space when a text field has the focus
    for (QString* text : { &m_HaUrl, &m_PowerOnScript, &m_CutoffScript, &m_CutoffTimer, &m_AppName, &m_ShutdownAppName, &m_TvScript, &m_TvMac, &m_NetworkAppName }) {
        *text = text->trimmed();
    }

    QSettings settings;
    settings.beginGroup("console");
    settings.setValue("haurl", m_HaUrl);
    settings.setValue("poweronscript", m_PowerOnScript);
    settings.setValue("cutoffscript", m_CutoffScript);
    settings.setValue("cutofftimer", m_CutoffTimer);
    settings.setValue("hostuuid", m_HostUuid);
    settings.setValue("app", m_AppName);
    settings.setValue("shutdownapp", m_ShutdownAppName);
    settings.setValue("cutoffminutes", m_CutoffMinutes);
    settings.setValue("boottimeout", m_BootTimeout);
    settings.setValue("settleseconds", m_SettleSeconds);
    settings.setValue("autostart", m_AutoStart);
    settings.setValue("networkapp", m_NetworkAppName);
    settings.setValue("networkhints", m_NetworkHints);
    settings.setValue("tvenabled", m_TvEnabled);
    settings.setValue("tvscript", m_TvScript);
    settings.setValue("tvmac", m_TvMac);

    applyHaSettings();
    emit settingsChanged();
    emit changed();
}

bool ConsoleController::setToken(const QString& token)
{
    QString trimmed = token.trimmed();
    if (!MacIntegration::writeToken(trimmed)) {
        return false;
    }

    m_Token = trimmed;
    applyHaSettings();
    emit settingsChanged();
    emit changed();
    return true;
}

void ConsoleController::testConnection()
{
    saveSettings();

    // Check each entity in turn and stop at the first problem
    m_HomeAssistant.getState(m_PowerOnScript, [this](bool ok, const QString& error, const QJsonObject&) {
        if (!ok) {
            emit connectionTested(false, error);
            return;
        }
        m_HomeAssistant.getState(m_CutoffScript, [this](bool ok, const QString& error, const QJsonObject&) {
            if (!ok) {
                emit connectionTested(false, error);
                return;
            }
            m_HomeAssistant.getState(m_CutoffTimer, [this](bool ok, const QString& error, const QJsonObject&) {
                if (!ok || !m_TvEnabled) {
                    emit connectionTested(ok, ok ? tr("Conexión correcta: se encontraron los dos scripts y el temporizador.") : error);
                    return;
                }
                if (parseMac(m_TvMac).isEmpty()) {
                    emit connectionTested(false, tr("La dirección MAC del televisor no es válida."));
                    return;
                }
                m_HomeAssistant.getState(m_TvScript, [this](bool ok, const QString& error, const QJsonObject&) {
                    emit connectionTested(ok, ok ? tr("Conexión correcta: se encontraron los tres scripts y el temporizador.") : error);
                });
            });
        });
    });
}

// The TV never holds up the PC, so problems with it are only logged
void ConsoleController::turnOnTv()
{
    if (!m_TvEnabled || (m_TvRequested.isValid() && m_TvRequested.elapsed() < TV_REPEAT_MS)) {
        return;
    }
    m_TvRequested.start();

    m_TvWakePackets = TV_WAKE_PACKETS;
    QTimer::singleShot(TV_WAKE_DELAY_MS, &m_TvWakeTimer, qOverload<>(&QTimer::start));

    // The script waits for the TV to wake up before it selects the input
    m_HomeAssistant.runScript(m_TvScript, {}, [](bool ok, const QString& error, const QJsonObject&) {
        if (!ok) {
            qWarning() << "Unable to select the TV input:" << error;
        }
    });
}

void ConsoleController::sendTvWakePacket()
{
    QByteArray mac = parseMac(m_TvMac);
    if (mac.isEmpty() || m_TvWakePackets-- <= 0) {
        m_TvWakeTimer.stop();
        return;
    }

    QByteArray packet = QByteArray::fromHex("FFFFFFFFFFFF") + mac.repeated(16);
    QUdpSocket socket;
    const auto interfaces = QNetworkInterface::allInterfaces();
    for (const QNetworkInterface& nic : interfaces) {
        if (!(nic.flags() & QNetworkInterface::IsUp) || (nic.flags() & QNetworkInterface::IsLoopBack)) {
            continue;
        }
        const auto entries = nic.addressEntries();
        for (const QNetworkAddressEntry& entry : entries) {
            if (!entry.broadcast().isNull() && socket.writeDatagram(packet, entry.broadcast(), 9) < 0) {
                qWarning() << "Unable to wake the TV:" << socket.errorString();
            }
        }
    }
}

QString ConsoleController::openHomeButtonSettings()
{
    return MacIntegration::openHomeButtonSettings();
}

QVariantList ConsoleController::pairedHosts() const
{
    QVariantList hosts;
    if (m_ComputerManager) {
        for (NvComputer* host : m_ComputerManager->getComputers()) {
            QReadLocker lock(&host->lock);
            if (!host->serverCert.isNull()) {
                hosts.append(QVariantMap {{ "name", host->name }, { "uuid", host->uuid }});
            }
        }
    }
    return hosts;
}

// Hosts can be deleted from the PC list, so never keep the returned pointer
NvComputer* ConsoleController::findHost() const
{
    if (!m_ComputerManager) {
        return nullptr;
    }

    NvComputer* onlyHost = nullptr;
    int count = 0;
    for (NvComputer* host : m_ComputerManager->getComputers()) {
        QReadLocker lock(&host->lock);
        if (host->serverCert.isNull()) {
            // Never paired
            continue;
        }
        if (host->uuid == m_HostUuid) {
            return host;
        }
        onlyHost = host;
        count++;
    }
    return count == 1 ? onlyHost : nullptr;
}

bool ConsoleController::findApp(NvComputer* host, const QString& name, NvApp& app)
{
    QReadLocker lock(&host->lock);
    for (const NvApp& candidate : std::as_const(host->appList)) {
        if (candidate.name.compare(name, Qt::CaseInsensitive) == 0) {
            app = candidate;
            return true;
        }
    }
    return false;
}

bool ConsoleController::hostOnline() const
{
    NvComputer* host = findHost();
    if (!host) {
        return false;
    }
    QReadLocker lock(&host->lock);
    return host->state == NvComputer::CS_ONLINE;
}

bool ConsoleController::appRunning() const
{
    NvComputer* host = findHost();
    if (!host) {
        return false;
    }
    QReadLocker lock(&host->lock);
    return host->state == NvComputer::CS_ONLINE && host->currentGameId != 0;
}

QString ConsoleController::hostName() const
{
    NvComputer* host = findHost();
    if (!host) {
        return QString();
    }
    QReadLocker lock(&host->lock);
    return host->name;
}

bool ConsoleController::configured() const
{
    return m_HomeAssistant.isConfigured() && findHost() != nullptr;
}

int ConsoleController::elapsed() const
{
    return m_SequenceTimer.isValid() ? int(m_SequenceTimer.elapsed() / 1000) : 0;
}

int ConsoleController::cutoffSeconds() const
{
    return m_CutoffAt.isValid() ? int(qMax<qint64>(0, QDateTime::currentDateTimeUtc().secsTo(m_CutoffAt))) : 0;
}

void ConsoleController::setPhase(Phase phase)
{
    m_Phase = phase;
    m_PhaseTimer.start();
    emit changed();
}

void ConsoleController::fail(const QString& error)
{
    qWarning() << "Console sequence failed in phase" << m_Phase << ":" << error;
    m_FailedPhase = m_Phase;
    m_Error = error;
    m_Run++;
    setPhase(PhaseFailed);
}

void ConsoleController::play()
{
    if (m_Phase != PhaseMenu && m_Phase != PhaseFailed) {
        return;
    }

    turnOnTv();

    m_Run++;
    m_Probing = false;
    m_WasOffline = false;
    m_LaunchAttempts = 0;
    m_Error.clear();
    m_Notice.clear();
    m_SequenceTimer.start();
    setPhase(PhaseChecking);

    NvComputer* host = findHost();
    if (!host) {
        fail(tr("No hay un PC emparejado. Empareja uno, o elige cuál usar, desde Configuración."));
        return;
    }

    // The host might be asleep rather than off
    host->wake();
    probeHost();
}

void ConsoleController::cancel()
{
    switch (m_Phase) {
    case PhaseChecking:
    case PhasePoweringOn:
    case PhaseWaitingHost:
    case PhaseSettling:
    case PhaseLaunching:
    case PhaseFailed:
        m_Run++;
        setPhase(PhaseMenu);
        refreshCutoff();
        break;
    default:
        // Requests to the host can't be taken back once they're on their way
        break;
    }
}

void ConsoleController::retry()
{
    if (m_Phase != PhaseFailed) {
        return;
    }

    if (m_FailedPhase == PhaseScheduling) {
        // The PC is already shutting down. Only the cut-off is missing.
        scheduleCutoff();
    }
    else if (m_FailedPhase == PhaseShuttingDown) {
        setPhase(PhaseMenu);
        shutDown();
    }
    else {
        play();
    }
}

void ConsoleController::tick()
{
    qint64 phaseMs = m_PhaseTimer.isValid() ? m_PhaseTimer.elapsed() : 0;

    switch (m_Phase) {
    case PhaseChecking:
        if (phaseMs > CHECK_TIMEOUT_MS) {
            m_WasOffline = true;
            powerOn();
        }
        else {
            probeHost();
        }
        break;

    case PhaseWaitingHost:
        if (phaseMs > m_BootTimeout * 1000LL) {
            fail(tr("El PC no respondió en %1 segundos. Comprueba que arranque al recibir corriente y que Sunshine se inicie solo.").arg(m_BootTimeout));
        }
        else {
            probeHost();
        }
        break;

    case PhaseSettling:
        if (phaseMs > m_SettleSeconds * 1000LL) {
            setPhase(PhaseLaunching);
            launch();
        }
        break;

    case PhaseLaunching:
        // A failed attempt puts us back here with the timer restarted
        if (m_LaunchAttempts == 0 || phaseMs > RETRY_DELAY_MS) {
            launch();
        }
        break;

    case PhaseWaitingOffline:
        // Ignore the state for a moment, since the shutdown takes a few seconds to begin
        if (phaseMs > 15000 && !hostOnline()) {
            m_Notice = tr("El PC está apagado.");
            setPhase(PhaseMenu);
            refreshCutoff();
        }
        else if (phaseMs > OFFLINE_TIMEOUT_MS) {
            m_Notice = tr("El PC sigue respondiendo. No se le quitará la corriente mientras consuma energía.");
            setPhase(PhaseMenu);
            refreshCutoff();
        }
        break;

    default:
        break;
    }

    emit changed();
}

// The polled state lags behind reality after a shutdown, so ask the host directly
void ConsoleController::probeHost()
{
    NvComputer* host = findHost();
    if (!host) {
        fail(tr("El PC ya no está en la lista de equipos."));
        return;
    }
    if (m_Probing) {
        return;
    }

    NvComputer copy;
    {
        QReadLocker lock(&host->lock);
        if (host->state != NvComputer::CS_ONLINE || host->activeAddress.isNull()) {
            return;
        }
        copy = *host;
    }

    m_Probing = true;
    int run = m_Run;
    QThreadPool::globalInstance()->start([this, run, copy]() mutable {
        bool responding = false;
        try {
            NvHTTP http(&copy);
            responding = !http.getServerInfo(NvHTTP::NVLL_NONE, true).isEmpty();
        } catch (const GfeHttpResponseException&) {
        } catch (const QtNetworkReplyException&) {
        }

        QMetaObject::invokeMethod(this, [this, run, responding]() {
            if (run != m_Run) {
                return;
            }
            m_Probing = false;
            if (responding && (m_Phase == PhaseChecking || m_Phase == PhaseWaitingHost)) {
                hostReady();
            }
        }, Qt::QueuedConnection);
    });
}

void ConsoleController::powerOn()
{
    setPhase(PhasePoweringOn);

    int run = m_Run;
    // "reiniciar" allows the script to cycle a plug that was left on with the PC off
    m_HomeAssistant.runScript(m_PowerOnScript, {{ "reiniciar", true }},
                              [this, run](bool ok, const QString& error, const QJsonObject&) {
        if (run != m_Run) {
            return;
        }
        if (!ok) {
            fail(error.isEmpty() ? tr("Home Assistant no pudo encender el enchufe.") : error);
            return;
        }
        m_CutoffAt = QDateTime();
        setPhase(PhaseWaitingHost);
    });
}

void ConsoleController::hostReady()
{
    // Cancel any pending cut-off, and make sure that the script won't cycle the plug from
    // now on. Failing here is harmless, since a PC that is drawing power is never cut off.
    m_HomeAssistant.runScript(m_PowerOnScript, {{ "reiniciar", false }},
                              [this](bool ok, const QString& error, const QJsonObject&) {
        if (ok) {
            m_CutoffAt = QDateTime();
        }
        else {
            qWarning() << "Unable to cancel the cut-off:" << error;
        }
        emit changed();
    });

    // Sunshine is a service, so it answers before Windows has finished logging in
    setPhase(m_WasOffline ? PhaseSettling : PhaseLaunching);
    if (!m_WasOffline) {
        launch();
    }
}

void ConsoleController::launch()
{
    NvComputer* host = findHost();
    if (!host) {
        fail(tr("El PC ya no está en la lista de equipos."));
        return;
    }

    bool paired, online;
    int currentGameId;
    QString currentGame;
    {
        QReadLocker lock(&host->lock);
        online = host->state == NvComputer::CS_ONLINE;
        paired = host->pairState == NvComputer::PS_PAIRED;
        currentGameId = host->currentGameId;
        for (const NvApp& app : std::as_const(host->appList)) {
            if (app.id == currentGameId) {
                currentGame = app.name;
            }
        }
    }

    NvApp app;
    if (!online || !findApp(host, m_AppName, app)) {
        if (m_PhaseTimer.elapsed() > APP_LIST_TIMEOUT_MS) {
            fail(online ? tr("Sunshine no tiene la aplicación \"%1\".").arg(m_AppName) : tr("Se perdió la conexión con el PC."));
        }
        return;
    }
    if (!paired) {
        fail(tr("El PC ya no reconoce esta aplicación. Emparéjala de nuevo desde Configuración."));
        return;
    }
    if (currentGameId != 0 && currentGameId != app.id) {
        m_Run++;
        setPhase(PhaseMenu);
        emit otherAppRunning(currentGame.isEmpty() ? tr("otra aplicación") : currentGame);
        return;
    }

    m_LaunchAttempts++;
    setPhase(PhaseStreaming);
    emit sessionCreated(app.name, new Session(host, app, StreamingPreferences::get()));
}

void ConsoleController::sessionEnded(bool connected, const QString& error)
{
    if (m_Phase != PhaseStreaming) {
        return;
    }

    if (connected && m_NetworkHints && Session::s_TotalFrames >= MIN_FRAMES_FOR_HINT) {
        m_LostFrames = 100.0 * Session::s_LostFrames / Session::s_TotalFrames;
        int bitrate = StreamingPreferences::get()->bitrateKbps / 1000;
        int lower = roundBitrate(bitrate * 0.75);
        m_SuggestedBitrate = m_LostFrames >= MIN_LOST_PERCENT_FOR_HINT && lower < bitrate ? lower : 0;
    }

    if (connected || error.isEmpty()) {
        m_Notice = error;
        setPhase(PhaseMenu);
    }
    else if (m_WasOffline && m_LaunchAttempts < MAX_LAUNCH_ATTEMPTS) {
        // The host is probably still booting
        qInfo() << "Launch attempt" << m_LaunchAttempts << "failed:" << error;
        setPhase(PhaseLaunching);
    }
    else {
        fail(error);
    }
}

void ConsoleController::quitRunningAppAndPlay()
{
    NvComputer* host = findHost();
    if (!host || m_Phase != PhaseMenu) {
        return;
    }

    m_SequenceTimer.start();
    m_LaunchAttempts = 0;
    m_WasOffline = false;
    m_Error.clear();
    setPhase(PhaseClosingApp);
    int run = ++m_Run;

    NvComputer copy;
    {
        QReadLocker lock(&host->lock);
        copy = *host;
    }
    QThreadPool::globalInstance()->start([this, run, copy]() mutable {
        QString error;
        try {
            NvHTTP(&copy).quitApp();
        } catch (const GfeHttpResponseException& e) {
            error = e.toQString();
        } catch (const QtNetworkReplyException& e) {
            error = e.toQString();
        }

        QMetaObject::invokeMethod(this, [this, run, error]() {
            if (run != m_Run) {
                return;
            }
            if (!error.isEmpty()) {
                fail(tr("No se pudo cerrar la aplicación abierta: %1").arg(error));
                return;
            }
            if (NvComputer* host = findHost()) {
                // Don't wait for the next poll to notice
                QWriteLocker lock(&host->lock);
                host->currentGameId = 0;
            }
            hostReady();
        }, Qt::QueuedConnection);
    });
}

// Runs the command of a Sunshine app, without connecting to the stream that comes with it
void ConsoleController::launchCommand(NvHTTP& http, const NvComputer& copy, int appId)
{
    STREAM_CONFIGURATION config;
    LiInitializeStreamConfiguration(&config);
    config.width = 1280;
    config.height = 720;
    config.fps = 30;
    config.audioConfiguration = AUDIO_CONFIGURATION_STEREO;
    config.supportedVideoFormats = VIDEO_FORMAT_H264;
    RAND_bytes(reinterpret_cast<unsigned char*>(config.remoteInputAesKey), sizeof(config.remoteInputAesKey));
    RAND_bytes(reinterpret_cast<unsigned char*>(config.remoteInputAesIv), 4);

    QString sessionUrl;
    http.startApp("launch", copy.isNvidiaServerSoftware, appId, &config,
                  false, false, 0, false, sessionUrl);
}

int ConsoleController::networkSeconds() const
{
    return NETWORK_TEST_SECONDS;
}

void ConsoleController::refreshHostApps()
{
    NvComputer* host = findHost();
    NvComputer copy;
    QStringList names;
    if (host) {
        QReadLocker lock(&host->lock);
        copy = *host;
        for (const NvApp& app : std::as_const(host->appList)) {
            names.append(app.name);
        }
    }
    m_HostApps = names;
    emit hostAppsChanged();
    if (!host || copy.state != NvComputer::CS_ONLINE || copy.activeAddress.isNull()) {
        return;
    }

    QThreadPool::globalInstance()->start([this, copy]() mutable {
        QStringList names;
        try {
            const auto apps = NvHTTP(&copy).getAppList();
            for (const NvApp& app : apps) {
                names.append(app.name);
            }
        } catch (const GfeHttpResponseException& e) {
            qWarning() << "Unable to list the apps:" << e.toQString();
        } catch (const QtNetworkReplyException& e) {
            qWarning() << "Unable to list the apps:" << e.toQString();
        }
        QMetaObject::invokeMethod(this, [this, names]() {
            if (!names.isEmpty() && names != m_HostApps) {
                m_HostApps = names;
                emit hostAppsChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void ConsoleController::measureNetwork(bool closeApp)
{
    if (m_Phase != PhaseMenu || m_NetworkState == "starting" || m_NetworkState == "measuring") {
        return;
    }

    static const struct { const char* name; int width, height; } resolutions[] {
        { "720p", 1280, 720 }, { "1080p", 1920, 1080 }, { "1440p", 2560, 1440 }, { "4K", 3840, 2160 }
    };
    StreamingPreferences* preferences = StreamingPreferences::get();
    m_NetworkSteps.clear();
    for (const auto& resolution : resolutions) {
        int kbps = preferences->getDefaultBitrate(resolution.width, resolution.height, preferences->fps, preferences->enableYUV444);
        m_NetworkSteps.append(QVariantMap {
            { "name", resolution.name }, { "width", resolution.width }, { "height", resolution.height }, { "kbps", kbps },
            { "sent", qRound(kbps / 1000.0 * NETWORK_HEADROOM) }, { "stalls", 0 }, { "lost", 0.0 }, { "quality", "" }
        });
    }
    m_NetworkStep = 0;
    m_NetworkPick.clear();
    m_NetworkError.clear();
    m_NetworkState = "starting";
    measureStep(closeApp);
}

// The iperf3 on the PC leaves after each test, so it's opened again for each resolution
void ConsoleController::measureStep(bool closeApp)
{
    int run = ++m_NetworkRun;
    emit networkChanged();

    NvComputer* host = findHost();
    if (!host || !hostOnline()) {
        failNetworkTest(tr("El PC está apagado. Enciéndelo con Jugar, vuelve al menú y mide entonces."));
        return;
    }

    NvComputer copy;
    {
        QReadLocker lock(&host->lock);
        copy = *host;
    }
    QString name = m_NetworkAppName;
    QThreadPool::globalInstance()->start([this, run, copy, name, closeApp]() mutable {
        QString error, openApp;
        bool busy = false;
        int appId = 0;
        try {
            NvHTTP http(&copy);
            const auto apps = http.getAppList();
            for (const NvApp& app : apps) {
                if (app.name.trimmed().compare(name.trimmed(), Qt::CaseInsensitive) == 0) {
                    appId = app.id;
                }
            }
            int current = NvHTTP::getCurrentGame(http.getServerInfo(NvHTTP::NVLL_ERROR));
            for (const NvApp& app : apps) {
                if (app.id == current) {
                    openApp = app.name;
                }
            }
            if (appId != 0 && current != 0 && (closeApp || current == appId)) {
                // Either the user agreed, or it's left over from a test that never got to connect
                http.quitApp();
            }
            else {
                busy = current != 0;
            }
            if (!busy && appId != 0) {
                launchCommand(http, copy, appId);
            }
        } catch (const GfeHttpResponseException& e) {
            error = e.toQString();
        } catch (const QtNetworkReplyException& e) {
            error = e.toQString();
        }

        QMetaObject::invokeMethod(this, [this, run, copy, busy, error, appId, name, openApp]() {
            m_NetworkAppId = appId;
            if (run != m_NetworkRun) {
                if (error.isEmpty() && !busy) {
                    quitNetworkApp();
                }
                return;
            }
            if (!error.isEmpty()) {
                failNetworkTest(tr("El PC no pudo empezar la medición: %1").arg(error));
                return;
            }
            if (appId == 0) {
                failNetworkTest(tr("Sunshine no tiene la aplicación \"%1\". Elige otra en Configuración, en la sección Red.").arg(name));
                return;
            }
            if (busy) {
                m_NetworkError = openApp.isEmpty() ? tr("Otra aplicación") : openApp;
                m_NetworkState = "busy";
                emit networkChanged();
                return;
            }
            m_NetworkState = "measuring";
            emit networkChanged();
            m_NetworkTest.start(copy.activeAddress.address(), m_NetworkSteps[m_NetworkStep].toMap()["sent"].toInt(), NETWORK_TEST_SECONDS);
        }, Qt::QueuedConnection);
    });
}

void ConsoleController::failNetworkTest(const QString& error)
{
    qWarning() << "Network test failed:" << error;
    if (m_NetworkStep > 0) {
        // What was measured is still useful
        for (int i = m_NetworkStep; i < m_NetworkSteps.size(); i++) {
            QVariantMap step = m_NetworkSteps[i].toMap();
            step["quality"] = "unknown";
            m_NetworkSteps[i] = step;
        }
        finishNetworkTest();
        return;
    }
    m_NetworkError = error;
    m_NetworkState = "error";
    emit networkChanged();
}

void ConsoleController::networkTestFinished(const NetworkTest::Result& result)
{
    if (!result.ok) {
        qWarning() << "iperf3:" << result.error;
        quitNetworkApp();
        failNetworkTest(tr("El PC no respondió a la medición. Comprueba que iperf3 esté instalado y que el Firewall de Windows le permita recibir conexiones."));
        return;
    }

    static const char* qualities[] { "poor", "uneven", "smooth" };
    QVariantMap step = m_NetworkSteps[m_NetworkStep].toMap();
    step["quality"] = qualities[result.quality()];
    step["stalls"] = result.stalls;
    step["lost"] = result.lostPercent;
    m_NetworkSteps[m_NetworkStep] = step;
    qInfo() << "Network test:" << step["name"].toString() << "sent" << result.sentMbps << "received" << result.receivedMbps << "Mbps, lost"
            << result.lostPercent << "%, jitter" << result.jitterMs << "ms, stalls" << result.stalls << step["quality"].toString();

    if (m_NetworkStep == 0) {
        m_FirstReceivedMbps = result.receivedMbps;
    }
    if (++m_NetworkStep < m_NetworkSteps.size()) {
        measureStep(false);
        return;
    }
    quitNetworkApp();
    finishNetworkTest();
}

void ConsoleController::finishNetworkTest()
{
    m_NetworkPick.clear();
    for (const QVariant& step : std::as_const(m_NetworkSteps)) {
        if (step.toMap()["quality"] == "smooth") {
            m_NetworkPick = step.toMap();
        }
    }
    bool smooth = !m_NetworkPick.isEmpty();
    if (!smooth) {
        // The lowest resolution, with what did arrive
        m_NetworkPick = m_NetworkSteps.first().toMap();
        m_NetworkPick["kbps"] = qMin(m_NetworkPick["kbps"].toInt(), roundBitrate(m_FirstReceivedMbps / NETWORK_HEADROOM) * 1000);
    }
    m_NetworkPick["smooth"] = smooth;

    m_NetworkSummary = (smooth ? tr("%1: hasta %2 a %3 fps") : tr("%1: ninguna fluida"))
                       .arg(QDate::currentDate().toString("dd/MM"));
    if (smooth) {
        m_NetworkSummary = m_NetworkSummary.arg(m_NetworkPick["name"].toString()).arg(StreamingPreferences::get()->fps);
    }
    QSettings().setValue("console/networksummary", m_NetworkSummary);
    m_NetworkState = "done";
    emit networkChanged();
}

void ConsoleController::useNetworkResult(int index)
{
    QVariantMap chosen = index < 0 ? m_NetworkPick : m_NetworkSteps.value(index).toMap();
    if (chosen.isEmpty()) {
        return;
    }
    StreamingPreferences* preferences = StreamingPreferences::get();
    preferences->width = chosen["width"].toInt();
    preferences->height = chosen["height"].toInt();
    preferences->bitrateKbps = chosen["kbps"].toInt();
    // Only networkPick may have a bitrate other than the recommended one
    preferences->autoAdjustBitrate = index >= 0 || chosen["smooth"].toBool();
    emit preferences->displayModeChanged();
    emit preferences->bitrateChanged();
    emit preferences->autoAdjustBitrateChanged();
    preferences->save();
}

void ConsoleController::cancelNetworkTest()
{
    // While it's starting, the app is closed as soon as the PC has opened it
    bool measuring = m_NetworkState == "measuring";
    m_NetworkRun++;
    m_NetworkTest.cancel();
    m_NetworkState.clear();
    emit networkChanged();
    if (measuring) {
        quitNetworkApp();
    }
}

// The app ends by itself after a test. This is for the tests that didn't get that far.
void ConsoleController::quitNetworkApp()
{
    NvComputer* host = findHost();
    if (!host || m_NetworkAppId == 0) {
        return;
    }

    NvComputer copy;
    {
        QReadLocker lock(&host->lock);
        copy = *host;
    }
    int appId = m_NetworkAppId;
    QThreadPool::globalInstance()->start([copy, appId]() mutable {
        try {
            NvHTTP http(&copy);
            if (NvHTTP::getCurrentGame(http.getServerInfo(NvHTTP::NVLL_ERROR)) == appId) {
                http.quitApp();
            }
        } catch (const GfeHttpResponseException& e) {
            qWarning() << "Unable to close the network test:" << e.toQString();
        } catch (const QtNetworkReplyException& e) {
            qWarning() << "Unable to close the network test:" << e.toQString();
        }
    });
}

void ConsoleController::answerSuggestion(int bitrate)
{
    if (bitrate > 0) {
        StreamingPreferences* preferences = StreamingPreferences::get();
        preferences->autoAdjustBitrate = false;
        preferences->bitrateKbps = bitrate * 1000;
        emit preferences->autoAdjustBitrateChanged();
        emit preferences->bitrateChanged();
        preferences->save();
    }
    m_SuggestedBitrate = 0;
    emit changed();
}

void ConsoleController::shutDown()
{
    if (m_Phase != PhaseMenu) {
        return;
    }

    m_Run++;
    m_Error.clear();
    m_Notice.clear();
    m_SequenceTimer.start();
    setPhase(PhaseShuttingDown);

    NvComputer* host = findHost();
    if (!host || !hostOnline()) {
        fail(tr("El PC no responde, así que no se le puede pedir que se apague."));
        return;
    }

    NvApp app;
    if (!findApp(host, m_ShutdownAppName, app)) {
        fail(tr("Sunshine no tiene la aplicación \"%1\". Créala en su panel web para poder apagar el PC.").arg(m_ShutdownAppName));
        return;
    }

    NvComputer copy;
    {
        QReadLocker lock(&host->lock);
        copy = *host;
    }

    int run = m_Run;
    int appId = app.id;
    QThreadPool::globalInstance()->start([this, run, copy, appId]() mutable {
        QString error;
        try {
            NvHTTP http(&copy);

            // Sunshine refuses to launch an app while another one is running
            if (NvHTTP::getCurrentGame(http.getServerInfo(NvHTTP::NVLL_ERROR)) != 0) {
                http.quitApp();
            }

            launchCommand(http, copy, appId);
        } catch (const GfeHttpResponseException& e) {
            error = e.toQString();
        } catch (const QtNetworkReplyException& e) {
            error = e.toQString();
        }

        QMetaObject::invokeMethod(this, [this, run, error]() {
            if (run != m_Run) {
                return;
            }
            if (!error.isEmpty()) {
                // Without a confirmed shutdown, the plug must stay on
                fail(tr("No se pudo apagar el PC: %1").arg(error));
                return;
            }
            scheduleCutoff();
        }, Qt::QueuedConnection);
    });
}

void ConsoleController::scheduleCutoff()
{
    m_Error.clear();
    setPhase(PhaseScheduling);

    int run = ++m_Run;
    m_HomeAssistant.runScript(m_CutoffScript, {{ "minutos", m_CutoffMinutes }},
                              [this, run](bool ok, const QString& error, const QJsonObject&) {
        if (run != m_Run) {
            return;
        }
        if (!ok) {
            fail(tr("El PC se está apagando, pero no se programó el corte de corriente. %1").arg(error));
            return;
        }
        m_CutoffAt = QDateTime::currentDateTimeUtc().addSecs(m_CutoffMinutes * 60);
        setPhase(PhaseWaitingOffline);
    });
}

void ConsoleController::refreshCutoff()
{
    if (!m_HomeAssistant.isConfigured()) {
        return;
    }

    m_HomeAssistant.getState(m_CutoffTimer, [this](bool ok, const QString&, const QJsonObject& body) {
        if (!ok) {
            return;
        }
        m_CutoffAt = body["state"].toString() == "active" ?
                    QDateTime::fromString(body["attributes"].toObject()["finishes_at"].toString(), Qt::ISODate).toUTC() :
                    QDateTime();
        emit changed();
    });
}
