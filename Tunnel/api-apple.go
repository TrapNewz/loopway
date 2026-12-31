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
	"bufio"
	"fmt"
	"os"
	"runtime/debug"
	"strconv"
	"strings"
	"sync"
	"time"
	"unsafe"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"

	"github.com/TrapNewz/loopway/tunnel/loopback"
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

// A tunnel is WireGuard with the loopback in front, or the loopback alone.
type tunnel struct {
	wireguard *device.Device
	loop      *loopback.Device
	pump      *loopback.Pump
	// Held while WireGuard gets a new configuration or new sockets. Both at the same time
	// can wait for each other forever inside wireguard-go.
	changing *sync.Mutex
}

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
	// Everything iOS sends into the tunnel passes the loopback before WireGuard.
	loop := loopback.Wrap(opened, loopbackOn != 0)
	dev := device.NewDevice(loop, conn.NewStdNetBind(), logger)
	if err = dev.IpcSet(C.GoString(settings)); err != nil {
		logger.Errorf("Unable to set IPC settings: %v", err)
		dev.Close()
		return -1
	}
	if err = dev.Up(); err != nil {
		logger.Errorf("Unable to start: %v", err)
		dev.Close()
		return -1
	}
	logger.Verbosef("Device started")
	return keep(tunnel{wireguard: dev, loop: loop, changing: new(sync.Mutex)})
}

// wgLoopbackOn runs the loopback without any VPN.
//
//export wgLoopbackOn
func wgLoopbackOn(tunFd int32) int32 {
	opened, err := open(tunFd)
	if err != nil {
		logger.Errorf("%v", err)
		return -1
	}
	pump := loopback.Start(opened, func(err error) { logger.Errorf("The loopback stopped: %v", err) })
	logger.Verbosef("Loopback started")
	return keep(tunnel{loop: pump.Device, pump: pump})
}

//export wgSetLoopback
func wgSetLoopback(handle, on int32) {
	if t, ok := find(handle); ok && t.pump == nil {
		t.loop.SetOn(on != 0)
	}
}

//export wgTurnOff
func wgTurnOff(handle int32) {
	tunnelsLock.Lock()
	t, ok := tunnels[handle]
	delete(tunnels, handle)
	tunnelsLock.Unlock()
	switch {
	case !ok:
	case t.pump != nil:
		t.pump.Close()
	default:
		t.wireguard.Close()
	}
}

//export wgSetConfig
func wgSetConfig(handle int32, settings *C.char) int64 {
	t, ok := find(handle)
	if !ok || t.wireguard == nil {
		return 0
	}
	t.changing.Lock()
	err := t.wireguard.IpcSet(C.GoString(settings))
	t.changing.Unlock()
	if err != nil {
		logger.Errorf("Unable to set IPC settings: %v", err)
		if ipcErr, ok := err.(*device.IPCError); ok {
			return ipcErr.ErrorCode()
		}
		return -1
	}
	return 0
}

// wgGetStats fills in: bytes received, bytes sent, time of the last handshake in
// seconds since 1970, packets turned around by the loopback. There is no way to read the
// whole configuration, because it holds the private key.
//
//export wgGetStats
func wgGetStats(handle int32, out *C.int64_t) int32 {
	t, ok := find(handle)
	if !ok {
		return -1
	}
	values := unsafe.Slice(out, 4)
	clear(values)
	turned, _, _ := t.loop.Counts()
	values[3] = C.int64_t(turned)
	if t.wireguard == nil {
		return 0
	}
	settings, err := t.wireguard.IpcGet()
	if err != nil {
		return -1
	}
	places := map[string]int{"rx_bytes": 0, "tx_bytes": 1, "last_handshake_time_sec": 2}
	for lines := bufio.NewScanner(strings.NewReader(settings)); lines.Scan(); {
		key, value, _ := strings.Cut(lines.Text(), "=")
		if place, ok := places[key]; ok {
			if number, err := strconv.ParseInt(value, 10, 64); err == nil {
				values[place] = C.int64_t(number)
			}
		}
	}
	return 0
}

//export wgBumpSockets
func wgBumpSockets(handle int32) {
	t, ok := find(handle)
	if !ok || t.wireguard == nil {
		return
	}
	go func() {
		for i := range 10 {
			t.changing.Lock()
			err := t.wireguard.BindUpdate()
			if err == nil {
				t.wireguard.SendKeepalivesToPeersWithCurrentKeypair()
			}
			t.changing.Unlock()
			if err == nil {
				return
			}
			logger.Errorf("Unable to update bind, try %d: %v", i+1, err)
			time.Sleep(time.Second / 2)
		}
		logger.Errorf("Gave up trying to update bind; tunnel is likely dysfunctional")
	}()
}

//export wgDisableSomeRoamingForBrokenMobileSemantics
func wgDisableSomeRoamingForBrokenMobileSemantics(handle int32) {
	if t, ok := find(handle); ok && t.wireguard != nil {
		t.wireguard.DisableSomeRoamingForBrokenMobileSemantics()
	}
}

func main() {}
