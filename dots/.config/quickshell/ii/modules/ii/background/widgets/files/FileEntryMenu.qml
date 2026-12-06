pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import qs.services
import qs.modules.common.functions

QQC.Menu {
    id: menu
    required property FileWidgetView view
    property string targetUrl: ""
    property bool available: !!targetUrl

    function openFor(url, point) {
        targetUrl = url;
        popup(view, point);
    }

    QQC.MenuItem {
        text: Translation.tr("Open")
        enabled: menu.available
        onTriggered: menu.view.openSelection(menu.targetUrl)
    }
    QQC.MenuItem {
        text: Translation.tr("File Preview")
        enabled: menu.available
        onTriggered: menu.view.previewSelection(menu.targetUrl)
    }
    QQC.MenuItem {
        text: Translation.tr("Copy path")
        enabled: !!menu.targetUrl
        onTriggered: Quickshell.clipboardText = FileUtils.localPath(menu.targetUrl)
    }
}
