/* SPDX-License-Identifier: MIT
 *
 * Copyright (C) 2018-2023 WireGuard LLC. All Rights Reserved.
 * Changed for Loopway in 2026, see CHANGES.md.
 */

#ifndef WIREGUARD_H
#define WIREGUARD_H

#include <sys/types.h>
#include <stdint.h>
#include <stdbool.h>

typedef void(*logger_fn_t)(void *context, int level, const char *msg);
extern void wgSetLogger(void *context, logger_fn_t logger_fn);
extern int32_t wgTurnOn(const char *settings, int32_t tun_fd, int32_t loopback_on);
/* Without a VPN server. `lookups` is NULL when DNS stays as it is. */
extern int32_t wgAloneOn(int32_t tun_fd, int32_t loopback_on, const char *lookups);
/* The VPN is done by whoever has the other end of `socket`, which stays open. */
extern int32_t wgCarryOn(int32_t tun_fd, int32_t loopback_on, int32_t socket);
extern int32_t wgSetLookups(int32_t handle, const char *lookups);
extern void wgSetLoopback(int32_t handle, int32_t on);
extern void wgTurnOff(int32_t handle);
extern int64_t wgSetConfig(int32_t handle, const char *settings);
/* out: bytes received, bytes sent, last handshake (seconds since 1970), packets turned around */
extern int32_t wgGetStats(int32_t handle, int64_t *out);
extern void wgBumpSockets(int32_t handle);
extern void wgDisableSomeRoamingForBrokenMobileSemantics(int32_t handle);

#endif
