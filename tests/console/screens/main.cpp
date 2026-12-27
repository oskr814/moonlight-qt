// Draws the console screens off screen, with a stand-in for the controller.
// Usage: screens OUTPUT_FOLDER SCRIPT...
//   Each step of the script is property=value, key:Name, wait:ms, shot:name, mouse:x,y or paired:error.
//   Those that begin with initial: apply before the screen is created.
#include <QAbstractListModel>
#include <QAnimationDriver>
#include <QGuiApplication>
#include <QImage>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QThread>
#include <rhi/qrhi.h>
#include <cmath>
#include <unistd.h>

class ConsoleController : public QObject
{
    Q_OBJECT
public:
    enum Phase { PhaseMenu, PhaseChecking, PhasePoweringOn, PhaseWaitingHost, PhaseClosingApp, PhaseSettling,
                 PhaseLaunching, PhaseStreaming, PhaseShuttingDown, PhaseScheduling, PhaseWaitingOffline, PhaseFailed };
    Q_ENUM(Phase)
#define P(type, name, value) Q_PROPERTY(type name MEMBER name NOTIFY changed) public: type name = value;
    P(int, phase, 0) P(QString, error, "") P(QString, notice, "") P(int, elapsed, 0) P(bool, hostOnline, true)
    P(bool, appRunning, false) P(QString, hostName, "PC de juegos") P(bool, configured, true) P(int, cutoffSeconds, 0)
    P(int, cutoffMinutes, 30) P(bool, autoStart, false) P(QString, appName, "Steam Big Picture")

    P(bool, ready, true) P(QString, hostUuid, "1") P(QString, haUrl, "http://homeassistant.local:8123") P(bool, hasToken, true)
    P(QString, powerOnScript, "script.pc_encender") P(QString, cutoffScript, "script.pc_programar_corte")
    P(QString, cutoffTimer, "timer.pc_corte") P(QString, shutdownAppName, "Apagar PC") P(int, bootTimeout, 360)
    P(int, settleSeconds, 15) P(bool, tvEnabled, true) P(QString, tvScript, "script.tv_encender") P(QString, tvMac, "00:00:00:00:00:00")

    P(QString, networkState, "") P(QString, networkError, "") P(int, networkStep, 0) P(QString, networkSummary, "")
    P(QVariantList, networkSteps, {}) P(QVariantMap, networkPick, {}) P(int, networkSeconds, 6)
    // Results as "smooth,uneven,poor,", up to the resolution being tested
    Q_PROPERTY(QString networkResults WRITE setNetworkResults)
    void setNetworkResults(const QString& results)
    {
        const QStringList names { "720p", "1080p", "1440p", "4K" }, found = results.split(',');
        networkSteps.clear();
        networkPick.clear();
        networkStep = found.size() - 1;
        for (int i = 0; i < 4; i++) {
            int height = QList<int> { 720, 1080, 1440, 2160 }[i], kbps = 10000 << i;
            QString quality = found.value(i);
            networkSteps.append(QVariantMap {{"name", names[i]}, {"width", height * 16 / 9}, {"height", height}, {"kbps", kbps}, {"sent", kbps * 3 / 2000},
                                             {"stalls", quality == "uneven" ? 3 : 0}, {"lost", quality == "poor" ? 12.4 : 0.0}, {"quality", quality}});
            if (quality == "smooth") {
                networkPick = networkSteps.last().toMap();
                networkPick["smooth"] = true;
            }
        }
        if (networkPick.isEmpty()) {
            networkPick = networkSteps.first().toMap();
            networkPick["kbps"] = 5000;
            networkPick["smooth"] = false;
        }
        emit changed();
    }
    Q_INVOKABLE void useNetworkResult(int index) { printf("call useNetworkResult %d\n", index); }
    P(QString, networkAppName, "Medir red") P(bool, networkHints, true)
    P(QStringList, hostApps, QStringList({"Apagar PC", "Desktop", "Steam Big Picture", "Test Network"}))
    Q_INVOKABLE void refreshHostApps() { call("refreshHostApps"); }
    P(int, suggestedBitrate, 0) P(double, lostFrames, 0)

