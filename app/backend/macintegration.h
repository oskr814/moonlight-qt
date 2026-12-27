#pragma once

#include <QString>

class QWindow;

namespace MacIntegration
{
    // The Home Assistant token lives in the login keychain, never in the preferences
    QString readToken();
    bool writeToken(const QString& token);

    // Makes the window as big as its screen, and hides the menu bar and the Dock.
    // Does nothing if that's already the case. Also hides a pointer that has been at rest
    // for a while, so it must be called regularly.
    void coverScreen(QWindow* window);
    void activate();
    // Keeps the window above the ordinary ones, but below those in full screen
    void setOnTop(QWindow* window, bool onTop);

    // Opens the system setting that chooses which app the controller's Home button launches.
    // Returns an error message, or an empty string on success.
    QString openHomeButtonSettings();
}
