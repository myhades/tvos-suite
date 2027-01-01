#include <cerrno>
#include <fcntl.h>
#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>
#include <QFile>
#include <QProcess>
#include <QQmlExtensionPlugin>
#include <QtQml>

// IconTile asks Qt Quick for 512px textures. Keep the original file for
// other consumers; cache only the result of Qt's own PNG reader at this size.
#include <QQuickImageProvider>
#include <QImageReader>
#include <QSaveFile>
#include <QBuffer>
#include <QThreadPool>
#include <QCryptographicHash>
#include <QThread>

namespace {
const QString iconRoot = QStringLiteral("/media/internal/tvos_suite/apps/");
const QString thumbRoot = QStringLiteral("/var/lib/tvos-suite/cache/tiles/");

class SaveTile final : public QRunnable {
    QString path;
    QByteArray key;
    QImage image;
public:
    SaveTile(const QString &target, const QByteArray &digest, const QImage &pixels)
        : path(target), key(digest), image(pixels) {}
    void run() override {
        QThread::currentThread()->setPriority(QThread::LowestPriority);
        QSaveFile file(path);
        if (file.open(QIODevice::WriteOnly) && file.write(key) == key.size() &&
                image.save(&file, "PNG", 78))
            file.commit();
    }
};

class HomeTiles final : public QQuickImageProvider {
    QThreadPool writes;
public:
    HomeTiles() : QQuickImageProvider(Image, ForceAsynchronousImageLoading) {
        writes.setMaxThreadCount(1);
    }
    QImage requestImage(const QString &id, QSize *size, const QSize &request) override {
        const QString name = id.section('?', 0, 0);
        static const QRegularExpression allowed(QStringLiteral("^[a-zA-Z0-9_][a-zA-Z0-9_.-]*/icon\\.[pP][nN][gG]$"));
        if (!allowed.match(name).hasMatch()) return {};
        QFile file(iconRoot + name);
        if (QFileInfo(file).canonicalFilePath() != file.fileName() || !file.open(QIODevice::ReadOnly))
            return {};
        QCryptographicHash hash(QCryptographicHash::Sha256);
        if (!hash.addData(&file) || !file.seek(0)) return {};
        QImageReader reader(&file, "png");
        const QSize original = reader.size();
        if (size) *size = original;
        if (original.isEmpty() || request != QSize(512,512) ||
                (original.width() <= 512 && original.height() <= 512)) return reader.read();
        const qreal factor = 512.0 / qMax(original.width(), original.height());
        const QSize scaled(qRound(original.width()*factor), qRound(original.height()*factor));
        reader.setScaledSize(scaled);

        // Key by content, even when an import preserves the file timestamp.
        // Never allow a broken or unavailable cache to hide a valid icon.
        const QFileInfo dir(thumbRoot.left(thumbRoot.size()-1));
        if (!dir.exists()) QDir().mkdir(dir.filePath());
        if (dir.canonicalFilePath() != dir.filePath()) return reader.read();
        // The TV's PNG decoder may discard text chunks. Prefix the PNG
        // with the fixed-length digest and commit both in one rename.
        const QByteArray key = hash.result();
        const QString path = thumbRoot + name.section('/', 0, 0) + ".png.tile";
        QFile cached(path);
        if (QFileInfo(path).canonicalFilePath() == path && cached.open(QIODevice::ReadOnly)
                && cached.size() <= 2 * 1024 * 1024 && cached.read(key.size()) == key) {
            QBuffer data;
            data.setData(cached.readAll());
            data.open(QIODevice::ReadOnly);
            QImageReader thumb(&data, "png");
            if (thumb.size() == scaled) {
                QImage image = thumb.read();
                if (!image.isNull()) return image;
            }
        }
        QImage result = reader.read();
        if (!result.isNull()) writes.start(new SaveTile(path, key, result));
        return result;
    }
};
}

