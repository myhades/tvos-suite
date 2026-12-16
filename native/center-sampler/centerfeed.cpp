#include <QQmlExtensionPlugin>
#include <QPointer>
#include <QMutexLocker>
#include <QQuickWindow>
#include <QScreen>
#include <QQuickItem>
#include <QSGSimpleTextureNode>
#include <QElapsedTimer>
#include <QSocketNotifier>
#include <QTimer>
#include <QImage>
#include <QRegularExpression>
#include <QtEndian>
#include <atomic>
#include <array>
#include <cerrno>
#include <ctime>
#include <deque>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

class CenterFeed : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(int interval MEMBER sampleInterval)
    Q_PROPERTY(int columns MEMBER columns)
    Q_PROPERTY(int pulse READ pulse NOTIFY pulseChanged)
    Q_PROPERTY(bool hasImage READ hasImage NOTIFY hasImageChanged)
public:
    CenterFeed() {
        setFlag(ItemHasContents);
        timer.setTimerType(Qt::PreciseTimer);
        connect(&timer,&QTimer::timeout,this,&CenterFeed::tick);
    }
    ~CenterFeed() override { stop(); }
    int pulse() const { return activePhase; }
    bool hasImage() const { return liveImage; }
    Q_INVOKABLE void start(QQuickWindow *window,const QString &token) {
        stop();
        if(!window || (columns!=56 && columns!=112 && columns!=168) || !QRegularExpression("^[0-9]{1,24}\\.center$").match(token).hasMatch()) return;
        target=window;
        path="/tmp/tvos-suite-app-frames/"+token.toLatin1()+".sock";
        clock.start(); nextDue=0; inputUntil=0; lastInputReservation=-200; lastValid=0; darkSince=-1;
        sync=connect(window,&QQuickWindow::afterSynchronizing,this,[this]{
            const uint tag=requested.exchange(0);
            submitted.store(tag);
            // The scene graph has copied the mask uniform. Queue its removal
            // now so the GUI can prepare the clean buffer while this one draws.
            if(tag) QMetaObject::invokeMethod(this,[this,tag]{
                if(seq==tag) clearPulse();
            },Qt::QueuedConnection);
        },Qt::DirectConnection);
        swapped=connect(window,&QQuickWindow::frameSwapped,this,[this]{
            const uint tag=submitted.exchange(0);
            if(!tag) return;
            QMutexLocker lock(&socketMutex);
            if(tag!=socketTag || fd<0) return;
            timespec swapTime{};
            clock_gettime(CLOCK_MONOTONIC,&swapTime);
            uchar capture[13]={'C'};
            qToLittleEndian<quint32>(tag,capture+1);
            qToLittleEndian<quint64>(quint64(swapTime.tv_sec)*1000000000ULL+swapTime.tv_nsec,capture+5);
            if(::send(fd,capture,sizeof(capture),MSG_NOSIGNAL)!=sizeof(capture)) {
                if(errno==EAGAIN || errno==EWOULDBLOCK) {
                    const QByteArray retry(reinterpret_cast<const char *>(capture),sizeof(capture));
                    QMetaObject::invokeMethod(this,[this,tag,retry]{sendPart(tag,retry);},Qt::QueuedConnection);
                } else QMetaObject::invokeMethod(this,[this,tag]{if(seq==tag) stop();},Qt::QueuedConnection);
            } else QMetaObject::invokeMethod(this,[this,tag]{
                if(target && seq==tag) {captureSent=true;scheduleCapture();}
            },Qt::QueuedConnection);
        },Qt::DirectConnection);
        timer.setSingleShot(false);
        timer.start(qBound(28,sampleInterval,100));
        tick();
    }
    Q_INVOKABLE void prioritizeInput() {
        if(!target) return;
        const qint64 now=clock.elapsed();
        // Reserve the first focus frame for initiating GPU work. Repeats cannot keep extending a
        // busy interval indefinitely while the application behind us changes.
        if(now>=inputUntil && now-lastInputReservation>=110) {
            lastInputReservation=now;
            const qreal refresh=target->screen() ? target->screen()->refreshRate() : 60;
            inputUntil=now+qRound(1000/qBound<qreal>(60,refresh,240));
        }
    }
    Q_INVOKABLE void stop() {
        timer.stop();
        QObject::disconnect(sync); QObject::disconnect(swapped);
        requested=0; submitted=0;
        if(notifier){notifier->setEnabled(false);notifier->deleteLater();notifier=nullptr;}
        {
            QMutexLocker lock(&socketMutex);
            socketTag=0;
            if(fd>=0){::close(fd);fd=-1;}
        }
        ready=false;target=nullptr;pending.clear();
        clearPulse();setImage({});
    }
