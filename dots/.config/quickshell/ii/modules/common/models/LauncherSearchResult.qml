import QtQuick
import Quickshell

QtObject {
    enum IconType { Material, Text, System, None }
    enum FontType { Normal, Monospace }

    // Providers supply the label, icon and action shown by the launcher.
    property string type: ""
    property var fontType: LauncherSearchResult.FontType.Normal
    property string name: ""
    property string rawValue: ""
    property string iconName: ""
    property var iconType: LauncherSearchResult.IconType.None
    property string verb: ""
    property bool blurImage: false
    property var execute: () => {
        console.warn("LauncherSearchResult.execute was called without a provider action");
    }
    property var actions: []
    
    // Desktop entries supply an ID. Other providers derive a key from the result.
    property string id: ""
    property string key: id || type + ":" + rawValue + ":" + name
    property string desktopId: ""
    property bool keepOpen: false
    property bool shown: true
    property string comment: ""
    property string lensPath: ""
    property string preview: ""
    property bool runInTerminal: false
    property string genericName: ""
    property list<string> keywords: []

    // Providers can group results independently of their action type.
    property string category: type
}
