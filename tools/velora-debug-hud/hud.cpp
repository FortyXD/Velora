#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprutils/os/FileDescriptor.hpp>
#include <json/json.h>
#include <linux/input-event-codes.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstring>
#include <filesystem>
#include <map>

namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
constexpr std::string_view HUD = "quickshell:debugMonitor";
constexpr auto IDLE_AFTER = 250ms;

struct Output {
    PHLMONITORREF monitor;
    CHyprSignalListener presentation;
    std::optional<Clock::time_point> last;
    std::optional<Clock::time_point> keyPressed;
    std::optional<double> inputMs;
    std::optional<double> frameMs;
    bool idle = false;

    bool presented(Clock::time_point time) {
        if (last && time <= *last)
            return false;
        bool changed = false;
        if (keyPressed && time >= *keyPressed) {
            inputMs = std::chrono::duration<double, std::milli>(time - *keyPressed).count();
            keyPressed.reset();
            changed = true;
        }
        if (last) {
            const double ms = std::chrono::duration<double, std::milli>(time - *last).count();
            // A stable scanout can repeat the same visible digits for many frames.
            changed |= !frameMs || std::llround(ms * 100) != std::llround(*frameMs * 100)
                || std::llround(100000.0 / ms) != std::llround(100000.0 / *frameMs);
            frameMs = ms;
        }
        last = time;
        idle = false;
        return changed;
    }

    Json::Value reading() const {
        Json::Value row(Json::objectValue);
        if (frameMs) {
            row["ms"] = *frameMs;
            row["fps"] = 1000.0 / *frameMs;
        }
        if (idle) row["idle"] = true;
        if (inputMs) row["input_ms"] = *inputMs;
        return row;
    }
};

std::map<std::string, Output> outputs;
std::vector<CHyprSignalListener> lifecycle;
CHyprSignalListener keyboard;
SP<CEventLoopTimer> timer;
SP<CEventLoopTimer> idleTimer;
wl_event_source* frameFlush = nullptr;
Hyprutils::OS::CFileDescriptor peer;
wl_event_source* peerEvents = nullptr;
pid_t owner = -1;
std::map<uint32_t, std::string> held;

bool enabled() {
    static const CConfigValue<Config::INTEGER> overlay("debug:overlay");
    return *overlay && !g_pSessionLockManager->isSessionLocked();
}

void disconnect() {
    if (frameFlush) wl_event_source_remove(frameFlush);
    frameFlush = nullptr;
    if (idleTimer && idleTimer->armed()) idleTimer->updateTimeout(std::nullopt);
    keyboard.reset();
    held.clear();
    outputs.clear();
    if (peerEvents) wl_event_source_remove(peerEvents);
    peerEvents = nullptr;
    peer.reset();
    owner = -1;
}

void publish(const Json::Value& data) {
    Json::StreamWriterBuilder writer;
    writer["indentation"] = "";
    const auto line = Json::writeString(writer, data) + "\n";
    if (send(peer.get(), line.data(), line.size(), MSG_DONTWAIT | MSG_NOSIGNAL) != static_cast<ssize_t>(line.size()))
        disconnect(); // Never block the compositor on a slow or closing panel.
}

// Flush presentations from the same event-loop turn together, without a polling
// interval or scheduling any new monitor frame to measure the old one.
void queueFrames() {
    if (frameFlush || !peer.isValid()) return;
    frameFlush = wl_event_loop_add_idle(g_pCompositor->m_wlEventLoop, [](void*) {
        frameFlush = nullptr;
        if (!enabled()) { disconnect(); return; }
        Json::Value message;
        auto& frames = message["frames"] = Json::Value(Json::objectValue);
        for (const auto& [name, output] : outputs) frames[name] = output.reading();
        publish(message);
    }, nullptr);
}

void expireFrames() {
    const auto now = Clock::now();
    std::optional<Clock::time_point> next;
    for (auto& [_, output] : outputs) {
        if (!output.last || output.idle) continue;
        const auto deadline = *output.last + IDLE_AFTER;
        if (deadline <= now) {
            output.idle = true;
            output.frameMs.reset();
            queueFrames();
        } else if (!next || deadline < *next) next = deadline;
    }
    if (next) idleTimer->updateTimeout(*next - now);
}

void publishKeys() {
    Json::Value message;
    auto& keys = message["keys"] = Json::Value(Json::arrayValue);
    for (const auto& [code, name] : held)
        keys.append(name);
    publish(message);
}

SP<IKeyboard> holding(uint32_t code) {
    for (const auto& kbd : g_pInputManager->m_keyboards)
        if (kbd->m_enabled && kbd->m_allowed && kbd->getPressed(code)) return kbd;
    return nullptr;
}

std::string keyName(const SP<IKeyboard>& kbd, uint32_t code) {
    // Resolve physical and virtual keyboards through their current XKB layout.
    const auto sym = kbd->m_xkbState ? xkb_state_key_get_one_sym(kbd->m_xkbState, code + 8) : XKB_KEY_NoSymbol;
    char name[96];
    const auto scalar = xkb_keysym_to_utf32(sym);
    if (scalar > 32 && scalar != 127 && xkb_keysym_to_utf8(sym, name, sizeof(name)) > 0) return name;
    if (sym != XKB_KEY_NoSymbol && xkb_keysym_get_name(sym, name, sizeof(name)) > 0) return name;
    return "code:" + std::to_string(code + 8);
}

