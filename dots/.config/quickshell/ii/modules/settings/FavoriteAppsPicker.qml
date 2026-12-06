import Quickshell
import qs.services
import qs.modules.common
import "." as Settings

Settings.AppPickerPopup {
    objectName: "favoriteAppsPicker"
    title: Translation.tr("Favorite applications")
    description: Translation.tr("Selected apps also appear in the launcher.")
    entries: visible ? DesktopEntries.applications.values : []
    checkedIds: Config.options.launcher.pinnedApps
    onCheckRequested: (entry, checked) => DesktopWidgets.setFavorite(entry.id, checked)
}
