QT += core testlib
QT -= gui
CONFIG += c++17 testcase cmdline
TARGET = tst_networktest
INCLUDEPATH += ../../app/backend
SOURCES += tst_networktest.cpp ../../app/backend/networktest.cpp
HEADERS += ../../app/backend/networktest.h
