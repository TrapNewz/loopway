// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

#ifndef LOOPWAY_OPENVPN_H
#define LOOPWAY_OPENVPN_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One connection to one OpenVPN server. Every function can be called from any thread.
typedef struct ovpn_client ovpn_client;

/// All of them are called from the thread of the connection, never after `ovpn_stop` has returned.
typedef struct {
    void *context;
    /// The server has said what the tunnel should be like, a line for each thing:
    /// `address=10.8.0.2/24`, `route=…`, `exclude=…`, `internet=4`, `internet=6`, `dns=…`, `mtu=…`.
    /// Answers the socket where packets come from and go to, which is closed by the connection,
    /// or -1 if that can't be done.
    int (*open)(void *context, const char *settings);
    /// `CONNECTED`, `RECONNECTING`, `AUTH_FAILED` and the like, as the library calls them.
    void (*event)(void *context, const char *name, const char *info, int is_fatal);
    void (*log)(void *context, const char *text);
} ovpn_callbacks;

typedef struct {
    /// Empty if the file wants none.
    const char *user, *password;
    /// For a private key that is locked. Empty if it isn't.
    const char *key_password;
    /// What the server hears about this app.
    const char *app;
} ovpn_secrets;

/// Starts to connect. What the callbacks use has to stay until `ovpn_stop`. Nothing if the file
/// can't be used: then `problem` holds why, with at most `size` bytes.
ovpn_client *ovpn_start(const char *file, const ovpn_secrets *secrets, const ovpn_callbacks *callbacks, char *problem, int size);
/// Waits until everything has ended. Not from one of the callbacks.
void ovpn_stop(ovpn_client *client);

/// The network is gone, or is back. Without one, trying again only costs battery.
void ovpn_pause(ovpn_client *client);
void ovpn_resume(ovpn_client *client);
/// From the beginning with the same server, for example over another network.
void ovpn_reconnect(ovpn_client *client);

/// Bytes that came out of the tunnel, bytes that went into it, and 1 while it is connected. What the
/// connection needs for itself doesn't count. Answers 0 once it has ended by itself.
int ovpn_stats(ovpn_client *client, int64_t values[3]);

#ifdef __cplusplus
}
#endif

#endif
