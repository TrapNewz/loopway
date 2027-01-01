/* SPDX-License-Identifier: MIT
 *
 * Copyright (C) 2018-2023 Jason A. Donenfeld <Jason@zx2c4.com>. All Rights Reserved.
 * Changed for Loopway in 2026, see Vendor/WireGuardKit/CHANGES.md.
 */

// The bridge between Swift and wireguard-go.
package main

// #include <stdint.h>
// #include <stdlib.h>
// #include <sys/types.h>
// static void callLogger(void *func, void *ctx, int level, const char *msg)
// {
// 	((void(*)(void *, int, const char *))func)(ctx, level, msg);
// }
import "C"

import (
	"fmt"
	"os"
	"runtime/debug"
	"sync"
	"unsafe"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
)

// iOS ends a packet tunnel at about 50 MB, everything counted. Go tidies up more often
// when it gets close to this.
const memoryLimit = 24 << 20

var (
	loggerLock sync.RWMutex
	loggerFunc unsafe.Pointer
	loggerCtx  unsafe.Pointer
)

type cLogger int

func (l cLogger) Printf(format string, args ...any) {
	loggerLock.RLock()
	defer loggerLock.RUnlock()
	if loggerFunc == nil {
		return
	}
	message := C.CString(fmt.Sprintf(format, args...))
	defer C.free(unsafe.Pointer(message))
	C.callLogger(loggerFunc, loggerCtx, C.int(l), message)
}

var logger = &device.Logger{Verbosef: cLogger(0).Printf, Errorf: cLogger(1).Printf}

var (
	tunnelsLock sync.Mutex
	tunnels     = make(map[int32]tunnel)
	nextHandle  int32
)

func keep(t tunnel) int32 {
	tunnelsLock.Lock()
	defer tunnelsLock.Unlock()
	nextHandle++
	tunnels[nextHandle] = t
	return nextHandle
}

func find(handle int32) (tunnel, bool) {
	tunnelsLock.Lock()
	defer tunnelsLock.Unlock()
	t, ok := tunnels[handle]
	return t, ok
}

func init() { debug.SetMemoryLimit(memoryLimit) }

//export wgSetLogger
func wgSetLogger(context, loggerFn uintptr) {
	loggerLock.Lock()
	defer loggerLock.Unlock()
	loggerCtx = *(*unsafe.Pointer)(unsafe.Pointer(&context))
	loggerFunc = *(*unsafe.Pointer)(unsafe.Pointer(&loggerFn))
}

// open makes a device out of a copy of the descriptor iOS gave us. Closing the device
// leaves the original alone.
func open(tunFd int32) (tun.Device, error) {
	copied, err := unix.Dup(int(tunFd))
	if err != nil {
		return nil, fmt.Errorf("unable to dup tun fd: %w", err)
	}
	if err = unix.SetNonblock(copied, true); err != nil {
		unix.Close(copied)
		return nil, fmt.Errorf("unable to set tun fd as non blocking: %w", err)
	}
	// Closes the file by itself when it fails.
	opened, err := tun.CreateTUNFromFile(os.NewFile(uintptr(copied), "/dev/tun"), 0)
	if err != nil {
		return nil, fmt.Errorf("unable to create new tun device from fd: %w", err)
	}
	return opened, nil
}

//export wgTurnOn
func wgTurnOn(settings *C.char, tunFd, loopbackOn int32) int32 {
	opened, err := open(tunFd)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	t, err := start(opened, C.GoString(settings), loopbackOn != 0, logger)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	return keep(t)
}

// wgAloneOn runs without a VPN server: the loopback, the phone's own DNS, or both. Without `lookups`
// DNS stays as it is.
//
//export wgAloneOn
func wgAloneOn(tunFd, loopbackOn int32, lookups *C.char) int32 {
	opened, err := open(tunFd)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	t, err := alone(opened, loopbackOn != 0, C.GoString(lookups), logger)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	return keep(t)
}

// wgCarryOn leaves the VPN to whoever has the other end of `socket`, see `carry`.
//
//export wgCarryOn
func wgCarryOn(tunFd, loopbackOn, socket int32) int32 {
	opened, err := open(tunFd)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	t, err := carry(opened, loopbackOn != 0, int(socket), logger)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	return keep(t)
}

// wgSetLookups changes who answers in a tunnel of wgAloneOn that has a DNS. The connection stays.
//
//export wgSetLookups
func wgSetLookups(handle int32, lookups *C.char) int32 {
	t, ok := find(handle)
	if !ok || t.names == nil {
		return -1
	}
	if err := t.ask(C.GoString(lookups)); err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	return 0
}

//export wgSetLoopback
func wgSetLoopback(handle, on int32) {
	if t, ok := find(handle); ok {
		t.loop.SetOn(on != 0)
	}
}

//export wgTurnOff
func wgTurnOff(handle int32) {
	tunnelsLock.Lock()
	t, ok := tunnels[handle]
	delete(tunnels, handle)
	tunnelsLock.Unlock()
	if ok {
		t.close()
	}
}

//export wgSetConfig
func wgSetConfig(handle int32, settings *C.char) int64 {
	t, ok := find(handle)
	if !ok || t.wireguard == nil {
		return 0
	}
	if err := t.set(C.GoString(settings)); err != nil {
		logger.Errorf("Unable to set IPC settings: %v", err)
		if ipcErr, ok := err.(*device.IPCError); ok {
			return ipcErr.ErrorCode()
		}
		return -1
	}
	return 0
}

// wgGetStats fills in: bytes received, bytes sent, time of the last handshake in
// seconds since 1970, packets turned around by the loopback. -1 when it has ended by itself.
// There is no way to read the whole configuration, because it holds the private key.
//
//export wgGetStats
func wgGetStats(handle int32, out *C.int64_t) int32 {
	t, ok := find(handle)
	if !ok {
		return -1
	}
	values, ok := t.statistics()
	if !ok {
		return -1
	}
	for place, value := range values {
		unsafe.Slice(out, len(values))[place] = C.int64_t(value)
	}
	return 0
}

//export wgBumpSockets
func wgBumpSockets(handle int32) {
	t, ok := find(handle)
	switch {
	case !ok:
	case t.wireguard != nil:
		go t.newSockets(logger)
	case t.names != nil:
		t.names.Refresh()
	}
}

//export wgDisableSomeRoamingForBrokenMobileSemantics
func wgDisableSomeRoamingForBrokenMobileSemantics(handle int32) {
	if t, ok := find(handle); ok && t.wireguard != nil {
		t.wireguard.DisableSomeRoamingForBrokenMobileSemantics()
	}
}

func main() {}