    Q_INVOKABLE void measureNetwork(bool closeApp) { call(closeApp ? "measureNetwork closing" : "measureNetwork"); networkState = "starting"; emit changed(); }
    Q_INVOKABLE void cancelNetworkTest() { call("cancelNetworkTest"); networkState = ""; emit changed(); }
    Q_INVOKABLE void answerSuggestion(int bitrate) { printf("call answerSuggestion %d\n", bitrate); suggestedBitrate = 0; emit changed(); }
    Q_INVOKABLE void saveSettings() { call("saveSettings"); }
    Q_INVOKABLE bool setToken(const QString& token) { call(qPrintable("setToken " + token)); return true; }
    Q_INVOKABLE void testConnection() { emit connectionTested(true, "Conexión correcta: se encontraron los tres scripts y el temporizador."); }
    Q_INVOKABLE QString openHomeButtonSettings() { call("openHomeButtonSettings"); return QString(); }
    Q_INVOKABLE QVariantList pairedHosts() const { return {QVariantMap {{"name", hostName}, {"uuid", "1"}}}; }
    Q_INVOKABLE void initialize(QObject*) {}
    Q_INVOKABLE void play() { call("play"); if (phase == PhaseMenu) { phase = PhaseChecking; emit changed(); } }
    Q_INVOKABLE void cancel() { call("cancel"); }
    Q_INVOKABLE void retry() { call("retry"); }
    Q_INVOKABLE void shutDown() { call("shutDown"); }
    Q_INVOKABLE void quitRunningAppAndPlay() { call("quitRunningAppAndPlay"); }
    Q_INVOKABLE void sessionEnded(bool, const QString&) {}
    void call(const char* name) { printf("call %s\n", name); }
signals:
    void changed();
    void connectionTested(bool ok, QString message);
    void sessionCreated(QString appName, QObject* session);
    void otherAppRunning(QString appName);
};

class StreamingPreferences : public QObject
{
    Q_OBJECT
public:
    enum VideoCodecConfig { VCC_AUTO, VCC_FORCE_H264, VCC_FORCE_HEVC, VCC_FORCE_HEVC_HDR_DEPRECATED, VCC_FORCE_AV1 };
    Q_ENUM(VideoCodecConfig)
    enum VideoDecoderSelection { VDS_AUTO, VDS_FORCE_HARDWARE, VDS_FORCE_SOFTWARE };
    Q_ENUM(VideoDecoderSelection)
    enum WindowMode { WM_FULLSCREEN, WM_FULLSCREEN_DESKTOP, WM_WINDOWED };
    Q_ENUM(WindowMode)
    P(int, width, 2560) P(int, height, 1440) P(int, fps, 60) P(int, bitrateKbps, 40000) P(bool, unlockBitrate, false)
    P(bool, autoAdjustBitrate, true) P(bool, enableVsync, true) P(bool, framePacing, false) P(bool, enableHdr, false)
    P(bool, enableYUV444, false) P(int, audioConfig, 0) P(bool, playAudioOnHost, false) P(bool, swapFaceButtons, false)
    P(bool, gamepadMouse, true) P(int, videoCodecConfig, 0) P(int, videoDecoderSelection, 0) P(int, windowMode, 0)
    P(bool, showPerformanceOverlay, false)

    // Same values as the real one for the resolutions of the settings
    Q_INVOKABLE int getDefaultBitrate(int width, int height, int fps, bool)
    {
        int factor = width * height <= 1280 * 720 ? 5 : width * height <= 1920 * 1080 ? 10 : width * height <= 2560 * 1440 ? 20 : 40;
        return qRound(factor * (fps <= 60 ? fps : std::sqrt(fps / 60.0) * 60) / 30) * 1000;
    }
    Q_INVOKABLE void save() { printf("call save %dx%d %d fps %d kbps auto=%d\n", width, height, fps, bitrateKbps, autoAdjustBitrate); }
signals:
    void changed();
};

