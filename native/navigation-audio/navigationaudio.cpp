#include <QQmlExtensionPlugin>
#include <QDir>
#include <QDebug>
#include <QElapsedTimer>
#include <QHash>
#include <QThread>
#include <QUrl>
#include <qqml.h>
#include <SDL.h>
#include <SDL_mixer.h>

// This object lives entirely on the audio worker. SDL mixes active voices on
// its device callback thread; no device or filesystem operation runs in QML.
class Mixer : public QObject {
public:
    void load(const QUrl &directory) {
        if (directory == root) return;
        clear();
        root = directory;
        if (!root.isLocalFile()) return;
        QDir dir(root.toLocalFile());
        if (!dir.exists()) return;
        if (SDL_InitSubSystem(SDL_INIT_AUDIO) != 0) {
            qWarning() << "Navigation audio:" << SDL_GetError();
            return;
        }
        initialized = true;
        if (Mix_OpenAudio(48000, AUDIO_S16SYS, 2, 512) != 0) {
            qWarning() << "Navigation audio:" << Mix_GetError();
            return;
        }
        opened = true;
        Mix_AllocateChannels(10);
        for (const QString &name : {QStringLiteral("focus_change_app_icon"), QStringLiteral("focus_change_small"),
                                   QStringLiteral("focus_change_large"), QStringLiteral("navigation_push"),
                                   QStringLiteral("navigation_pop")}) {
            auto path = QFile::encodeName(dir.filePath(name + ".wav"));
            if (auto *sample = Mix_LoadWAV(path.constData())) {
                // Ten coincident peaks must still fit in the signed PCM output.
                auto pcm = reinterpret_cast<const Sint16 *>(sample->abuf);
                int peak = 1;
                for (Uint32 i = 0; i < sample->alen / sizeof(Sint16); ++i)
                    peak = qMax(peak, qAbs(int(pcm[i])));
                Mix_VolumeChunk(sample, qMin(MIX_MAX_VOLUME, 2949 * MIX_MAX_VOLUME / peak));
                samples.insert(name, sample);
            }
        }
    }

    void play(const QString &name, double left, double right) {
        auto *sample = samples.value(name, nullptr);
        if (!sample) return;
        const bool navigation = name.startsWith("navigation_");
        const int end = navigation ? 10 : 6;
        for (int channel = navigation ? 6 : 0; channel < end; ++channel) {
            if (Mix_Playing(channel)) continue;
            Mix_SetPanning(channel, qRound(255 * qBound(0.0, left, 1.0)),
                                    qRound(255 * qBound(0.0, right, 1.0)));
            Mix_PlayChannel(channel, sample, 0);
            break;
        }
    }
    ~Mixer() override { clear(); }

private:
    void clear() {
        if (opened) {
            Mix_HaltChannel(-1);
            for (auto *sample : samples) Mix_FreeChunk(sample);
            samples.clear();
            Mix_CloseAudio();
            opened = false;
        }
        if (initialized) { SDL_QuitSubSystem(SDL_INIT_AUDIO); initialized = false; }
    }
    QUrl root;
    QHash<QString, Mix_Chunk *> samples;
    bool initialized = false;
    bool opened = false;
};

class NavigationAudio : public QObject {
    Q_OBJECT
    Q_PROPERTY(QUrl directory READ directory WRITE setDirectory NOTIFY directoryChanged)
public:
    NavigationAudio() {
        mixer->moveToThread(&thread);
        connect(&thread, &QThread::finished, mixer, &QObject::deleteLater);
        thread.start();
    }
    ~NavigationAudio() override { thread.quit(); thread.wait(); }
    QUrl directory() const { return root; }
    void setDirectory(const QUrl &url) {
        if (url == root) return;
        root = url;
        if (audible) updateOutput();
        emit directoryChanged();
    }
    Q_INVOKABLE void setAudible(bool value) {
        if (value == audible) return;
        audible = value;
        updateOutput();
    }
    Q_INVOKABLE void play(const QString &name, double left, double right) {
        QElapsedTimer age;
        age.start();
        QMetaObject::invokeMethod(mixer, [worker=mixer, name, left, right, age] {
            if (age.elapsed() <= 90) worker->play(name, left, right);
        }, Qt::QueuedConnection);
    }
signals:
    void directoryChanged();
private:
    void updateOutput() {
        auto url = audible ? root : QUrl();
        QMetaObject::invokeMethod(mixer, [worker=mixer, url] { worker->load(url); }, Qt::QueuedConnection);
    }
    bool audible = true;
    QUrl root;
    QThread thread;
    Mixer *mixer = new Mixer;
};

class NavigationPlugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override {
        qmlRegisterType<NavigationAudio>(uri, 1, 0, "NavigationAudio");
    }
};

#include "navigationaudio.moc"
