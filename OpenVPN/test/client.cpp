// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

// Connects with a file, pings through the tunnel and says what it saw. `test.sh` uses it.
//   client <file> <user> <password> <address inside> <what to do>
#include "openvpn.h"

#include <arpa/inet.h>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <mutex>
#include <poll.h>
#include <sstream>
#include <string>
#include <sys/socket.h>
#include <thread>
#include <unistd.h>

using namespace std::chrono_literals;

struct World {
    int ours = -1, theirs = -1;
    std::atomic<int> connected = 0, opened = 0, fatal = 0;
    std::mutex lock;
    std::string settings, last;
};

static uint16_t sum(const uint8_t *data, size_t size, uint32_t start = 0) {
    for (size_t i = 0; i + 1 < size; i += 2) { start += uint32_t(data[i]) << 8 | data[i + 1]; }
    if (size & 1) { start += uint32_t(data[size - 1]) << 8; }
    while (start >> 16) { start = (start & 0xFFFF) + (start >> 16); }
    return uint16_t(~start);
}

// A ping with `size` bytes in it, and whether the answer comes back whole.
static bool ping(World &world, const std::string &to, int size = 56) {
    std::string own;
    const bool six = to.find(':') != std::string::npos;
    {
        std::lock_guard held(world.lock);
        std::istringstream lines(world.settings);
        for (std::string line; std::getline(lines, line);) {
            if (line.starts_with("address=") && (line.find(':') != std::string::npos) == six) { own = line.substr(8, line.find('/') - 8); }
        }
    }
    if (own.empty()) { return false; }
    const int head = six ? 40 : 20;
    std::string packet(size_t(head + 8 + size), 'x');
    auto *bytes = reinterpret_cast<uint8_t *>(packet.data());
    std::memset(bytes, 0, size_t(head + 8));
    auto *echo = bytes + head;
    echo[0] = six ? 128 : 8;
    static uint16_t number = 0;
    const uint16_t mine = htons(++number);
    std::memcpy(echo + 6, &mine, 2);
    const uint16_t length = uint16_t(8 + size);
    if (six) {
        bytes[0] = 0x60; bytes[4] = uint8_t(length >> 8); bytes[5] = uint8_t(length); bytes[6] = 58; bytes[7] = 64;
        inet_pton(AF_INET6, own.c_str(), bytes + 8);
        inet_pton(AF_INET6, to.c_str(), bytes + 24);
        uint32_t start = length + 58u;
        for (int i = 8; i < 40; i += 2) { start += uint32_t(bytes[i]) << 8 | bytes[i + 1]; }
        const uint16_t check = htons(sum(echo, length, start));
        std::memcpy(echo + 2, &check, 2);
    } else {
        bytes[0] = 0x45; bytes[2] = uint8_t((head + length) >> 8); bytes[3] = uint8_t(head + length); bytes[8] = 64; bytes[9] = 1;
        inet_pton(AF_INET, own.c_str(), bytes + 12);
        inet_pton(AF_INET, to.c_str(), bytes + 16);
        uint16_t check = htons(sum(bytes, 20));
        std::memcpy(bytes + 10, &check, 2);
        check = htons(sum(echo, length));
        std::memcpy(echo + 2, &check, 2);
    }
    for (int tries = 0; tries < 5; ++tries) {
        if (write(world.ours, packet.data(), packet.size()) < 0) { std::this_thread::sleep_for(50ms); continue; }
        const auto end = std::chrono::steady_clock::now() + 1s;
        while (std::chrono::steady_clock::now() < end) {
            pollfd one{world.ours, POLLIN, 0};
            if (poll(&one, 1, 100) <= 0) { continue; }
            uint8_t answer[4096];
            const auto got = read(world.ours, answer, sizeof answer);
            if (got == ssize_t(packet.size()) && answer[head] == (six ? 129 : 0) && std::memcmp(answer + head + 4, echo + 4, size_t(4 + size)) == 0) { return true; }
        }
    }
    return false;
}

static bool wait(const std::atomic<int> &what, int wanted, std::chrono::seconds time = 15s) {
    const auto end = std::chrono::steady_clock::now() + time;
    while (what < wanted && std::chrono::steady_clock::now() < end) { std::this_thread::sleep_for(10ms); }
    return what >= wanted;
}

