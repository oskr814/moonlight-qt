#pragma once

#include <QString>

namespace MacIntegration
{
    // The Home Assistant token lives in the login keychain, never in the preferences
    QString readToken();
    bool writeToken(const QString& token);

    // Opens the system setting that chooses which app the controller's Home button launches.
    // Returns an error message, or an empty string on success.
    QString openHomeButtonSettings();
}