class SystemProperties : public QObject
{
    Q_OBJECT
public:
    P(bool, supportsHdr, true)
signals:
    void changed();
};

class ComputerManager : public QObject
{
    Q_OBJECT
public:
    Q_INVOKABLE void addNewHostManually(const QString& address) { printf("call addNewHostManually %s\n", qPrintable(address)); }
signals:
    void computerAddCompleted(QVariant success, QVariant detectedPortBlocking);
};

class ComputerModel : public QAbstractListModel
{
    Q_OBJECT
public:
    int rowCount(const QModelIndex&) const override { return 2; }
    QVariant data(const QModelIndex& index, int role) const override
    {
        // The first one is paired already
        return role == 0 ? QVariant(index.row() ? "PC del estudio" : "PC de juegos") : QVariant(role == 1 || (role == 2 && index.row() == 0));
    }
    QHash<int, QByteArray> roleNames() const override { return {{0, "name"}, {1, "online"}, {2, "paired"}, {3, "statusUnknown"}}; }
    Q_INVOKABLE void initialize(QObject*) {}
    Q_INVOKABLE QString generatePinString() { return "4821"; }
    Q_INVOKABLE void pairComputer(int index, const QString& pin) { printf("call pairComputer %d %s\n", index, qPrintable(pin)); instance = this; }
    static inline ComputerModel* instance = nullptr;
signals:
    void pairingCompleted(QVariant error);
};

class Clock : public QAnimationDriver
{
public:
    qint64 now = 0;
    void advance() override { now += 16; advanceAnimation(); }
    qint64 elapsed() const override { return now; }
};