// On webOS TV 11.2 the stock QML card already runs as the installer user,
// but its public Luna client role isn't usable until setup has installed it.
// There is deliberately no command, path or launch parameter supplied by QML.
class FirstLaunch : public QObject {
    Q_OBJECT
    QProcess job;
public:
    Q_PROPERTY(bool tileCache READ tileCache CONSTANT)
    bool tileCache() const { return true; }
    FirstLaunch() {
        connect(&job, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) emit failed();
        });
        connect(&job, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
                this, [this](int code, QProcess::ExitStatus status) {
            if (code || status != QProcess::NormalExit) emit failed();
        });
    }

    // Qt 5.12 remembers the cache flags before it resolves the first import.
    // Re-enter our runner once before showing the window. Keep SAM's PID,
    // command line and application identity. Failure leaves normal startup intact.
    Q_INVOKABLE void prepareCache() {
        if (qEnvironmentVariableIsSet("TVOS_SUITE_CACHE_STARTED")) return;
        const auto args = QCoreApplication::arguments();
        if (args.size() != 2 || args.at(0) != QLatin1String("/usr/bin/qml-runner")) return;
        const auto config = args.at(1).toUtf8();
        const auto launch = QJsonDocument::fromJson(config).object();
        if (launch.value("appId").toString() != QLatin1String("io.github.myhades.tvossuite")) return;

        // A fresh install has no service-owned data directory yet. Never let
        // Qt create it with default permissions, or follow a redirected cache.
        for (auto path : {"/var/lib/tvos-suite", "/var/lib/tvos-suite/cache"}) {
            struct stat st;
            if (mkdir(path, 0700) && errno != EEXIST) return;
            if (lstat(path, &st) || !S_ISDIR(st.st_mode) || st.st_uid != geteuid()
                    || (st.st_mode & 0077) || access(path, W_OK | X_OK)) return;
        }
        if (!qputenv("TVOS_SUITE_CACHE_STARTED", "1")
                || !qputenv("XDG_CACHE_HOME", "/var/lib/tvos-suite/cache")
                || !qputenv("QML_FORCE_DISK_CACHE", "1")) return;
        // The stock runner sets APP_ID and opens its own IPC endpoints.
        // Inheriting this state breaks SAM relaunch on C5. Keep stdio, but
        // close the first pass's descriptors only if exec succeeds.
        qunsetenv("APP_ID");
        if (auto fds = opendir("/proc/self/fd")) {
            while (auto entry = readdir(fds)) {
                int fd = 0;
                for (auto digit = entry->d_name; *digit >= '0' && *digit <= '9'; ++digit)
                    fd = fd * 10 + (*digit - '0');
                if (fd > 2) fcntl(fd, F_SETFD, FD_CLOEXEC);
            }
            closedir(fds);
        }
        execl("/usr/bin/qml-runner", "/usr/bin/qml-runner", config.constData(), static_cast<char *>(nullptr));
    }

    Q_INVOKABLE void start() {
        if (job.state() != QProcess::NotRunning) return;
        const QString base = QStringLiteral("/var/lib/tvos-suite/lifecycle/");
        if (QFile::exists(base + "installed.json") || QFile::exists(base + "transaction.json"))
            return;
        job.start(QStringLiteral("/usr/bin/systemd-run"),
                  {"--collect", "--wait", "--unit=tvos-suite-initialize",
                   "/usr/bin/python3", "-B",
                   "/media/developer/apps/usr/palm/applications/io.github.myhades.tvossuite/bootstrap/lifecycle.py",
                   "first-launch"});
    }

signals:
    void failed();
};

class FirstLaunchPlugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void initializeEngine(QQmlEngine *engine, const char *) override {
        engine->addImageProvider(QStringLiteral("suite-tiles"), new HomeTiles);
    }
    void registerTypes(const char *uri) override {
        qmlRegisterType<FirstLaunch>(uri, 1, 0, "FirstLaunch");
    }
};

#include "firstlaunch.moc"
