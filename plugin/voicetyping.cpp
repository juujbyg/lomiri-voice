// LomiriVoice: lets the on-screen keyboard (maliit-server) run one dictation at
// a time. The work is done by engine/voice_engine.py in its own process, so a
// crash or a slow model never takes the keyboard down; this side only starts
// it, reads its JSON lines and stops it.
//
// QML (QML2_IMPORT_PATH holds the folder with LomiriVoice/):
//   import LomiriVoice 1.0
//   VoiceTyping.supports("es")     a model for that keyboard language is installed
//   VoiceTyping.start(lang, sentenceStart, needSpace)
//   VoiceTyping.stop()              stop listening; the last words still arrive
//   VoiceTyping.cancel()            stop now, drop what isn't final yet
//   VoiceTyping.state               "idle", "starting", "listening", "stopping"
//   VoiceTyping.level               microphone level 0..1
//   signals partial(text), final(text), finished(heard), failed(message)
//   VoiceTyping.showText(maliit_input_method, text)    underlined, not yet final
//   VoiceTyping.commitText(maliit_input_method, text)  insert for good
//
// Text goes to the app through maliit's input method host, the same way the
// keyboard sends typed text, but without the keyboard's word engine: its
// predictor (presage) aborts the whole keyboard on long multi-word preedit
// ("Assertion `numerator <= denominator' failed").
//
// Files live in LOMIRI_VOICE_DIR (default /userdata/lomiri-voice):
//   engine/voice_engine.py, engine/libvosk.so, models/<language>/

#include <maliit/plugins/abstractinputmethod.h>
#include <maliit/plugins/abstractinputmethodhost.h>
#include <maliit/namespace.h>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QQmlEngine>
#include <QQmlExtensionPlugin>
#include <QTimer>
#include <QtQml>

class VoiceTyping : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(double level READ level NOTIFY levelChanged)
    Q_PROPERTY(bool available READ available CONSTANT)
    // Tests only: a folder where VoiceBar saves keyboard snapshots (LOMIRI_VOICE_SNAPSHOT).
    Q_PROPERTY(QString snapshotDir READ snapshotDir CONSTANT)

public:
    explicit VoiceTyping(QObject *parent = nullptr) : QObject(parent)
    {
        m_dir = qEnvironmentVariable("LOMIRI_VOICE_DIR", QStringLiteral("/userdata/lomiri-voice"));
    }
    ~VoiceTyping() override { cancel(); }

    QString state() const { return m_state; }
    double level() const { return m_level; }
    bool available() const { return QFile::exists(enginePath()); }
    QString snapshotDir() const { return qEnvironmentVariable("LOMIRI_VOICE_SNAPSHOT"); }

    Q_INVOKABLE bool supports(const QString &language) const
    {
        const QString code = language.left(2).toLower();
        return available() && !code.isEmpty() && QDir(modelPath(code)).exists();
    }

    // True for password fields (and when the field can't be asked): no microphone there.
    Q_INVOKABLE bool hiddenField(QObject *inputMethod) const
    {
        MAbstractInputMethodHost *h = host(inputMethod);
        if (!h)
            return true;
        bool valid = false;
        const bool hidden = h->hiddenText(valid);
        return valid ? hidden : false;
    }

    Q_INVOKABLE bool showText(QObject *inputMethod, const QString &text)
    {
        MAbstractInputMethodHost *h = host(inputMethod);
        if (!h)
            return false;
        QList<Maliit::PreeditTextFormat> formats;
        if (!text.isEmpty())
            formats << Maliit::PreeditTextFormat(0, text.length(), Maliit::PreeditDefault);
        h->sendPreeditString(text, formats, 0, 0, text.length());
        return true;
    }

    Q_INVOKABLE bool commitText(QObject *inputMethod, const QString &text)
    {
        MAbstractInputMethodHost *h = host(inputMethod);
        if (!h)
            return false;
        h->sendCommitString(text, 0, 0, -1);
        return true;
    }

    Q_INVOKABLE void start(const QString &language, bool sentenceStart, bool needSpace)
    {
        if (m_proc)
            return;
        const QString code = language.left(2).toLower();
        if (!supports(code)) {
            Q_EMIT failed(QStringLiteral("no voice model for this language"));
            return;
        }
        m_heard = false;
        m_done = false;
        m_cancelled = false;
        m_buffer.clear();

        m_proc = new QProcess(this);
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.remove(QStringLiteral("PULSE_PROP"));       // maliit's is for key click sounds
        m_proc->setProcessEnvironment(env);
        m_proc->setProcessChannelMode(QProcess::SeparateChannels);
        m_proc->setStandardErrorFile(QProcess::nullDevice());
        connect(m_proc, &QProcess::readyReadStandardOutput, this, &VoiceTyping::readOutput);
        connect(m_proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
                this, &VoiceTyping::onFinished);
        connect(m_proc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart) {
                Q_EMIT failed(QStringLiteral("the speech engine didn't start"));
                cleanup();
            }
        });

        QStringList args{QStringLiteral("-I"), enginePath(),
                         QStringLiteral("--model"), modelPath(code),
                         QStringLiteral("--lang"), code};
        if (sentenceStart)
            args << QStringLiteral("--sentence-start");
        if (needSpace)
            args << QStringLiteral("--space");
        setState(QStringLiteral("starting"));
        m_proc->start(QStringLiteral("/usr/bin/python3"), args);

        // Never leave the microphone open: the engine stops itself after two
        // minutes; this is the backstop in case it hangs.
        m_guard.setSingleShot(true);
        m_guard.start(150 * 1000);
        connect(&m_guard, &QTimer::timeout, this, &VoiceTyping::cancel, Qt::UniqueConnection);
    }

    Q_INVOKABLE void stop()
    {
        if (!m_proc || m_state == QLatin1String("stopping"))
            return;
        setState(QStringLiteral("stopping"));
        m_proc->write("stop\n");
        m_proc->closeWriteChannel();
    }

    Q_INVOKABLE void cancel()
    {
        if (!m_proc)
            return;
        m_cancelled = true;
        QProcess *p = m_proc;
        p->disconnect(this);
        p->terminate();
        if (!p->waitForFinished(500))
            p->kill();
        p->waitForFinished(500);
        cleanup();
        Q_EMIT finished(m_heard);
    }

