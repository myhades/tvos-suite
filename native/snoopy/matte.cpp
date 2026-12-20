#include <QtQuick/QQuickItem>
#include <QtQuick/QQuickWindow>
#include <QtQuick/QSGGeometryNode>
#include <QtQuick/QSGMaterial>
#include <QtQml/QQmlExtensionPlugin>
#include <QtQml/qqml.h>
#include <QtCore/QTimer>
#include <GLES2/gl2.h>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>

static constexpr int W=1920,H=1080;

class YardMaterial: public QSGMaterial {
public:
 GLuint textures[2];
 int revision=-1;
 YardMaterial(){
  setFlag(Blending);
  glGenTextures(2,textures);
  for(int i=0;i<2;++i){
   const GLenum format=i ? GL_RGBA : GL_ALPHA;
   glBindTexture(GL_TEXTURE_2D,textures[i]);
   glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
   glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
   glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);
   glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
   glTexImage2D(GL_TEXTURE_2D,0,format,W,H,0,format,GL_UNSIGNED_BYTE,nullptr);
  }
  glBindTexture(GL_TEXTURE_2D,0);
 }
 ~YardMaterial(){glDeleteTextures(2,textures);}
 QSGMaterialType *type()const override{
  static QSGMaterialType t;
  return &t;
 }
 QSGMaterialShader *createShader()const override;
 void load(const unsigned char *alpha,const unsigned char *yard,int key){
  glBindTexture(GL_TEXTURE_2D,textures[0]);
  glTexSubImage2D(GL_TEXTURE_2D,0,0,0,W,H,GL_ALPHA,GL_UNSIGNED_BYTE,alpha);
  if(revision!=key){
   glBindTexture(GL_TEXTURE_2D,textures[1]);
   glTexSubImage2D(GL_TEXTURE_2D,0,0,0,W,H,GL_RGBA,GL_UNSIGNED_BYTE,yard);
   revision=key;
  }
  glBindTexture(GL_TEXTURE_2D,0);
 }
};

class YardShader:public QSGMaterialShader {
 const char *vertexShader()const override{
  return "attribute highp vec4 vertex; attribute highp vec2 uv;"
         "uniform highp mat4 matrix; varying highp vec2 coord;"
         "void main(){coord=uv; gl_Position=matrix*vertex;}";
 }
 const char *fragmentShader()const override{
  // webOS places video behind Qt. Leave an opening for the video,
  // except where a visitor crosses in front of it.
  return "varying highp vec2 coord; uniform sampler2D maskTex;"
         "uniform sampler2D yardTex; uniform lowp float opacity;"
         "void main(){lowp vec4 yard=texture2D(yardTex,coord);"
         "lowp float a=1.0-texture2D(maskTex,coord).a*(1.0-yard.a);"
         "gl_FragColor=vec4(yard.rgb,1.0)*(opacity*a);}";
 }
 const char *const *attributeNames()const override{
  static const char *names[]={"vertex","uv",nullptr};
  return names;
 }
 // The matte replaces the card pixels, including their alpha. Source-over
 // would leave the opaque launcher behind the video cutout.
 void activate()override{glBlendFunc(GL_ONE,GL_ZERO);}
 void deactivate()override{glBlendFunc(GL_ONE,GL_ONE_MINUS_SRC_ALPHA);}
 void initialize()override{
  program()->setUniformValue("maskTex",0);
  program()->setUniformValue("yardTex",1);
 }
 void updateState(const RenderState &state,QSGMaterial *material,QSGMaterial*)override{
  auto yard=static_cast<YardMaterial*>(material);
  program()->setUniformValue("matrix",state.combinedMatrix());
  program()->setUniformValue("opacity",state.opacity());
  glActiveTexture(GL_TEXTURE1);
  glBindTexture(GL_TEXTURE_2D,yard->textures[1]);
  glActiveTexture(GL_TEXTURE0);
  glBindTexture(GL_TEXTURE_2D,yard->textures[0]);
 }
};
QSGMaterialShader *YardMaterial::createShader()const{return new YardShader;}

class Face:public QSGGeometryNode{
public:
 Face(){
  setGeometry(new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(),4));
  setFlag(OwnsGeometry);
  setMaterial(new YardMaterial);
  setFlag(OwnsMaterial);
 }
 void load(const unsigned char *mask,const unsigned char *image,int key,const QRectF &rect){
  static_cast<YardMaterial*>(material())->load(mask,image,key);
  QSGGeometry::updateTexturedRectGeometry(geometry(),rect,QRectF(0,0,1,1));
  markDirty(DirtyGeometry|DirtyMaterial);
 }
};
class Matte:public QQuickItem {
 Q_OBJECT
 static constexpr size_t plane=W*H, length=4096+41*plane;
 unsigned char *map=nullptr;
 int seq=-1;
 QTimer poll;
public:
 Matte(){
  setFlag(ItemHasContents,true);
  connect(&poll,&QTimer::timeout,this,[this](){
   const int n=__atomic_load_n(reinterpret_cast<const int*>(map)+2,__ATOMIC_ACQUIRE);
   if(n>=0 && n!=seq){seq=n;update();if(window())window()->update();}
  });
  poll.setTimerType(Qt::PreciseTimer);
 }
 ~Matte(){if(map)munmap((void*)map,length);}
 Q_INVOKABLE bool openRing(QString path){
  if(map)return false;
  int fd=open(path.toUtf8().constData(),O_RDWR|O_NOFOLLOW);
  if(fd<0)return false;
  struct stat st;
  if(!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_size==length){
   void *p=mmap(nullptr,length,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
   if(p!=MAP_FAILED)map=(unsigned char*)p;
  }
  close(fd);
  if(map)poll.start(2);
  return map!=nullptr;
 }
 QSGNode *updatePaintNode(QSGNode*old,UpdatePaintNodeData*)override{
  if(seq<0)return old;
  auto node=old?static_cast<Face*>(old):new Face();
  // A slow visitor or animated backdrop must not stall the video matte.
  // Theater writes its own synchronous overlay (ready == 0).
  const int *state=reinterpret_cast<const int*>(map);
  const int ready=__atomic_load_n(state+3,__ATOMIC_ACQUIRE);
  const int frame=(ready>0 && ready<=seq ? ready-1 : seq)%4;
  // Consecutive display ticks can reuse one 12 Hz backdrop.
  const int slot=ready>0 ? (state[9+frame]&3) : frame;
  node->load(map+4096+plane*(seq%25),map+4096+plane*(25+4*slot),
             state[5+slot],boundingRect());
  __atomic_store_n(reinterpret_cast<int*>(map)+4,seq,__ATOMIC_RELEASE);
  return node;
 }
};
class YardPlugin:public QQmlExtensionPlugin{
 Q_OBJECT
 Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
 void registerTypes(const char*uri)override{qmlRegisterType<Matte>(uri,1,0,"Matte");}
};
#include "matte.moc"
