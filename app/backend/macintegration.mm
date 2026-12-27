#include "macintegration.h"

#include <QGuiApplication>
#include <QWindow>
#include <QtDebug>

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#import <Security/Security.h>

static NSMutableDictionary* tokenQuery()
{
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: QCoreApplication::organizationDomain().toNSString(),
        (__bridge id)kSecAttrAccount: @"home-assistant-token",
    } mutableCopy];
}

QString MacIntegration::readToken()
{
    @autoreleasepool {
        NSMutableDictionary* query = tokenQuery();
        query[(__bridge id)kSecReturnData] = @YES;

        CFTypeRef result = nullptr;
        OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
        if (status != errSecSuccess) {
            if (status != errSecItemNotFound) {
                qWarning() << "Unable to read token from keychain:" << status;
            }
            return QString();
        }

        QByteArray data = QByteArray::fromCFData((CFDataRef)result);
        CFRelease(result);
        return QString::fromUtf8(data);
    }
}

bool MacIntegration::writeToken(const QString& token)
{
    @autoreleasepool {
        NSMutableDictionary* query = tokenQuery();
        OSStatus status;

        if (token.isEmpty()) {
            status = SecItemDelete((__bridge CFDictionaryRef)query);
            return status == errSecSuccess || status == errSecItemNotFound;
        }

        NSData* data = [token.toNSString() dataUsingEncoding:NSUTF8StringEncoding];
        status = SecItemUpdate((__bridge CFDictionaryRef)query,
                               (__bridge CFDictionaryRef)@{ (__bridge id)kSecValueData: data });
        if (status == errSecItemNotFound) {
            query[(__bridge id)kSecValueData] = data;
            status = SecItemAdd((__bridge CFDictionaryRef)query, nullptr);
        }
        if (status != errSecSuccess) {
            qWarning() << "Unable to save token to keychain:" << status;
        }
        return status == errSecSuccess;
    }
}

void MacIntegration::coverScreen(QWindow* window)
{
    // The simulator has no real windows
    if (!window || QGuiApplication::platformName() != "cocoa") {
        return;
    }

    @autoreleasepool {
        NSApplicationPresentationOptions options = NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar;
        if (NSApp.presentationOptions != options) {
            NSApp.presentationOptions = options;
        }

        // Ask macOS rather than Qt, which may lag behind when a TV turns on and changes its resolution
        NSWindow* nsWindow = reinterpret_cast<NSView*>(window->winId()).window;
        NSScreen* screen = nsWindow.screen ?: NSScreen.mainScreen;
        if (nsWindow && screen && !NSEqualRects(nsWindow.frame, screen.frame)) {
            qInfo() << "Resizing the window from" << QRectF::fromCGRect(nsWindow.frame)
                    << "to" << QRectF::fromCGRect(screen.frame) << "style" << quint64(nsWindow.styleMask);
            [nsWindow setFrame:screen.frame display:YES];
        }

        // Hidden from the start, until the mouse moves
        static NSPoint pointer = NSEvent.mouseLocation;
        static NSTimeInterval movedAt = 0;
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (!NSEqualPoints(pointer, NSEvent.mouseLocation)) {
            pointer = NSEvent.mouseLocation;
            movedAt = now;
        }
        if (NSApp.active && now - movedAt > 2) {
            [NSCursor setHiddenUntilMouseMoves:YES];
        }
    }
}

void MacIntegration::setOnTop(QWindow* window, bool onTop)
{
    if (QGuiApplication::platformName() == "cocoa") {
        @autoreleasepool {
            reinterpret_cast<NSView*>(window->winId()).window.level = onTop ? NSModalPanelWindowLevel : NSNormalWindowLevel;
        }
    }
}

void MacIntegration::activate()
{
    @autoreleasepool {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

QString MacIntegration::openHomeButtonSettings()
{
    if (@available(macOS 27.0, *)) {
        @autoreleasepool {
            NSError* error = nil;
            GCControllerHomeButtonSettingsManager* manager = [[GCControllerHomeButtonSettingsManager alloc] init];
            BOOL opened = [manager openControllerHomeButtonSettingsForActivity:GCControllerHomeButtonSettingsCustomizeSystemActionActivity
                                                                         error:&error];
            if (opened) {
                return QString();
            }
            qWarning() << "Unable to open Home button settings:" << QString::fromNSString(error.localizedDescription);
            return QCoreApplication::translate("MacIntegration", "No se pudo abrir el ajuste. Conecta un mando e inténtalo de nuevo.");
        }
    }
    return QCoreApplication::translate("MacIntegration", "Este ajuste requiere macOS 27 o posterior.");
}