Q_SIGNALS:
    void stateChanged();
    void levelChanged();
    void partial(const QString &text);
    void final(const QString &text);
    void finished(bool heard);
    void failed(const QString &message);

private:
    static MAbstractInputMethodHost *host(QObject *inputMethod)
    {
        auto *im = qobject_cast<MAbstractInputMethod *>(inputMethod);
        return im ? im->inputMethodHost() : nullptr;
    }

    QString enginePath() const { return m_dir + QStringLiteral("/engine/voice_engine.py"); }
    QString modelPath(const QString &code) const { return m_dir + QStringLiteral("/models/") + code; }

    void setState(const QString &s)
    {
        if (s != m_state) {
            m_state = s;
            Q_EMIT stateChanged();
        }
    }

    void readOutput()
    {
        m_buffer += m_proc->readAllStandardOutput();
        int nl;
        while ((nl = m_buffer.indexOf('\n')) >= 0) {
            const QByteArray line = m_buffer.left(nl);
            m_buffer.remove(0, nl + 1);
            const QJsonObject o = QJsonDocument::fromJson(line).object();
            if (o.contains(QLatin1String("level"))) {
                m_level = o.value(QLatin1String("level")).toDouble();
                Q_EMIT levelChanged();
            } else if (o.contains(QLatin1String("partial"))) {
                Q_EMIT partial(o.value(QLatin1String("partial")).toString());
            } else if (o.contains(QLatin1String("final"))) {
                m_heard = true;
                Q_EMIT final(o.value(QLatin1String("final")).toString());
            } else if (o.contains(QLatin1String("ready"))) {
                if (m_state == QLatin1String("starting"))
                    setState(QStringLiteral("listening"));
            } else if (o.contains(QLatin1String("done"))) {
                m_done = true;
                m_heard = o.value(QLatin1String("heard")).toBool();
            } else if (o.contains(QLatin1String("error"))) {
                m_error = o.value(QLatin1String("error")).toString();
            }
        }
    }

    void onFinished(int code, QProcess::ExitStatus status)
    {
        readOutput();
        const bool ok = m_done && status == QProcess::NormalExit && code == 0;
        const QString error = m_error.isEmpty() ? QStringLiteral("the speech engine stopped") : m_error;
        const bool heard = m_heard;
        cleanup();
        if (!ok && !m_cancelled)
            Q_EMIT failed(error);
        Q_EMIT finished(heard);
    }

    void cleanup()
    {
        m_guard.stop();
        if (m_proc) {
            m_proc->disconnect(this);
            m_proc->deleteLater();
            m_proc = nullptr;
        }
        m_error.clear();
        m_level = 0;
        Q_EMIT levelChanged();
        setState(QStringLiteral("idle"));
    }

    QString m_dir;
    QString m_state = QStringLiteral("idle");
    QString m_error;
    double m_level = 0;
    bool m_heard = false;
    bool m_done = false;
    bool m_cancelled = false;
    QByteArray m_buffer;
    QProcess *m_proc = nullptr;
    QTimer m_guard;
};

class LomiriVoicePlugin : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QQmlExtensionInterface/1.0")
public:
    void registerTypes(const char *uri) override
    {
        qmlRegisterSingletonType<VoiceTyping>(uri, 1, 0, "VoiceTyping",
            [](QQmlEngine *, QJSEngine *) -> QObject * { return new VoiceTyping; });
    }
};

#include "voicetyping.moc"