int main(int argc, char* argv[])
{
    qputenv("QT_QPA_PLATFORM", "offscreen");
    // Without this, the offscreen platform falls back to software rendering
    qputenv("QT_QUICK_BACKEND", "rhi");
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Metal);
    QGuiApplication app(argc, argv);
    QQuickStyle::setStyle("Material");
    ConsoleController controller;
    // Values that must be there from the start
    int first = 2;
    for (; first < argc && QByteArray(argv[first]).startsWith("initial:"); first++) {
        QString value = QString::fromUtf8(argv[first]).section(':', 1);
        controller.setProperty(value.section('=', 0, 0).toLatin1(), value.section('=', 1));
    }
    ComputerManager computers;
    StreamingPreferences preferences;
    SystemProperties properties;
    qmlRegisterSingletonInstance("ConsoleController", 1, 0, "ConsoleController", &controller);
    qmlRegisterSingletonInstance("ComputerManager", 1, 0, "ComputerManager", &computers);

    qmlRegisterSingletonInstance("StreamingPreferences", 1, 0, "StreamingPreferences", &preferences);
    qmlRegisterSingletonInstance("SystemProperties", 1, 0, "SystemProperties", &properties);
    qmlRegisterType<ComputerModel>("ComputerModel", 1, 0, "ComputerModel");

    Clock clock;
    clock.install();
    QQuickRenderControl control;
    QQuickWindow window(&control);
    QQmlEngine engine;
    QQmlComponent component(&engine, QUrl("qrc:/Harness.qml"));
    auto root = qobject_cast<QQuickItem*>(component.create());
    if (!root) {
        qCritical() << component.errors();
        return 1;
    }
    QSize size(1920, 1080);
    root->setParentItem(window.contentItem());
    window.setGeometry(QRect(QPoint(), size));
    window.contentItem()->setSize(size);
    if (!control.initialize()) {
        qCritical("No GPU");
        return 1;
    }

    QRhi* rhi = control.rhi();
    std::unique_ptr<QRhiTexture> texture(rhi->newTexture(QRhiTexture::RGBA8, size, 1, QRhiTexture::RenderTarget | QRhiTexture::UsedAsTransferSource));
    texture->create();
    std::unique_ptr<QRhiRenderBuffer> depth(rhi->newRenderBuffer(QRhiRenderBuffer::DepthStencil, size));
    depth->create();
    QRhiTextureRenderTargetDescription description((QRhiColorAttachment(texture.get())));
    description.setDepthStencilBuffer(depth.get());
    std::unique_ptr<QRhiTextureRenderTarget> target(rhi->newTextureRenderTarget(description));
    std::unique_ptr<QRhiRenderPassDescriptor> pass(target->newCompatibleRenderPassDescriptor());
    target->setRenderPassDescriptor(pass.get());
    target->create();
    window.setRenderTarget(QQuickRenderTarget::fromRhiRenderTarget(target.get()));
    QCoreApplication::sendEvent(&window, new QFocusEvent(QEvent::FocusIn));

    auto frame = [&](const QString& file = QString()) {
        // The scene measures the time between frames on its own
        QThread::msleep(13);
        clock.advance();
        QCoreApplication::processEvents();
        control.polishItems();
        control.beginFrame();
        control.sync();
        control.render();
        QRhiReadbackResult result;
        if (!file.isEmpty()) {
            auto batch = rhi->nextResourceUpdateBatch();
            batch->readBackTexture(texture.get(), &result);
            control.commandBuffer()->resourceUpdate(batch);
        }
        control.endFrame();
        if (!file.isEmpty()) {
            rhi->finish();
            QImage(reinterpret_cast<const uchar*>(result.data.constData()), size.width(), size.height(),
                   QImage::Format_RGBA8888).convertToFormat(QImage::Format_RGB32).save(file);
        }
    };

    for (int i = 0; i < 10; i++) {
        frame();
    }
    for (int i = first; i < argc; i++) {
        QString step = QString::fromUtf8(argv[i]), value = step.section(QRegularExpression("[:=]"), 1);
        if (step.startsWith("wait:")) {
            for (int ms = value.toInt(); ms > 0; ms -= 16) {
                frame();
            }
        }
        else if (step.startsWith("shot:")) {
            frame(QString("%1/%2.png").arg(argv[1], value));
        }
        else if (step.startsWith("key:")) {
            int key = QMetaEnum::fromType<Qt::Key>().keyToValue(("Key_" + value).toLatin1());
            QString typed = value.length() == 1 ? value.toLower() : QString();
            QKeyEvent press(QEvent::KeyPress, key, Qt::NoModifier, typed), release(QEvent::KeyRelease, key, Qt::NoModifier);
            QCoreApplication::sendEvent(&window, &press);
            QCoreApplication::sendEvent(&window, &release);
        }
        else if (step.startsWith("mouse:")) {
            // On the 1280x720 stage
            QPointF at = QPointF(value.section(',', 0, 0).toDouble(), value.section(',', 1).toDouble()) * size.width() / 1280;
            QMouseEvent move(QEvent::MouseMove, at, window.mapToGlobal(at), Qt::NoButton, Qt::NoButton, Qt::NoModifier);
            QCoreApplication::sendEvent(&window, &move);
        }
        else if (step.startsWith("other:")) {
            emit controller.otherAppRunning(value);
        }
        else if (step.startsWith("launching=") || step.startsWith("holding=") || step.startsWith("covered=")) {
            root->findChild<QObject*>("scene")->setProperty(step.section('=', 0, 0).toLatin1(), value == "1");
        }
        else if (step.startsWith("paired:")) {
            emit ComputerModel::instance->pairingCompleted(value.isEmpty() ? QVariant() : value);
        }
        else {
            controller.setProperty(step.section('=', 0, 0).toLatin1(), value);
            emit controller.changed();
        }
    }
    fflush(stdout);
    _exit(0);
}

#include "main.moc"
