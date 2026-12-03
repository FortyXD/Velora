import QtQuick
import QtTest

Item {
    width: 240; height: 120
    SessionActionSymbol { id: icon; x: 10; y: 10; iconSize: 80; color: "white" }
    Text { id: direct; x: 130; y: 10; font: icon.font; color: "white"; renderType: icon.renderType }
    TestCase {
        name: "SessionSymbols"
        when: windowShown
        function test_all_ligatures_and_alternates_data() {
            const icons = ["lock", "dark_mode", "logout", "restart_alt", "power_settings_new"];
            const rows = [];
            for (let i = 0; i < icons.length; ++i)
                for (let step = 0; step <= 10; ++step)
                    rows.push({tag: icons[i] + "/" + step, icon: icons[i], index: i, step});
            return rows;
        }
        function test_all_ligatures_and_alternates(data) {
            icon.text = data.icon;
            icon.fill = data.step / 10;
            tryCompare(icon, "fill", data.step / 10);
            compare(icon.font.features.salt, data.step);
            direct.text = String.fromCharCode(0xe000 + data.index * 11 + data.step);
            wait(20);
            const actual = grabImage(icon);
            const expected = grabImage(direct);
            compare(actual.width, expected.width);
            compare(actual.height, expected.height);
            verify(actual.equals(expected), data.tag);
        }
    }
}
