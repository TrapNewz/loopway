// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

// For an iPhone the library expects iOS's own tunnel: four bytes before each packet, and a socket that
// somebody else closes. Loopway gives it a socket of its own, as on any other system. It would also
// tell the server the identifier that iOS has for this phone, which is nobody's business.
#include <openvpn/common/platform_name.hpp>
#undef OPENVPN_PLATFORM_IPHONE
#define OPENVPN_NETCONF_HWADDR_H
#include <openvpn/addr/ip.hpp>
namespace openvpn {
inline std::string get_hwaddr(const IP::Addr &) { return {}; }
}

// The library is made of headers, and this one file is all of it. See `build.sh`.
#include <client/ovpncli.cpp>

#include "openvpn.h"

#include <atomic>
#include <cstdio>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace {

using namespace openvpn;

class Client final : public ClientAPI::OpenVPNClient {
public:
    explicit Client(const ovpn_callbacks &callbacks) : callbacks(callbacks) {}

    std::atomic<bool> isConnected = false, hasEnded = false, isStopping = false;

    // MARK: What the server wants the tunnel to be like

    bool tun_builder_new() override {
        settings.clear();
        return true;
    }

    bool tun_builder_add_address(const std::string &address, int length, const std::string &, bool, bool) override {
        return add("address", address, length);
    }

    bool tun_builder_reroute_gw(bool four, bool six, unsigned int) override {
        if (four) { settings += "internet=4\n"; }
        if (six) { settings += "internet=6\n"; }
        return true;
    }

    bool tun_builder_add_route(const std::string &address, int length, int, bool) override { return add("route", address, length); }
    bool tun_builder_exclude_route(const std::string &address, int length, int, bool) override { return add("exclude", address, length); }

    bool tun_builder_set_dns_options(const DnsOptions &dns) override {
        for (const auto &[place, server] : dns.servers) {
            for (const auto &one : server.addresses) { settings += "dns=" + one.address + "\n"; }
        }
        return true;
    }

    bool tun_builder_set_mtu(int mtu) override {
        settings += "mtu=" + std::to_string(mtu) + "\n";
        return true;
    }

    // What the phone can't do, or what stays as it was chosen in the app.
    bool tun_builder_set_layer(int layer) override { return layer == 3; }
    bool tun_builder_set_remote_address(const std::string &, bool) override { return true; }
    bool tun_builder_set_route_metric_default(int) override { return true; }
    bool tun_builder_set_session_name(const std::string &) override { return true; }
    bool tun_builder_add_proxy_bypass(const std::string &) override { return true; }
    bool tun_builder_set_proxy_auto_config_url(const std::string &) override { return true; }
    bool tun_builder_set_proxy_http(const std::string &, int) override { return true; }
    bool tun_builder_set_proxy_https(const std::string &, int) override { return true; }
    bool tun_builder_add_wins_server(const std::string &) override { return true; }
    bool tun_builder_set_allow_family(int, bool) override { return true; }
    bool tun_builder_set_allow_local_dns(bool) override { return true; }

    int tun_builder_establish() override { return callbacks.open(callbacks.context, settings.c_str()); }
    // The same tunnel goes on after a reconnect if the server wants the same as before.
    bool tun_builder_persist() override { return true; }

    // MARK: What happens

    void event(const ClientAPI::Event &event) override {
        if (event.name == "CONNECTED") {
            isConnected = true;
        } else if (event.error || event.name == "RECONNECTING" || event.name == "DISCONNECTED" || event.name == "PAUSE") {
            isConnected = false;
        }
        // Until now it was still making itself ready, and would have forgotten a pause at once.
        if (event.name != "RESOLVE" && !isReady && state->io_context()) {
            std::lock_guard held(lock);
            isReady = true;
            wake();
        }
        callbacks.event(callbacks.context, event.name.c_str(), event.info.c_str(), event.fatal);
    }

    /// Lets the connection's own thread do it, as soon as it can. The library's functions for that
    /// count who uses the connection, and two threads would count at the same time.
    void ask(void (*what)(ClientConnect &)) {
        std::lock_guard held(lock);
        asked.push_back(what);
        if (isReady) { wake(); }
    }

    void acc_event(const ClientAPI::AppCustomControlMessageEvent &) override {}
    void log(const ClientAPI::LogInfo &line) override { callbacks.log(callbacks.context, line.text.c_str()); }

    // Without this it would end after a while, and nobody would try again.
    bool pause_on_connection_timeout() override { return false; }