signals:
    void initialFrameReady();
    void planRequested(uint ticket,int grid);
    void pulseChanged();
    void hasImageChanged();
protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override {
        delete old;
        if(patch.isNull() || !window()) return nullptr;
        auto *texture=window()->createTextureFromImage(patch);
        if(!texture) return nullptr;
        auto *node=new QSGSimpleTextureNode;
        node->setTexture(texture);
        node->setOwnsTexture(true);
        node->setFiltering(QSGTexture::Linear);
        node->setRect(boundingRect());
        return node;
    }
private:
    void clearPulse() {
        if(activePhase==-1) return;
        activePhase=-1;emit pulseChanged();
        if(target)target->update();
    }
    void setImage(const QImage &im) {
        bool nextLive=!im.isNull();
        bool changed=liveImage!=nextLive;
        if(im.isNull() && patch.isNull() && !changed) return;
        liveImage=nextLive;
        patch=im;
        update();
        if(changed) emit hasImageChanged();
        if(target) target->update();
    }
    bool canPrepare() const {
        // Both packets must have reached the ordered socket before another
        // ticket can reuse the probe. The worker owns only one capture surface.
        return pending.empty() || (pending.size()<2 && planSent && captureSent);
    }
    void scheduleCapture() {
        if(!ready || !target) return;
        qint64 due=canPrepare() ? qMax(nextDue,inputUntil) : pending.front().armed+350;
        timer.start(int(qMax<qint64>(0,due-clock.elapsed())));
    }
    void tick() {
        if(fd<0){
            if(clock.elapsed()>3500){stop();return;}
            sockaddr_un addr{};addr.sun_family=AF_UNIX;
            qstrncpy(addr.sun_path,path.constData(),sizeof(addr.sun_path));
            int sock=::socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC|SOCK_NONBLOCK,0);
            if(sock<0)return;
            if(::connect(sock,reinterpret_cast<sockaddr *>(&addr),sizeof(addr))<0){::close(sock);return;}
            // Leave room for one full-resolution RGBA plan in a single packet.
            int sendBuffer=2*(columns*(columns*45/28)*4+1024);
            ::setsockopt(sock,SOL_SOCKET,SO_SNDBUF,&sendBuffer,sizeof(sendBuffer));
            const uchar hello[]={'H',uchar(columns)};
            if(::send(sock,hello,sizeof(hello),MSG_NOSIGNAL)!=sizeof(hello)){::close(sock);return;}
            { QMutexLocker lock(&socketMutex); fd=sock; }
            notifier=new QSocketNotifier(fd,QSocketNotifier::Read,this);
            connect(notifier,&QSocketNotifier::activated,this,[this](int){receive();});
            return;
        }
        if(!pending.empty() && clock.elapsed()-pending.front().armed>=350) {stop();return;}
        if(!ready) return;
        const qint64 now=clock.elapsed(), due=qMax(nextDue,inputUntil);
        if(!canPrepare() || now<due){scheduleCapture();return;}
        const int interval=qBound(28,sampleInterval,100);
        nextDue=(now-nextDue<interval ? nextDue : now)+interval;
        ++seq;
        if(!seq) ++seq;
        { QMutexLocker lock(&socketMutex); socketTag=seq; }
        pending.push_back({seq,now});
        captureSent=planSent=false;
        scheduleCapture();
        activePhase=int(seq%8);requested=seq;
        emit pulseChanged();
        emit planRequested(seq,columns);
        target->update();
    }