void setKeys(bool requested) {
    keyboard.reset();
    held.clear();
    for (auto& [_, output] : outputs) {
        output.keyPressed.reset();
        if (output.inputMs) { output.inputMs.reset(); queueFrames(); }
    }
    if (requested && enabled()) {
        for (uint32_t code = 0; code <= KEY_MAX; ++code)
            if (const auto kbd = holding(code)) held[code] = keyName(kbd, code);
        keyboard = Event::bus()->m_events.input.keyboard.key.listen([](IKeyboard::SKeyEvent event, Event::SCallbackInfo&) {
            if (!g_pCompositor->m_sessionActive || !enabled()) return;
            const auto kbd = holding(event.keycode);
            if (event.state == WL_KEYBOARD_KEY_STATE_PRESSED) {
                if (!kbd || held.contains(event.keycode)) return;
                const auto now = Clock::now();
                for (auto& [_, output] : outputs) output.keyPressed = now;
                held.emplace(event.keycode, keyName(kbd, event.keycode));
            } else if (event.state != WL_KEYBOARD_KEY_STATE_RELEASED || kbd || !held.erase(event.keycode)) {
                return;
            }
            publishKeys();
        });
    }
    publishKeys();
}

int receive(int fd, uint32_t mask, void*) {
    char flags[32];
    const auto n = recv(fd, flags, sizeof(flags), MSG_DONTWAIT);
    if (n > 0) {
        const char last = flags[n - 1];
        if (last == '0' || last == '1') setKeys(last == '1');
    }
    if ((mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR)) || n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR))
        disconnect();
    return 0;
}

// Attach the compositor feed to the panel's local socket. Failure leaves the compositor running
// without a HUD consumer.
bool connectPanel(pid_t pid) {
    const auto runtime = getenv("XDG_RUNTIME_DIR");
    if (!runtime) return false;
    const auto display = std::filesystem::path(g_pCompositor->m_wlDisplaySocket).filename().string();
    const std::string path = std::string(runtime) + "/velora-hud-" + display + ".sock";
    sockaddr_un address{.sun_family = AF_UNIX};
    if (path.size() >= sizeof(address.sun_path)) return false;
    std::memcpy(address.sun_path, path.c_str(), path.size() + 1);
    Hyprutils::OS::CFileDescriptor fd{socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0)};
    if (!fd.isValid() || connect(fd.get(), reinterpret_cast<sockaddr*>(&address), sizeof(address)) < 0) return false;
    ucred credentials{};
    socklen_t size = sizeof(credentials);
    if (getsockopt(fd.get(), SOL_SOCKET, SO_PEERCRED, &credentials, &size) || credentials.pid != pid || credentials.uid != getuid())
        return false;
    peerEvents = wl_event_loop_add_fd(g_pCompositor->m_wlEventLoop, fd.get(), WL_EVENT_READABLE, receive, nullptr);
    if (!peerEvents) return false;
    peer = std::move(fd);
    owner = pid;
    return true;
}

void refresh() {
    std::map<std::string, PHLMONITOR> visible;
    pid_t pid = -1;
    if (enabled()) {
        for (const auto& layer : Desktop::layerState()->layers()) {
            if (!layer->mapped() || layer->m_namespace != HUD) continue;
            const auto monitor = layer->m_monitor.lock();
            if (!monitor) continue;
            if (pid == -1) pid = layer->getPID();
            if (pid == layer->getPID()) visible[monitor->m_name] = monitor;
        }
    }
    if (pid != owner) disconnect();
    if (visible.empty()) return; // A layer map or unlock wakes the sampler again.
    if (!peer.isValid() && !connectPanel(pid)) { timer->updateTimeout(100ms); return; }
    timer->updateTimeout(1s);
    // A disconnected keyboard may never send its final release.
    if (std::erase_if(held, [](const auto& key) { return !holding(key.first); })) {
        publishKeys();
        if (!peer.isValid()) return;
    }
    if (std::erase_if(outputs, [&](const auto& entry) {
        const auto it = visible.find(entry.first);
        return it == visible.end() || entry.second.monitor != it->second;
    })) queueFrames();
    for (const auto& [name, monitor] : visible) {
        auto [it, added] = outputs.try_emplace(name);
        auto& output = it->second;
        if (added) {
            output.monitor = monitor;
            output.presentation = monitor->m_events.presented.listen([&output](Clock::time_point time) {
                if (output.presented(time)) queueFrames();
                if (!idleTimer->armed()) idleTimer->updateTimeout(IDLE_AFTER);
            });
            queueFrames();
        }
    }
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Build the Velora debug HUD for this version of Hyprland");
    timer = makeShared<CEventLoopTimer>(1ms, [](auto, void*) { refresh(); }, nullptr);
    g_pEventLoopManager->addTimer(timer);
    idleTimer = makeShared<CEventLoopTimer>(std::nullopt, [](auto, void*) { expireFrames(); }, nullptr);
    g_pEventLoopManager->addTimer(idleTimer);
    auto layerChanged = [](PHLLS layer) {
        if (layer->m_namespace == HUD) timer->updateTimeout(1ms);
    };
    lifecycle.emplace_back(Event::bus()->m_events.layer.opened.listen(layerChanged));
    lifecycle.emplace_back(Event::bus()->m_events.layer.closed.listen(layerChanged));
    lifecycle.emplace_back(g_pSessionLockManager->m_events.lock.listen([] { disconnect(); }));
    lifecycle.emplace_back(g_pSessionLockManager->m_events.unlock.listen([] { timer->updateTimeout(1ms); }));
    return {"velora-debug-hud", "Frame timing and held keys for the visible Velora performance panel", "Velora", "2"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    lifecycle.clear();
    disconnect();
    if (timer && g_pEventLoopManager) g_pEventLoopManager->removeTimer(timer);
    if (idleTimer && g_pEventLoopManager) g_pEventLoopManager->removeTimer(idleTimer);
    timer.reset();
    idleTimer.reset();
}
