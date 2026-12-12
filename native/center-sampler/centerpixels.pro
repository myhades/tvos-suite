QT -= core gui
TEMPLATE = lib
TARGET = centerpixels
SOURCES += pixels.c
HEADERS += probe.h
LIBS += -lhalgal
DESTDIR = ../../app/platform/webos/center
