import QtQuick
import QtTest

Item {
    TestCase {
        name: "Network"

        function ap(ssid, extra) {
            return Object.assign({
                ssid, bssid: "00:00:00:00:00:01", strength: 60, frequency: 5180, active: false, security: "WPA2",
                securityType: "wpa-psk", savedUuid: "", savedCredentials: false, neverUsed: false,
                device: "/dev/wifi", accessPoint: "/ap/" + ssid
            }, extra ?? {});
        }

        function publish(state) {
            ConnectivityBackend.network = Object.assign({ available: true, wifiEnabled: true, wifiStatus: "disconnected", connectivity: "full", networks: [], profiles: [], activeConnections: [] }, state ?? {});
        }

        function network(ssid) {
            return Network.wifiNetworks.find(item => item.ssid === ssid);
        }

        function lastCall() {
            return ConnectivityBackend.calls[ConnectivityBackend.calls.length - 1];
        }

        function init() {
            Network.operationId = "";
            Network.awaitingPassword = false;
            Network.connectionWarning = "";
            Network.connectionPending = false;
            Network.wifiConnectSsid = "";
            Network.wifiConnectKey = "";
            Network.wifiConnectUuid = "";
            Network.wifiConnectHidden = false;
            Network.passwordPromptUuid = "";
            Network.passwordPromptKey = "";
            Network.credentialErrorKey = "";
            Network.passwordPromptSsid = "";
            Network.credentialErrorSsid = "";
            Network.wifiErrorMessage = "";
            ConnectivityBackend.problem = "";
            publish();
            ConnectivityBackend.calls = [];
        }

        function test_state_reads_through() {
            publish({ wifiConnected: true, ethernetConnected: true, wifiScanning: true, wifiStatus: "limited", connectivity: "portal" });
            verify(Network.available && Network.wifi && Network.ethernet && Network.wifiScanning);
            compare(Network.wifiStatus, "limited");
            compare(Network.connectivity, "portal");
            ConnectivityBackend.network = ({});
            verify(!Network.available && !Network.wifiEnabled);
            compare(Network.wifiStatus, "disconnected");
        }

        function test_portal_opens_web_redirect_or_http_probe() {
            const probe = findChild(Network, "wifiPortalProbe");
            verify(probe);
            for (const row of [
                ["http://check.test/status", "https://wifi.test/login?ticket=abc", "https://wifi.test/login?ticket=abc"],
                ["http://check.test/status", "", "http://check.test/status"],
                ["https://check.test/", "file:///tmp/test", "http://neverssl.com/"],
                ["", "", "http://neverssl.com/"]
            ]) {
                publish({connectivity:"portal", connectivityCheckUri:row[0]});
                Network.openPublicWifiPortal();
                compare(probe.command[probe.command.length - 1], row[0].startsWith("http:") ? row[0] : "http://neverssl.com/");
                probe.stdout.text = row[1];
                probe.running = false;
                probe.exited(0, 0);
                compare(Browser.opened, row[2]);
            }
            Browser.available = false;
            Network.openPublicWifiPortal();
            probe.exited(1, 0);
            verify(Network.connectionWarning.includes("http://neverssl.com/"));
            Browser.available = true;
        }

        function test_network_objects_survive_updates_and_go_when_the_network_does() {
            publish({ networks: [ap("Home", { strength: 40 })] });
            const home = network("Home");
            home.askingPassword = true;
            publish({ networks: [ap("Home", { strength: 90 }), ap("Cafe")] });
            verify(network("Home") === home, "the same object, keeping what the row was doing");
            verify(home.askingPassword);
            compare(home.strength, 90);
            compare(Network.wifiNetworks.length, 2);
            publish({ networks: [ap("Cafe")] });
            verify(network("Home") === undefined);
        }

        function test_same_name_rows_and_prompts_are_security_scoped() {
            publish({ networks: [
                ap("Home", { security: "", securityType: "none", bssid: "open" }),
                ap("Home", { savedUuid: "secure", bssid: "secure" }),
            ] });
            compare(Network.wifiNetworks.length, 2);
            const open = Network.wifiNetworks.find(item => item.securityType === "none");
            const secure = Network.wifiNetworks.find(item => item.securityType === "wpa-psk");
            verify(open.key !== secure.key);
            Network.connectToWifiNetwork(secure);
            compare(lastCall().params.security, "wpa-psk");
            compare(lastCall().params.uuid, "secure");
            compare(Network.targetNetwork(), secure);
            ConnectivityBackend.event("wifiPassword", { operation: Network.operationId, request: "1", retry: true });
            verify(secure.askingPassword && !open.askingPassword);
            compare(Network.passwordPromptKey, secure.key);
            publish({ networks: [ap("Home", { security: "", securityType: "none", bssid: "open" })] });
            compare(Network.wifiNetworks.length, 2);
            compare(Network.targetNetwork(), secure);
            Network.cancelPasswordPrompt();
            compare(Network.wifiNetworks.length, 1);
            compare(Network.wifiNetworks[0], open);
        }

        function test_one_initial_prompt_and_wrong_row_cannot_answer_a_retry() {
            publish({ networks: [ap("Home"), ap("Other")] });
            const home = network("Home");
            const other = network("Other");
            Network.connectToWifiNetwork(home);
            Network.connectToWifiNetwork(other);
            verify(!home.askingPassword && other.askingPassword);
            Network.changePassword(other, "first-password");
            const operation = Network.operationId;
            ConnectivityBackend.event("wifiPassword", { operation, request: "1", retry: true });
            const before = ConnectivityBackend.calls.length;
            Network.changePassword(home, "wrong-row-password");
            Network.connectToHiddenNetwork("Other", "wrong-form-password");
            Network.changeProfilePassword({uuid:"unrelated"}, "wrong-profile-password");
            compare(ConnectivityBackend.calls.length, before);
            Network.changePassword(other, "right-password");
            compare(lastCall().method, "network.submitWifiPassword");
        }

        function test_out_of_range_profile_retry_keeps_exact_uuid() {
            const profile = {connectionType:"802-11-wireless", ssid:"Home", uuid:"secure"};
            Network.connectProfile(profile);
            compare(Network.wifiConnectUuid, "secure");
            const operation = Network.operationId;
            ConnectivityBackend.event("wifiPassword", {operation, request:"1", retry:true});
            compare(Network.passwordPromptUuid, "secure");
            Network.changeProfilePassword(profile, "password");
            compare(lastCall().method, "network.submitWifiPassword");
        }

        function test_same_name_saved_security_out_of_range_stays_listed() {
            publish({ networks: [ap("Home", { security: "", securityType: "none" })], profiles: [
                { connectionType: "802-11-wireless", ssid: "Home", securityType: "wpa-psk", uuid: "secure" },
            ] });
            compare(Network.savedOutOfRange.map(item => item.uuid), ["secure"]);
        }

        function test_the_friendly_order_is_active_saved_then_by_signal() {
            publish({ networks: [
                ap("New", { strength: 95 }),
                ap("Saved", { strength: 30, savedUuid: "u" }),
                ap("Here", { strength: 10, active: true, savedUuid: "h" }),
            ] });
            compare(Network.friendlyWifiNetworks.map(item => item.ssid), ["Here", "Saved", "New"]);
            compare(Network.active.ssid, "Here");
            compare(Network.networkStrength, 10);
        }

        function test_saved_lists_come_from_profiles() {
            publish({
                networks: [ap("Near", { savedUuid: "n" })],
                profiles: [
                    { connectionType: "802-11-wireless", ssid: "Near", uuid: "n" },
                    { connectionType: "802-11-wireless", ssid: "Far", uuid: "f" },
                    { connectionType: "vpn", ssid: "", uuid: "v" },
                ],
            });
            compare(Network.savedNetworks.length, 2);
            compare(Network.savedOutOfRange.map(item => item.uuid), ["f"]);
        }

        function test_details_keep_the_shape_the_page_reads() {
            publish({ wifiDetails: { interface: "wlan0", ip4: { addresses: ["10.0.0.2/24"], gateway: "10.0.0.1", dns: ["1.1.1.1"] } } });
            compare(Network.wifiDetails.ip, "10.0.0.2/24");
            compare(Network.wifiDetails.gateway, "10.0.0.1");
            compare(Network.wifiDetails.dns[0], "1.1.1.1");
            compare(Network.wifiDetails.device, "wlan0");
            compare(Network.ethernetDetails.ip, undefined);
        }

        function test_a_new_secure_network_asks_first_and_sends_nothing() {
            publish({ networks: [ap("Home")] });
            Network.connectToWifiNetwork(network("Home"));
            verify(network("Home").askingPassword);
            compare(Network.passwordPromptSsid, "Home");
            verify(!Network.connectionPending);
            compare(ConnectivityBackend.calls.length, 0);
        }

        function test_a_saved_network_activates_its_profile() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            compare(lastCall().method, "network.connectWifi");
            compare(lastCall().params.uuid, "u");
            verify(Network.connectionPending);
            compare(Network.wifiConnectSsid, "Home");
            verify(Network.wifiConnecting);
        }

        function test_saved_credentials_are_tried_before_asking() {
            // A profile that never connected but does store credentials: join silently first,
            // and only ask for a password if the daemon reports the saved ones don't work
            publish({ networks: [ap("Home", { savedUuid: "u", neverUsed: true, savedCredentials: true })] });
            Network.connectToWifiNetwork(network("Home"));
            verify(!network("Home").askingPassword);
            compare(Network.passwordPromptSsid, "");
            compare(lastCall().method, "network.connectWifi");
            compare(lastCall().params.uuid, "u");
            verify(Network.connectionPending);
            ConnectivityBackend.event("wifiPassword", { operation: Network.operationId, request: "1", retry: true });
            verify(network("Home").askingPassword);
            compare(network("Home").errorText, "Password rejected. Try again.");
        }

        function test_a_profile_without_credentials_still_asks_first() {
            publish({ networks: [ap("Home", { savedUuid: "u", neverUsed: true, savedCredentials: false })] });
            Network.connectToWifiNetwork(network("Home"));
            verify(network("Home").askingPassword);
            compare(ConnectivityBackend.calls.length, 0);
        }

        function test_an_open_network_joins_directly() {
            publish({ networks: [ap("Cafe", { security: "", securityType: "none" })] });
            Network.connectToWifiNetwork(network("Cafe"));
            compare(lastCall().method, "network.connectWifi");
            compare(lastCall().params.ssid, "Cafe");
            compare(lastCall().params.bssid, "00:00:00:00:00:01");
        }

        function test_nothing_starts_while_off_busy_or_already_connected() {
            publish({ networks: [ap("Here", { active: true, savedUuid: "h" }), ap("Other", { savedUuid: "o" })] });
            Network.connectToWifiNetwork(network("Here"));
            compare(ConnectivityBackend.calls.length, 0);
            Network.connectionPending = true;
            Network.connectToWifiNetwork(network("Other"));
            compare(ConnectivityBackend.calls.length, 0);
            Network.connectionPending = false;
            publish({ wifiEnabled: false, networks: [ap("Other", { savedUuid: "o" })] });
            ConnectivityBackend.calls = [];
            Network.connectToWifiNetwork(network("Other"));
            compare(ConnectivityBackend.calls.length, 0);
        }

        function test_success_clears_everything() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            lastCall().done({ active: "/a/1" }, null);
            verify(!Network.connectionPending);
            compare(Network.wifiConnectSsid, "");
            compare(Network.wifiErrorMessage, "");
        }

        function test_a_refused_new_password_asks_again() {
            publish({ networks: [ap("Home")] });
            Network.changePassword(network("Home"), "typed");
            compare(lastCall().method, "network.connectWifi");
            compare(lastCall().params.password, "typed");
            lastCall().done(null, { code: "wrong_secret", message: "refused" });
            verify(network("Home").askingPassword);
            compare(Network.passwordPromptSsid, "Home");
            compare(network("Home").errorText, "Password rejected. Try again.");
            verify(!Network.connectionPending);
        }

        function test_a_refused_saved_password_asks_again_inside_the_row() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            lastCall().done(null, { code: "secrets_required", message: "none" });
            verify(network("Home").askingPassword);
            compare(Network.passwordPromptSsid, "Home");
            Network.cancelPasswordPrompt();
            verify(!network("Home").askingPassword);
        }

        function test_other_failures_show_their_message() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            lastCall().done(null, { code: "failed", message: "DHCP failed" });
            compare(Network.wifiErrorMessage, "DHCP failed");
            compare(network("Home").errorText, "DHCP failed");
            compare(Network.credentialErrorSsid, "");
        }

        function test_changing_a_used_profiles_password_keeps_the_profile() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.changePassword(network("Home"), "new");
            compare(lastCall().method, "network.connectWifi");
            compare(lastCall().params.uuid, "u");
            compare(lastCall().params.password, "new");
        }

        function test_a_profile_that_never_connected_keeps_its_uuid() {
            publish({ networks: [ap("Home", { savedUuid: "u", neverUsed: true })] });
            Network.changePassword(network("Home"), "new-password");
            compare(lastCall().method, "network.connectWifi");
            compare(lastCall().params.uuid, "u");
            verify(!ConnectivityBackend.calls.some(call => call.method === "network.forget"));
        }

        function test_cancel_drops_the_wait_and_ignores_a_late_result() {
            publish({ networks: [ap("Home", { savedUuid: "u" }), ap("Other", { savedUuid: "o" })] });
            Network.connectToWifiNetwork(network("Home"));
            const old = lastCall();
            Network.cancelPasswordPrompt();
            verify(!Network.connectionPending);
            compare(lastCall().method, "network.cancelWifi");
            Network.connectToWifiNetwork(network("Other"));
            old.done(null, { code: "wrong_secret", message: "late" });
            compare(Network.wifiConnectSsid, "Other");
            verify(Network.connectionPending);
            verify(!network("Home").askingPassword);
        }

        function test_native_retry_is_inline_and_uses_the_current_request_token() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            const operation = lastCall().params.operation;
            ConnectivityBackend.event("wifiPassword", { operation: "old", request: "1" });
            verify(!Network.awaitingPassword);
            ConnectivityBackend.event("wifiPassword", { operation, request: "2", retry: true });
            verify(Network.awaitingPassword && network("Home").askingPassword);
            Network.changePassword(network("Home"), "new-password");
            compare(lastCall().method, "network.submitWifiPassword");
            compare(lastCall().params.request, "2");
            lastCall().done({ accepted: true }, null);
            verify(!Network.awaitingPassword);
            verify(Network.connectionPending);
        }

        function test_a_save_warning_does_not_turn_success_into_failure() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            lastCall().done({ saved: false, warning: "Connected, but the password could not be saved" }, null);
            verify(!Network.connectionPending);
            compare(Network.wifiErrorMessage, "");
            verify(Network.connectionWarning.length > 0);
        }

        function test_a_submit_reply_cannot_hide_a_newer_retry() {
            publish({ networks: [ap("Home", { savedUuid: "u" })] });
            Network.connectToWifiNetwork(network("Home"));
            const operation = lastCall().params.operation;
            ConnectivityBackend.event("wifiPassword", { operation, request: "1", retry: false });
            Network.submitPassword("first-password");
            const first = lastCall();
            ConnectivityBackend.event("wifiPassword", { operation, request: "2", retry: true });
            first.done({ accepted: true }, null);
            verify(Network.awaitingPassword);
            compare(Network.secretRequest, "2");
            compare(Network.wifiErrorMessage, "Password rejected. Try again.");
        }

        function test_an_empty_password_goes_nowhere() {
            publish({ networks: [ap("Home")] });
            Network.changePassword(network("Home"), "");
            compare(ConnectivityBackend.calls.length, 0);
        }

        function test_hidden_and_qr_joins() {
            Network.connectToHiddenNetwork("Ghost", "secret");
            compare(lastCall().method, "network.connectWifi");
            verify(lastCall().params.hidden);
            lastCall().done(null, null);
            Network.joinNetwork("Shared", "secret");
            compare(lastCall().params.ssid, "Shared");
            verify(!lastCall().params.hidden);
        }

        function test_disconnect_stops_the_wifi_connection_only() {
            publish({ activeConnections: [
                { connectionType: "802-3-ethernet", uuid: "cable" },
                { connectionType: "802-11-wireless", uuid: "wifi" },
            ] });
            Network.disconnectWifiNetwork();
            compare(lastCall().method, "network.deactivate");
            compare(lastCall().params.uuid, "wifi");
            publish({ activeConnections: [{ connectionType: "802-3-ethernet", uuid: "cable" }] });
            ConnectivityBackend.calls = [];
            Network.disconnectWifiNetwork();
            compare(ConnectivityBackend.calls.length, 0);
        }

        function test_forget_needs_a_profile() {
            Network.forgetWifiNetwork("");
            compare(ConnectivityBackend.calls.length, 0);
            Network.forgetWifiNetwork("u");
            compare(lastCall().method, "network.forget");
        }

        function test_the_switch_and_scans() {
            Network.enableWifi(false);
            compare(lastCall().method, "network.setWifiEnabled");
            compare(lastCall().params.enabled, false);
            Network.toggleWifi();
            compare(lastCall().params.enabled, false);
            Network.rescanWifi(true);
            compare(lastCall().method, "network.scan");
            verify(lastCall().params.force);
            publish({ wifiEnabled: false });
            ConnectivityBackend.calls = [];
            Network.rescanWifi();
            compare(ConnectivityBackend.calls.length, 0);
        }

        function test_airplane_mode_goes_through_the_daemon() {
            publish({ airplaneMode: true });
            verify(Network.airplaneMode);
            Network.setAirplaneMode(false);
            compare(lastCall().method, "network.setAirplaneMode");
            compare(lastCall().params.enabled, false);
        }

        function test_turning_wifi_on_looks_for_networks() {
            publish({ wifiEnabled: false });
            ConnectivityBackend.calls = [];
            publish({ wifiEnabled: true });
            compare(lastCall().method, "network.scan");
            verify(lastCall().params.force);
        }

        function test_service_problems_have_a_message() {
            compare(Network.snapshotError, "");
            ConnectivityBackend.problem = "missing";
            verify(Network.snapshotError.indexOf("isn't installed") >= 0);
            ConnectivityBackend.problem = "version";
            verify(Network.snapshotError.indexOf("out of date") >= 0);
            ConnectivityBackend.problem = "crashed";
            verify(Network.snapshotError.indexOf("stopped") >= 0);
        }

        function test_the_icon_follows_the_state() {
            publish({ ethernetConnected: true });
            compare(Network.materialSymbol, "lan");
            publish({ wifiEnabled: false });
            compare(Network.materialSymbol, "signal_wifi_off");
            publish({ wifiStatus: "connecting" });
            compare(Network.materialSymbol, "wifi");
            publish({ wifiStatus: "connected", networks: [ap("Here", { active: true, strength: 90 })] });
            compare(Network.materialSymbol, "signal_wifi_4_bar");
            publish({ wifiStatus: "limited" });
            compare(Network.materialSymbol, "signal_wifi_bad");
            publish({ wifiStatus: "disconnected" });
            compare(Network.materialSymbol, "wifi_find");
        }

        function test_a_qr_prompt_binds_to_the_network_the_backend_resolved() {
            publish({ networks: [ap("Home"), ap("Home", { security: "", securityType: "none", bssid: "open" })] });
            const secure = Network.wifiNetworks.find(item => item.securityType === "wpa-psk");
            const open = Network.wifiNetworks.find(item => item.securityType === "none");
            // A QR join carries no row identity, so the operation starts unbound.
            Network.joinNetwork("Home", "qr-password");
            compare(Network.wifiConnectKey, "");
            const operation = Network.operationId;
            ConnectivityBackend.event("wifiPassword", { operation, ssid: "Home", security: "wpa-psk", uuid: "generated-1", request: "1", retry: true });
            compare(Network.wifiConnectKey, secure.key);
            compare(Network.passwordPromptKey, secure.key);
            verify(secure.askingPassword && !open.askingPassword);
            compare(Network.targetNetwork(), secure);
            Network.changePassword(secure, "typed-again");
            compare(lastCall().method, "network.submitWifiPassword");
        }

        function test_a_profile_switch_cannot_route_a_password_elsewhere() {
            publish({ networks: [ap("Home", { savedUuid: "a" })] });
            Network.connectProfile({ connectionType: "802-11-wireless", ssid: "Home", uuid: "a" });
            compare(Network.wifiConnectUuid, "a");
            const operation = Network.operationId;
            // A newer snapshot points the same access point at another saved profile.
            publish({ networks: [ap("Home", { savedUuid: "b" })] });
            ConnectivityBackend.event("wifiPassword", { operation, ssid: "Home", request: "1", retry: true });
            const before = ConnectivityBackend.calls.length;
            Network.changeProfilePassword({ uuid: "b" }, "wrong-profile-password");
            Network.changePassword(network("Home"), "wrong-row-password");
            compare(ConnectivityBackend.calls.length, before);
            Network.changeProfilePassword({ uuid: "a" }, "right-profile-password");
            compare(lastCall().method, "network.submitWifiPassword");
        }

        function test_an_appearing_row_cannot_replace_the_frozen_profile_owner() {
            Network.connectProfile({ connectionType: "802-11-wireless", ssid: "Home", uuid: "a" });
            compare(Network.wifiConnectKey, "");
            compare(Network.wifiConnectUuid, "a");
            const operation = Network.operationId;
            publish({ networks: [ap("Home", { savedUuid: "b" })] });
            ConnectivityBackend.event("wifiPassword", { operation, ssid: "Home", security: "wpa-psk", uuid: "a", request: "1", retry: true });
            compare(Network.wifiConnectKey, network("Home").key);
            compare(Network.wifiConnectUuid, "a");
            compare(Network.passwordPromptUuid, "a");
            const before = ConnectivityBackend.calls.length;
            Network.changeProfilePassword({ uuid: "b" }, "wrong-profile-password");
            Network.changePassword(network("Home"), "wrong-row-password");
            compare(ConnectivityBackend.calls.length, before);
            Network.changeProfilePassword({ uuid: "a" }, "right-profile-password");
            compare(lastCall().method, "network.submitWifiPassword");
            compare(lastCall().params.operation, operation);
            compare(lastCall().params.password, "right-profile-password");
        }

        function test_an_unbound_prompt_prefers_the_backend_uuid_over_the_row() {
            Network.joinNetwork("Home", "qr-password");
            compare(Network.wifiConnectUuid, "");
            const operation = Network.operationId;
            publish({ networks: [ap("Home", { savedUuid: "b" })] });
            ConnectivityBackend.event("wifiPassword", { operation, ssid: "Home", security: "wpa-psk", uuid: "a", request: "1", retry: true });
            compare(Network.wifiConnectKey, network("Home").key);
            compare(Network.wifiConnectUuid, "a");
            compare(Network.passwordPromptUuid, "a");
            const before = ConnectivityBackend.calls.length;
            Network.changeProfilePassword({ uuid: "b" }, "wrong-profile-password");
            Network.changePassword(network("Home"), "wrong-row-password");
            compare(ConnectivityBackend.calls.length, before);
            Network.changeProfilePassword({ uuid: "a" }, "right-profile-password");
            compare(lastCall().method, "network.submitWifiPassword");
            compare(lastCall().params.operation, operation);
        }

        function test_small_helpers() {
            compare(Network.strengthSymbol(90), "signal_wifi_4_bar");
            compare(Network.strengthSymbol(10), "signal_wifi_0_bar");
            compare(Network.frequencyBand(2412), "2.4 GHz");
            compare(Network.frequencyBand(5180), "5 GHz");
            compare(Network.frequencyBand(5955), "6 GHz");
            compare(Network.frequencyBand(0), "");
        }
    }
}
