// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.
// Changed for Loopway in 2026, see CHANGES.md.

import Foundation
import NetworkExtension

#if SWIFT_PACKAGE
import WireGuardKitGo
import WireGuardKitC
#endif

public enum WireGuardAdapterError: Error {
    /// Failure to locate tunnel file descriptor.
    case cannotLocateTunnelFileDescriptor

    /// Failure to perform an operation in such state.
    case invalidState

    /// Failure to resolve endpoints.
    case dnsResolution([DNSResolutionError])

    /// Failure to set network settings.
    case setNetworkSettings(Error)

    /// Failure to start WireGuard backend.
    case startWireGuardBackend(Int32)
}

/// What runs in the tunnel.
public struct TunnelSetup {
    /// Nothing for what works without a server: the loopback, and lookups.
    public var wireGuard: TunnelConfiguration?
    public var isLoopbackOn: Bool
    /// Without WireGuard: whom to ask for names. Nothing if that stays as it is.
    public var lookups: String?
    /// Without WireGuard: where packets go when someone else does the VPN.
    public var socket: Int32?
    public var networkSettings: NEPacketTunnelNetworkSettings
    /// Two setups with the same text have the same network settings. Those are only handed
    /// to iOS again when they changed, because that interrupts everything for a moment.
    public var networkKey: String

    public init(wireGuard: TunnelConfiguration?, isLoopbackOn: Bool, lookups: String? = nil, socket: Int32? = nil, networkSettings: NEPacketTunnelNetworkSettings, networkKey: String) {
        self.wireGuard = wireGuard
        self.isLoopbackOn = isLoopbackOn
        self.lookups = lookups
        self.socket = socket
        self.networkSettings = networkSettings
        self.networkKey = networkKey
    }
}

public struct TunnelStatistics: Sendable {
    public var received: Int64
    public var sent: Int64
    /// Seconds since 1970, 0 for none yet.
    public var handshake: Int64
    public var turnedAround: Int64

    public init(received: Int64, sent: Int64, handshake: Int64, turnedAround: Int64) {
        self.received = received
        self.sent = sent
        self.handshake = handshake
        self.turnedAround = turnedAround
    }
}

/// Enum representing internal state of the `WireGuardAdapter`
private enum State {
    /// The tunnel is stopped
    case stopped

    /// WireGuard is up and running
    case started(_ handle: Int32, _ settingsGenerator: PacketTunnelSettingsGenerator)

    /// The loopback, lookups or both run without WireGuard
    case alone(_ handle: Int32)

    /// WireGuard is shut down because the device is offline. The loopback goes on if it is
    /// switched on, it needs no network.
    case temporaryShutdown(_ settingsGenerator: PacketTunnelSettingsGenerator, _ loopback: Int32?)
}

public class WireGuardAdapter {
    public typealias LogHandler = (WireGuardLogLevel, String) -> Void

    /// Network routes monitor.
    private var networkMonitor: NWPathMonitor?

    /// Packet tunnel provider.
    private weak var packetTunnelProvider: NEPacketTunnelProvider?

    /// Log handler closure.
    private let logHandler: LogHandler

    /// Private queue used to synchronize access to `WireGuardAdapter` members.
    private let workQueue = DispatchQueue(label: "WireGuardAdapterWorkQueue")

    /// Adapter state.
    private var state: State = .stopped

    /// What was asked for last.
    private var setup: TunnelSetup?

    /// When something that had ended by itself was started again.
    private var restarted: ContinuousClock.Instant?