int main(int count, char **words) {
    if (count < 6) { return 2; }
    std::ifstream stream(words[1]);
    const std::string file((std::istreambuf_iterator<char>(stream)), {}), inside = words[4], story = words[5];
    World world;
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_DGRAM, 0, pair) != 0) { return 2; }
    world.ours = pair[0];
    world.theirs = pair[1];
    const ovpn_callbacks callbacks{
        &world,
        [](void *context, const char *settings) {
            auto &world = *static_cast<World *>(context);
            std::lock_guard held(world.lock);
            world.settings = settings;
            ++world.opened;
            return dup(world.theirs);
        },
        [](void *context, const char *name, const char *info, int is_fatal) {
            auto &world = *static_cast<World *>(context);
            std::fprintf(stderr, "event %s %s%s\n", name, info, is_fatal ? " (fatal)" : "");
            if (is_fatal) {
                std::lock_guard held(world.lock);
                world.last = name;
                ++world.fatal;
            }
            if (!std::strcmp(name, "CONNECTED")) { ++world.connected; }
        },
        [](void *, const char *text) { std::fprintf(stderr, "log %s\n", text); },
    };
    const ovpn_secrets secrets{words[2], words[3], "", "Loopway 0"};
    char problem[500] = "";
    const auto start = [&] { return ovpn_start(file.c_str(), &secrets, &callbacks, problem, sizeof problem); };
    const auto fail = [&](const char *why) {
        std::printf("FAILED: %s (%s)\n", why, problem);
        std::fflush(stdout);
        _exit(1);
    };

    if (story == "refused") {
        if (start()) { fail("it was taken"); }
        std::printf("refused: %s\n", problem);
        return 0;
    }
    if (story == "quick") {
        // Stopped at every moment of the start.
        for (int i = 0; i < 60; ++i) {
            auto *client = start();
            if (!client) { fail("it was refused"); }
            std::this_thread::sleep_for(std::chrono::milliseconds(i * 7));
            ovpn_stop(client);
        }
        std::printf("fine, %d of 60 were connected\n", world.connected.load());
        return 0;
    }
    if (story == "offline") {
        // The phone has no network when the VPN starts.
        for (int i = 0; i < 20; ++i) {
            auto *client = start();
            if (!client) { fail("it was refused"); }
            ovpn_pause(client);
            // Sometimes there is one right away, which mustn't come before the pause.
            if (i % 2) { std::this_thread::sleep_for(700ms); }
            if (world.connected != i) { fail("it connected without a network"); }
            ovpn_resume(client);
            if (!wait(world.connected, i + 1)) { fail("it didn't connect with one"); }
            ovpn_stop(client);
        }
        std::printf("fine\n");
        return 0;
    }
    auto *client = start();
    if (!client) { fail("it was refused"); }
    if (story == "fatal") {
        if (!wait(world.fatal, 1)) { fail("it didn't end"); }
        std::this_thread::sleep_for(100ms);
        int64_t values[3];
        if (ovpn_stats(client, values) != 0) { fail("it still says that it runs"); }
        ovpn_stop(client);
        std::printf("ended: %s\n", world.last.c_str());
        return 0;
    }
    if (!wait(world.connected, 1, 25s)) { fail("it didn't connect"); }
    if (!ping(world, inside)) { fail("no answer"); }
    // As large as the tunnel lets them be.
    if (!ping(world, inside, inside.find(':') != std::string::npos ? 1232 : 1252)) { fail("no answer to a large one"); }
    int64_t values[3];
    // They are counted a moment after the packet.
    std::this_thread::sleep_for(100ms);
    if (ovpn_stats(client, values) != 1 || values[0] < 1252 || values[1] < 1252 || values[2] != 1) { fail("wrong numbers"); }
    if (story == "pause") {
        for (int i = 2; i < 5; ++i) {
            ovpn_pause(client);
            std::this_thread::sleep_for(300ms);
            if (ovpn_stats(client, values) != 1 || values[2] != 0) { fail("it says that it is connected without a network"); }
            ovpn_resume(client);
            if (!wait(world.connected, i, 20s)) { fail("it didn't come back"); }
            if (!ping(world, inside)) { fail("no answer after the pause"); }
        }
    } else if (story == "reconnect") {
        for (int i = 2; i < 5; ++i) {
            ovpn_reconnect(client);
            if (!wait(world.connected, i, 20s)) { fail("it didn't come back"); }
            if (!ping(world, inside)) { fail("no answer after it"); }
        }
    } else if (story == "many") {
        for (int i = 0; i < 2000; ++i) { if (!ping(world, inside, i % 1200)) { fail("one got lost"); } }
    }
    ovpn_stop(client);
    std::lock_guard held(world.lock);
    std::printf("fine, opened %d times\n%s", world.opened.load(), world.settings.c_str());
}