    // Keys that stay in other devices. No file that is let in here names one.
    void external_pki_cert_request(ClientAPI::ExternalPKICertRequest &request) override { request.error = true; }
    void external_pki_sign_request(ClientAPI::ExternalPKISignRequest &request) override { request.error = true; }

private:
    void wake() {
        openvpn_io::post(*state->io_context(), [this] {
            // In the order they came. The library's queue doesn't keep that between threads.
            std::vector<void (*)(ClientConnect &)> now;
            {
                std::lock_guard held(lock);
                now.swap(asked);
            }
            for (const auto what : now) { if (state->session) { what(*state->session); } }
        });
    }

    bool add(const char *name, const std::string &address, int length) {
        settings += std::string(name) + "=" + address + "/" + std::to_string(length) + "\n";
        return true;
    }

    const ovpn_callbacks callbacks;
    std::string settings;
    std::mutex lock;
    std::vector<void (*)(ClientConnect &)> asked;
    bool isReady = false;
};

} // namespace

struct ovpn_client {
    explicit ovpn_client(const ovpn_callbacks &callbacks) : client(callbacks) {}
    Client client;
    std::thread thread;
};

static void tell(const std::string &why, char *problem, int size) {
    if (problem && size > 0) { std::snprintf(problem, size_t(size), "%s", why.c_str()); }
}

ovpn_client *ovpn_start(const char *file, const ovpn_secrets *secrets, const ovpn_callbacks *callbacks, char *problem, int size) try {
    auto made = std::make_unique<ovpn_client>(*callbacks);
    ClientAPI::Config config;
    config.content = file;
    config.guiVersion = secrets->app;
    config.privateKeyPassword = secrets->key_password;
    // Files for a shared tunnel over IPv4 alone say nothing about IPv6. Loopway decides that.
    config.allowUnusedAddrFamilies = "yes";
    config.tunPersist = true;
    // Old servers still press packets together, which can give away what is in them. So only
    // what comes from there may be pressed.
    config.compressionMode = "asym";
    config.enableNonPreferredDCAlgorithms = true;
    config.echo = config.info = false;
    auto about = made->client.eval_config(config);
    if (!about.error && about.externalPki) {
        // Something is missing. With a login alone that's fine, half a pair isn't.
        if (config.content.find("<cert>") != std::string::npos || config.content.find("<key>") != std::string::npos) {
            tell("the file has a certificate without its key, or the other way round", problem, size);
            return nullptr;
        }
        config.disableClientCert = true;
        about = made->client.eval_config(config);
    }
    if (about.error) {
        tell(about.message, problem, size);
        return nullptr;
    }
    if (secrets->user[0] != 0 || secrets->password[0] != 0) {
        ClientAPI::ProvideCreds login;
        login.username = secrets->user;
        login.password = secrets->password;
        const auto status = made->client.provide_creds(login);
        if (status.error) {
            tell(status.message, problem, size);
            return nullptr;
        }
    }
    made->thread = std::thread([client = &made->client] {
        try {
            const auto status = client->connect();
            if (status.error && !client->isStopping) { client->event({true, true, status.status.empty() ? "ENDED" : status.status, status.message}); }
        } catch (const std::exception &error) { client->event({true, true, "ENDED", error.what()}); }
        client->isConnected = false;
        client->hasEnded = true;
    });
    return made.release();
} catch (const std::exception &error) {
    tell(error.what(), problem, size);
    return nullptr;
}

void ovpn_stop(ovpn_client *made) {
    if (!made) { return; }
    made->client.isStopping = true;
    // A stop that comes before the thread has begun would be lost.
    while (!made->client.hasEnded) {
        made->client.stop();
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
    }
    made->thread.join();
    delete made;
}

void ovpn_pause(ovpn_client *made) { made->client.ask([](ClientConnect &session) { session.pause("no network"); }); }
void ovpn_resume(ovpn_client *made) { made->client.ask([](ClientConnect &session) { session.resume(); }); }
void ovpn_reconnect(ovpn_client *made) { made->client.ask([](ClientConnect &session) { session.reconnect(0); }); }

int ovpn_stats(ovpn_client *made, int64_t values[3]) {
    values[0] = values[1] = values[2] = 0;
    if (made->client.hasEnded) { return 0; }
    const auto stats = made->client.tun_stats();
    values[0] = stats.bytesIn;
    values[1] = stats.bytesOut;
    values[2] = made->client.isConnected;
    return 1;
}