public:
    Q_INVOKABLE void discardPlan(uint ticket) { submitPlan(ticket,QImage()); }
    Q_INVOKABLE void submitPlan(uint ticket,const QImage &image) {
        if(!target || pending.empty() || planSent || ticket!=seq) return;
        QByteArray packet(5,'\0');
        packet[0]='P';
        qToLittleEndian<quint32>(ticket,reinterpret_cast<uchar *>(packet.data()+1));
        if(image.size()==QSize(columns,columns*45/28)) {
            const auto data=image.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
            packet.append(reinterpret_cast<const char *>(data.constBits()),columns*(columns*45/28)*4);
        }
        // A short plan reports a failed readback and lets this capture be discarded.
        sendPart(ticket,packet);
    }
private:
    void sendPart(uint ticket,const QByteArray &packet) {
        if(!target || pending.empty() || ticket!=seq) return;
        if(::send(fd,packet.constData(),packet.size(),MSG_NOSIGNAL)!=packet.size()) {
            if(errno==EAGAIN || errno==EWOULDBLOCK)
                QTimer::singleShot(2,this,[this,ticket,packet]{sendPart(ticket,packet);});
            else stop();
            return;
        }
        if(packet[0]=='C') captureSent=true;
        else planSent=true;
        scheduleCapture();
    }
    void receive() {
        std::array<uchar,5+168*270*3> buf;
        const int rows=columns*45/28,bytes=columns*rows*3;
        ssize_t n=::recv(fd,buf.data(),buf.size(),0);
        if(n<1){stop();return;}
        if(n==1 && buf[0]=='U') {stop();emit initialFrameReady();return;}
        if((n==1+bytes && buf[0]=='R') || (n==1 && buf[0]=='D')) {
            if(buf[0]=='R') setImage(QImage(buf.data()+1,columns,rows,columns*3,QImage::Format_RGB888).copy());
            ready=true;lastValid=clock.elapsed();
            timer.setSingleShot(true);
            nextDue=clock.elapsed()+16;timer.start(16);
            emit initialFrameReady();
            return;
        }
        if(n<5 || pending.empty() || qFromLittleEndian<uint>(buf.data()+1)!=pending.front().ticket)return;
        pending.pop_front();
        const qint64 now=clock.elapsed();
        if(buf[0]=='F' || buf[0]=='S') {
            lastValid=now;
            darkSince=-1;
        } else if(buf[0]=='B' && darkSince<0) {
            darkSince=now;
        }
        if(buf[0]=='F' && n==5+bytes) {
            setImage(QImage(buf.data()+5,columns,rows,columns*3,QImage::Format_RGB888).copy());
        }
        else if((buf[0]=='B' && now-darkSince>=220) ||
                (buf[0]=='M' && now-lastValid>=750)) {
            setImage({});
        }
        scheduleCapture();
    }
    int sampleInterval=28,columns=168;
    int activePhase=-1,fd=-1;
    uint seq=0,socketTag=0;
    QMutex socketMutex;
    qint64 nextDue=0,inputUntil=0,lastInputReservation=-200;
    qint64 lastValid=0,darkSince=-1;
    struct Request { uint ticket; qint64 armed; };
    std::deque<Request> pending;
    bool ready=false,captureSent=false,planSent=false,liveImage=false;
    QImage patch;
    QByteArray path;
    QPointer<QQuickWindow> target;
    QTimer timer;
    QElapsedTimer clock;
    QSocketNotifier *notifier=nullptr;
    QMetaObject::Connection sync,swapped;
    std::atomic<uint> requested{0},submitted{0};
};

class CenterPlugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override {qmlRegisterType<CenterFeed>(uri,1,0,"CenterFeed");}
};
#include "centerfeed.moc"