    /// Tunnel device file descriptor.
    private var tunnelFileDescriptor: Int32? {
        var ctlInfo = ctl_info()
        withUnsafeMutablePointer(to: &ctlInfo.ctl_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: $0.pointee)) {
                _ = strcpy($0, "com.apple.net.utun_control")
            }
        }
        for fd: Int32 in 0...1024 {
            var addr = sockaddr_ctl()
            var ret: Int32 = -1
            var len = socklen_t(MemoryLayout.size(ofValue: addr))
            withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    ret = getpeername(fd, $0, &len)
                }
            }
            if ret != 0 || addr.sc_family != AF_SYSTEM {
                continue
            }
            if ctlInfo.ctl_id == 0 {
                ret = ioctl(fd, CTLIOCGINFO, &ctlInfo)
                if ret != 0 {
                    continue
                }
            }
            if addr.sc_id == ctlInfo.ctl_id {
                return fd
            }
        }
        return nil
    }

    /// Returns the tunnel device interface name, or nil on error.
    /// - Returns: String.
    public var interfaceName: String? {
        guard let tunnelFileDescriptor = self.tunnelFileDescriptor else { return nil }

        var buffer = [UInt8](repeating: 0, count: Int(IFNAMSIZ))

        return buffer.withUnsafeMutableBufferPointer { mutableBufferPointer in
            guard let baseAddress = mutableBufferPointer.baseAddress else { return nil }

            var ifnameSize = socklen_t(IFNAMSIZ)
            let result = getsockopt(
                tunnelFileDescriptor,
                2 /* SYSPROTO_CONTROL */,
                2 /* UTUN_OPT_IFNAME */,
                baseAddress,
                &ifnameSize)

            if result == 0 {
                return String(cString: baseAddress)
            } else {
                return nil
            }
        }
    }

    // MARK: - Initialization

    /// Designated initializer.
    /// - Parameter packetTunnelProvider: an instance of `NEPacketTunnelProvider`. Internally stored
    ///   as a weak reference.
    /// - Parameter logHandler: a log handler closure.
    public init(with packetTunnelProvider: NEPacketTunnelProvider, logHandler: @escaping LogHandler) {
        self.packetTunnelProvider = packetTunnelProvider
        self.logHandler = logHandler

        setupLogHandler()
    }

    deinit {
        // Force remove logger to make sure that no further calls to the instance of this class
        // can happen after deallocation.
        wgSetLogger(nil, nil)

        // Cancel network monitor
        networkMonitor?.cancel()

        // Shutdown the tunnel
        turnOff()
    }

    // MARK: - Public methods

    /// What went through the tunnel. The whole configuration can't be read back, because it
    /// holds the private key.
    public func getStatistics(completionHandler: @escaping (TunnelStatistics?) -> Void) {
        workQueue.async {
            let handle: Int32
            switch self.state {
            case .started(let running, _), .alone(let running), .temporaryShutdown(_, .some(let running)): handle = running
            case .stopped:
                self.startAgain()
                completionHandler(nil)
                return
            case .temporaryShutdown(_, .none):
                completionHandler(nil)
                return
            }
            var values = [Int64](repeating: 0, count: 4)
            guard wgGetStats(handle, &values) == 0 else {
                // It has ended by itself, because the interface failed.
                self.startAgain()
                completionHandler(nil)
                return
            }
            completionHandler(TunnelStatistics(received: values[0], sent: values[1], handshake: values[2], turnedAround: values[3]))
        }
    }

    /// Start the tunnel.
    public func start(_ setup: TunnelSetup, completionHandler: @escaping (WireGuardAdapterError?) -> Void) {
        workQueue.async {
            guard case .stopped = self.state else {
                completionHandler(.invalidState)
                return
            }

            do {
                try self.setNetworkSettings(setup.networkSettings)
                self.setup = setup
                try self.turnOn(setup)

                let networkMonitor = NWPathMonitor()
                networkMonitor.pathUpdateHandler = { [weak self] path in
                    self?.didReceivePathUpdate(path: path)
                }
                networkMonitor.start(queue: self.workQueue)
                self.networkMonitor = networkMonitor
                completionHandler(nil)
            } catch {
                self.setup = nil
                completionHandler(Self.adapterError(error))
            }
        }
    }

    /// Stop the tunnel.
    /// - Parameter completionHandler: completion handler.
    public func stop(completionHandler: @escaping (WireGuardAdapterError?) -> Void) {
        workQueue.async {
            if case .stopped = self.state {
                completionHandler(.invalidState)
                return
            }
            self.networkMonitor?.cancel()
            self.networkMonitor = nil
            self.turnOff()
            self.setup = nil
            completionHandler(nil)
        }
    }

    /// Change to another server, or to other settings, while the tunnel stays. The same setup
    /// once more means that the server should be tried again from the beginning.
    public func update(_ setup: TunnelSetup, completionHandler: @escaping (WireGuardAdapterError?) -> Void) {
        workQueue.async {
            guard let before = self.setup else {
                completionHandler(.invalidState)
                return
            }

            // Only DNS, routes or the loopback: the connection to the server stays as it is.
            let isOnlyAround = setup.wireGuard == before.wireGuard
                && (setup.networkKey != before.networkKey || setup.isLoopbackOn != before.isLoopbackOn)

            if !isOnlyAround {
                // Tell the system that the tunnel is going to reconnect using new WireGuard
                // configuration.
                // This will broadcast the `NEVPNStatusDidChange` notification to the GUI process.
                self.packetTunnelProvider?.reasserting = true
            }
            defer {
                if !isOnlyAround { self.packetTunnelProvider?.reasserting = false }
            }

            do {
                if setup.networkKey != before.networkKey {
                    try self.setNetworkSettings(setup.networkSettings)
                }
                self.setup = setup

                switch (self.state, setup.wireGuard) {
                case (.started(let handle, _), .some) where isOnlyAround:
                    wgSetLoopback(handle, setup.isLoopbackOn ? 1 : 0)

                case (.temporaryShutdown(_, let loopback), .some(let configuration)) where self.isOffline:
                    // The server's turn comes with the network. Only the loopback changes now.
                    let settingsGenerator = try self.makeSettingsGenerator(with: configuration)
                    if !setup.isLoopbackOn, let loopback = loopback { wgTurnOff(loopback) }
                    self.state = .temporaryShutdown(settingsGenerator, setup.isLoopbackOn ? loopback ?? self.loopbackWhileOffline() : nil)

                case (.started(let handle, _), .some(let configuration)):
                    let settingsGenerator = try self.makeSettingsGenerator(with: configuration)
                    let (wgConfig, resolutionResults) = settingsGenerator.uapiConfiguration()
                    self.logEndpointResolutionResults(resolutionResults)
                    wgSetLoopback(handle, setup.isLoopbackOn ? 1 : 0)
                    if wgSetConfig(handle, wgConfig) != 0 {
                        // WireGuard has ended by itself. Only a new one helps.
                        self.logHandler(.error, "WireGuard didn't take the new server, starting it again")
                        self.turnOff()
                        try self.turnOn(setup)
                        break
                    }
                    wgDisableSomeRoamingForBrokenMobileSemantics(handle)
                    self.state = .started(handle, settingsGenerator)

                case (.alone(let handle), .none) where (setup.lookups == nil) == (before.lookups == nil) && setup.socket == before.socket:
                    wgSetLoopback(handle, setup.isLoopbackOn ? 1 : 0)
                    if let lookups = setup.lookups, lookups != before.lookups, wgSetLookups(handle, lookups) != 0 {
                        self.turnOff()
                        try self.turnOn(setup)
                    }

                default:
                    // From VPN to something without it or back, while offline, or after a failure:
                    // begin again.
                    self.turnOff()
                    try self.turnOn(setup)
                }

                completionHandler(nil)
            } catch {
                completionHandler(Self.adapterError(error))
            }
        }
    }

    // MARK: - Private methods

    /// Setup WireGuard log handler.
    private func setupLogHandler() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        wgSetLogger(context) { context, logLevel, message in
            guard let context = context, let message = message else { return }

            let unretainedSelf = Unmanaged<WireGuardAdapter>.fromOpaque(context)
                .takeUnretainedValue()

            let swiftString = String(cString: message).trimmingCharacters(in: .newlines)
            let tunnelLogLevel = WireGuardLogLevel(rawValue: logLevel) ?? .verbose

            unretainedSelf.logHandler(tunnelLogLevel, swiftString)
        }
    }

    /// Set network tunnel configuration.
    /// This method ensures that the call to `setTunnelNetworkSettings` does not time out, as in
    /// certain scenarios the completion handler given to it may not be invoked by the system.
    ///
    /// - Parameters:
    ///   - networkSettings: an instance of type `NEPacketTunnelNetworkSettings`.
    /// - Throws: an error of type `WireGuardAdapterError`.
    /// - Returns: `PacketTunnelSettingsGenerator`.
    private func setNetworkSettings(_ networkSettings: NEPacketTunnelNetworkSettings) throws {
        var systemError: Error?
        let isDone = DispatchSemaphore(value: 0)

        self.packetTunnelProvider?.setTunnelNetworkSettings(networkSettings) { error in
            systemError = error
            isDone.signal()
        }

        // Packet tunnel's `setTunnelNetworkSettings` times out in certain
        // scenarios & never calls the given callback.
        if isDone.wait(timeout: .now() + 5) == .success {
            if let systemError = systemError {
                throw WireGuardAdapterError.setNetworkSettings(systemError)
            }
        } else {
            self.logHandler(.error, "setTunnelNetworkSettings timed out after 5 seconds; proceeding anyway")
        }
    }

    private static func adapterError(_ error: Error) -> WireGuardAdapterError {
        return error as? WireGuardAdapterError ?? .setNetworkSettings(error)
    }

    private var isOffline: Bool {
        return self.networkMonitor.map { !$0.currentPath.status.isSatisfiable } ?? false
    }

    private func loopbackWhileOffline() -> Int32? {
        do { return try self.startAlone(isLoopbackOn: true, lookups: nil) } catch {
            self.logHandler(.error, "The loopback didn't start while offline: \(error)")
            return nil
        }
    }

    /// For what ended by itself. At most every 10 seconds, in case it ends again at once.
    private func startAgain() {
        guard let setup = self.setup else { return }
        let now = ContinuousClock.now
        if let restarted = self.restarted, now - restarted < .seconds(10) { return }
        self.restarted = now
        self.logHandler(.error, "The tunnel ended by itself, starting it again")
        if case .temporaryShutdown(let settingsGenerator, let loopback) = self.state {
            if let loopback = loopback { wgTurnOff(loopback) }
            self.state = .temporaryShutdown(settingsGenerator, setup.isLoopbackOn ? self.loopbackWhileOffline() : nil)
            return
        }
        self.turnOff()
        do { try self.turnOn(setup) } catch {
            self.logHandler(.error, "Failed to restart: \(error)")
        }
    }

    /// Starts what the setup asks for. The network settings have to be set already.
    private func turnOn(_ setup: TunnelSetup) throws {
        guard let configuration = setup.wireGuard else {
            self.state = .alone(try self.startAlone(isLoopbackOn: setup.isLoopbackOn, lookups: setup.lookups, socket: setup.socket))
            return
        }
        let settingsGenerator = try self.makeSettingsGenerator(with: configuration)
        let (wgConfig, resolutionResults) = settingsGenerator.uapiConfiguration()
        self.logEndpointResolutionResults(resolutionResults)
        self.state = .started(
            try self.startWireGuardBackend(wgConfig: wgConfig, isLoopbackOn: setup.isLoopbackOn),
            settingsGenerator
        )
    }

    private func turnOff() {
        switch self.state {
        case .started(let handle, _), .alone(let handle), .temporaryShutdown(_, .some(let handle)):
            wgTurnOff(handle)
        case .temporaryShutdown(_, .none), .stopped:
            break
        }
        self.state = .stopped
    }

    private func startAlone(isLoopbackOn: Bool, lookups: String?, socket: Int32? = nil) throws -> Int32 {
        guard let tunnelFileDescriptor = self.tunnelFileDescriptor else {
            throw WireGuardAdapterError.cannotLocateTunnelFileDescriptor
        }
        let handle = socket.map { wgCarryOn(tunnelFileDescriptor, isLoopbackOn ? 1 : 0, $0) }
            ?? wgAloneOn(tunnelFileDescriptor, isLoopbackOn ? 1 : 0, lookups)
        if handle < 0 {
            throw WireGuardAdapterError.startWireGuardBackend(handle)
        }
        return handle
    }

    /// Resolve peers of the given tunnel configuration.
    /// - Parameter tunnelConfiguration: tunnel configuration.
    /// - Throws: an error of type `WireGuardAdapterError`.
    /// - Returns: The list of resolved endpoints.
    private func resolvePeers(for tunnelConfiguration: TunnelConfiguration) throws -> [Endpoint?] {
        let endpoints = tunnelConfiguration.peers.map { $0.endpoint }
        let resolutionResults = DNSResolver.resolveSync(endpoints: endpoints)
        let resolutionErrors = resolutionResults.compactMap { result -> DNSResolutionError? in
            if case .failure(let error) = result {
                return error
            } else {
                return nil
            }
        }
        assert(endpoints.count == resolutionResults.count)
        guard resolutionErrors.isEmpty else {
            throw WireGuardAdapterError.dnsResolution(resolutionErrors)
        }

        let resolvedEndpoints = resolutionResults.map { result -> Endpoint? in
            // swiftlint:disable:next force_try
            return try! result?.get()
        }

        return resolvedEndpoints
    }

    /// Start WireGuard backend.
    /// - Parameter wgConfig: WireGuard configuration
    /// - Throws: an error of type `WireGuardAdapterError`
    /// - Returns: tunnel handle
    private func startWireGuardBackend(wgConfig: String, isLoopbackOn: Bool) throws -> Int32 {
        guard let tunnelFileDescriptor = self.tunnelFileDescriptor else {
            throw WireGuardAdapterError.cannotLocateTunnelFileDescriptor
        }

        let handle = wgTurnOn(wgConfig, tunnelFileDescriptor, isLoopbackOn ? 1 : 0)
        if handle < 0 {
            throw WireGuardAdapterError.startWireGuardBackend(handle)
        }
        wgDisableSomeRoamingForBrokenMobileSemantics(handle)
        return handle
    }

    /// Resolves the hostnames in the given tunnel configuration and return settings generator.
    /// - Parameter tunnelConfiguration: an instance of type `TunnelConfiguration`.
    /// - Throws: an error of type `WireGuardAdapterError`.
    /// - Returns: an instance of type `PacketTunnelSettingsGenerator`.
    private func makeSettingsGenerator(with tunnelConfiguration: TunnelConfiguration) throws -> PacketTunnelSettingsGenerator {
        return PacketTunnelSettingsGenerator(
            tunnelConfiguration: tunnelConfiguration,
            resolvedEndpoints: try self.resolvePeers(for: tunnelConfiguration)
        )
    }

    /// Log DNS resolution results.
    /// - Parameter resolutionErrors: an array of type `[DNSResolutionError]`.
    private func logEndpointResolutionResults(_ resolutionResults: [EndpointResolutionResult?]) {
        for case .some(let result) in resolutionResults {
            switch result {
            case .success((let sourceEndpoint, let resolvedEndpoint)):
                // Without the addresses: the server may stand at the user's home.
                if sourceEndpoint.host != resolvedEndpoint.host {
                    self.logHandler(.verbose, "DNS64: this network needs another address for the server")
                }
            case .failure(let resolutionError):
                self.logHandler(.error, "DNS64: the server's address couldn't be translated: \(resolutionError.errorDescription ?? "(nil)")")
            }
        }
    }

    /// Helper method used by network path monitor.
    /// - Parameter path: new network path
    private func didReceivePathUpdate(path: Network.NWPath) {
        self.logHandler(.verbose, "Network change detected with \(path.status) route and interface order \(path.availableInterfaces)")

        switch self.state {
        case .started(let handle, let settingsGenerator):
            if path.status.isSatisfiable {
                // Also after our own new DNS or routes, which iOS reports the same way. New
                // sockets cost next to nothing, because the port and the keys stay. Missing a
                // real change would cost the connection.
                let (wgConfig, resolutionResults) = settingsGenerator.endpointUapiConfiguration()
                self.logEndpointResolutionResults(resolutionResults)

                wgSetConfig(handle, wgConfig)
                wgDisableSomeRoamingForBrokenMobileSemantics(handle)
                wgBumpSockets(handle)
            } else {
                self.logHandler(.verbose, "Connectivity offline, pausing WireGuard.")

                wgTurnOff(handle)
                let loopback = self.setup?.isLoopbackOn == true ? self.loopbackWhileOffline() : nil
                self.state = .temporaryShutdown(settingsGenerator, loopback)
            }

        case .temporaryShutdown(let settingsGenerator, _):
            guard path.status.isSatisfiable, let setup = self.setup else { return }

            self.logHandler(.verbose, "Connectivity online, resuming WireGuard.")

            do {
                self.turnOff()
                // Stays like this if something below fails, so that the next change of the
                // network tries again.
                self.state = .temporaryShutdown(settingsGenerator, nil)
                try self.setNetworkSettings(setup.networkSettings)
                try self.turnOn(setup)
            } catch {
                self.logHandler(.error, "Failed to restart: \(error)")
            }

        case .alone(let handle):
            // The loopback needs no network. Whoever answers lookups is asked again from the new one.
            if self.setup?.lookups != nil, path.status.isSatisfiable { wgBumpSockets(handle) }

        case .stopped:
            break
        }
    }
}

/// A enum describing WireGuard log levels defined in `api-apple.go`.
public enum WireGuardLogLevel: Int32 {
    case verbose = 0
    case error = 1
}

private extension Network.NWPath.Status {
    /// Returns `true` if the path is potentially satisfiable.
    var isSatisfiable: Bool {
        switch self {
        case .requiresConnection, .satisfied:
            return true
        case .unsatisfied:
            return false
        @unknown default:
            return true
        }
    }
}
