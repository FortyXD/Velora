import QtQuick
import qs.services

// The global Settings search can find parameters without constructing forms
// that subscribe to weather or read personal widget contents.
QtObject {
    readonly property string style: [Translation.tr("Style"), Translation.tr("Card style"), Translation.tr("Custom style"),
        Translation.tr("Widget background"), Translation.tr("Accent color"), Translation.tr("Tonal"),
        Translation.tr("Surface"), Translation.tr("Transparent"), Translation.tr("Corners")].join(" ")
    readonly property var byType: ({
        clock: [Translation.tr("Only on the lock screen"), Translation.tr("Style on the desktop"), Translation.tr("Style on the lock screen"),
            Translation.tr("Show a quote under the clock"), Translation.tr("Quote"), Translation.tr("Digital clock look"),
            Translation.tr("Vertical"), Translation.tr("Animate time change"), Translation.tr("Show date"),
            Translation.tr("Use adaptive alignment"), Translation.tr("Font family"), Translation.tr("Font weight"),
            Translation.tr("Font size"), Translation.tr("Font width"), Translation.tr("Font roundness"),
            Translation.tr("Cookie clock look"), Translation.tr("Dial style"), Translation.tr("Hour hand"),
            Translation.tr("Second hand"), Translation.tr("Minute hand"), Translation.tr("Date style"),
            Translation.tr("Sides"), Translation.tr("Hour marks"), Translation.tr("Digits in the middle"),
            Translation.tr("Constantly rotate"), Translation.tr("Use old sine wave cookie implementation"), Translation.tr("Auto styling with Gemini")],
        weather: [Translation.tr("Look"), Translation.tr("Pill"), Translation.tr("Card with the next hours"),
            Translation.tr("Where"), Translation.tr("Automatically"), Translation.tr("My city"),
            Translation.tr("City"), Translation.tr("Units"), Translation.tr("Also show in the bar"),
            Translation.tr("Refresh every (minutes)")],
        systemMonitor: [Translation.tr("What to show"), Translation.tr("CPU"), Translation.tr("Memory"),
            Translation.tr("Swap"), Translation.tr("CPU temperature"), Translation.tr("Disk usage"),
            Translation.tr("Network speed"), Translation.tr("History graphs")],
        media: [Translation.tr("Hide when nothing is playing")],
        favorites: [Translation.tr("Choose applications"), Translation.tr("Add an app")],
        calendar: [Translation.tr("Highlight weekends")],
        countdown: [Translation.tr("Title"), Translation.tr("Time"), Translation.tr("Leave 00:00 to count to the start of the day"),
            Translation.tr("Show hours and minutes")],
        note: [Translation.tr("Title"), Translation.tr("Note"), Translation.tr("Text")],
        pomodoro: [Translation.tr("Focus (min)"), Translation.tr("Break (min)"), Translation.tr("Play a sound when a phase ends"),
            Translation.tr("Long break (min)"), Translation.tr("Cycles before long break")]
    })
}
