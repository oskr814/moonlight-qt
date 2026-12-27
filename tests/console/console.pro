QT += core network testlib
QT -= gui
CONFIG += c++17 testcase cmdline
TARGET = tst_homeassistant
INCLUDEPATH += ../../app/backend
SOURCES += tst_homeassistant.cpp ../../app/backend/homeassistantclient.cpp
HEADERS += ../../app/backend/homeassistantclient.h
