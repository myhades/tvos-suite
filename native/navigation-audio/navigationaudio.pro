QT = core qml
TEMPLATE = lib
CONFIG += plugin c++14 link_pkgconfig
PKGCONFIG += SDL2_mixer
TARGET = navigationaudio
SOURCES += navigationaudio.cpp
DESTDIR = ../../app/platform/webos/audio
