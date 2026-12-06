import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.settings.preview


// This loader is created for one instance. Rebinding a form for another clock
// or note must never write the previous instance's text back to the new one.
Loader {
    id: root
    required property string uid
    required property string widgetType
    readonly property var record: DesktopWidgets.allItems.find(item => item.uid === root.uid) ?? null
    readonly property var options: root.record ? DesktopWidgets.optionsFor(root.record) : (Config.options.background.widgets[root.widgetType] ?? {})
    readonly property var forms: ({clock: clockForm, weather: weatherForm, media: mediaForm,
        calendar: calendarForm, note: noteForm, countdown: countdownForm,
        systemMonitor: systemMonitorForm, pomodoro: pomodoroForm, favorites: favoritesForm})
    sourceComponent: root.forms[root.widgetType] ?? null

    function write(key, value) {
        if (!root.record) return;
        let old = root.options;
        for (const part of key.split(".")) old = old?.[part];
        if (value !== old) DesktopWidgets.setOption(root.uid, key, value);
    }
    function dateString(date) {
        const pad = n => n.toString().padStart(2, "0");
        return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
    }

    Component {
        id: favoritesForm
        ContentSection {
            icon: "apps"
            title: Translation.tr("Favorite applications")
            ConfigNavRow {
                objectName: "editFavoriteApps"
                buttonIcon: "apps"
                title: Translation.tr("Choose applications")
                description: Translation.tr("Selected apps also appear in the launcher.")
                onClicked: picker.open()
            }
            FavoriteAppsPicker { id: picker; objectName: "favoriteSettingsPicker" }
        }
    }

    component ClockStyleTile: SchemeTile {
        id: clockTile
        required property string styleValue
        property string current
        label: clockTile.styleValue === "digital" ? Translation.tr("Digital") : Translation.tr("Cookie")
        selected: clockTile.current === clockTile.styleValue
        frameWidth: 76
        frameHeight: 50

        StyledText {
            visible: clockTile.styleValue === "digital"
            anchors.centerIn: parent
            text: "12:30"
            font.pixelSize: 17
            font.weight: Font.DemiBold
            color: clockTile.ink
        }
        Item {
            visible: clockTile.styleValue === "cookie"
            anchors.centerIn: parent
            width: 40
            height: 40
            MaterialShape {
                anchors.fill: parent
                shape: MaterialShape.Shape.Cookie9Sided
                color: clockTile.faint
            }
            Rectangle { // Hour hand
                x: parent.width / 2 - 2
                y: parent.height / 2 - 10
                width: 4
                height: 12
                radius: 2
                color: clockTile.ink
            }
            Rectangle { // Minute hand
                x: parent.width / 2 - 1.5
                y: parent.height / 2 - 1.5
                width: 15
                height: 3
                radius: 1.5
                color: clockTile.ink
            }
        }
    }

    Component {
        id: clockForm
        ContentSection {
            id: clockDetails
            title: Translation.tr("Clock")
            description: Translation.tr("The clock on your wallpaper and lock screen")

            function stylePresent(styleName) {
                const clock = root.options;
                return (!clock.showOnlyWhenLocked && clock.style === styleName) || Config.options.background.widgets.clock.styleLocked === styleName;
            }
            readonly property bool digitalPresent: stylePresent("digital")
            readonly property bool cookiePresent: stylePresent("cookie")

            ConfigSwitch {
                buttonIcon: "lock_clock"
                text: Translation.tr("Only on the lock screen")
                autoToggle: false
                checked: root.options.showOnlyWhenLocked
                onClicked: root.write("showOnlyWhenLocked", !root.options.showOnlyWhenLocked)
            }
            ConfigRow {
                ContentSubsection {
                    visible: !root.options.showOnlyWhenLocked
                    title: Translation.tr("Style on the desktop")
                    Flow {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: ["digital", "cookie"]
                            delegate: ClockStyleTile {
                                required property string modelData
                                styleValue: modelData
                                current: root.options.style
                                onClicked: root.write("style", modelData)
                            }
                        }
                    }
                }
                ContentSubsection {
                    title: Translation.tr("Style on the lock screen")
                    Flow {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: ["digital", "cookie"]
                            delegate: ClockStyleTile {
                                required property string modelData
                                styleValue: modelData
                                current: Config.options.background.widgets.clock.styleLocked
                                onClicked: Config.options.background.widgets.clock.styleLocked = modelData
                            }
                        }
                    }
                }
            }
            ConfigSwitch {
                buttonIcon: "format_quote"
                text: Translation.tr("Show a quote under the clock")
                autoToggle: false
                checked: root.options.quote.enable
                onClicked: root.write("quote.enable", !root.options.quote.enable)
            }
            WidgetTextOption {
                visible: root.options.quote.enable
                placeholderText: Translation.tr("Quote")
                savedValue: root.options.quote.text
                onCommitted: newValue => root.write("quote.text", newValue)
            }

            ConfigExpander {
                visible: clockDetails.digitalPresent
                buttonIcon: "timer_10"
                title: Translation.tr("Digital clock look")
                description: Translation.tr("Font, size, date and layout")

                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "vertical_distribute"
                        text: Translation.tr("Vertical")
                        checked: root.options.digital.vertical
                        autoToggle: false
                        onClicked: root.write("digital.vertical", !checked)
                    }
                    ConfigSwitch {
                        buttonIcon: "animation"
                        text: Translation.tr("Animate time change")
                        checked: root.options.digital.animateChange
                        autoToggle: false
                        onClicked: root.write("digital.animateChange", !checked)
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "date_range"
                        text: Translation.tr("Show date")
                        checked: root.options.digital.showDate
                        autoToggle: false
                        onClicked: root.write("digital.showDate", !checked)
                    }
                    ConfigSwitch {
                        buttonIcon: "activity_zone"
                        text: Translation.tr("Use adaptive alignment")
                        description: Translation.tr("Aligns the date and quote to left, center or right depending on its position on the screen.")
                        checked: root.options.digital.adaptiveAlignment
                        autoToggle: false
                        onClicked: root.write("digital.adaptiveAlignment", !checked)
                    }
                }
                ConfigFontRow {
                    icon: "font_download"
                    text: Translation.tr("Font family")
                    description: Translation.tr("Width and roundness only work with some fonts, like Google Sans Flex")
                    value: root.options.digital.font.family
                    onPicked: family => root.write("digital.font.family", family)
                }
                ConfigSlider {
                    text: Translation.tr("Font weight")
                    defaultValue: 350
                    value: root.options.digital.font.weight
                    usePercentTooltip: false
                    buttonIcon: "format_bold"
                    from: 1
                    to: 1000
                    stopIndicatorValues: [350]
                    onMoved: root.write("digital.font.weight", value)
                }
                ConfigSlider {
                    text: Translation.tr("Font size")
                    defaultValue: 90
                    value: root.options.digital.font.size
                    usePercentTooltip: false
                    buttonIcon: "format_size"
                    from: 50
                    to: 700
                    stopIndicatorValues: [90]
                    onMoved: root.write("digital.font.size", value)
                }
                ConfigSlider {
                    text: Translation.tr("Font width")
                    defaultValue: 100
                    value: root.options.digital.font.width
                    usePercentTooltip: false
                    buttonIcon: "fit_width"
                    from: 25
                    to: 125
                    stopIndicatorValues: [100]
                    onMoved: root.write("digital.font.width", value)
                }
                ConfigSlider {
                    text: Translation.tr("Font roundness")
                    defaultValue: 0
                    value: root.options.digital.font.roundness
                    usePercentTooltip: false
                    buttonIcon: "line_curve"
                    from: 0
                    to: 100
                    onMoved: root.write("digital.font.roundness", value)
                }
            }

            ConfigExpander {
                visible: clockDetails.cookiePresent
                buttonIcon: "cookie"
                title: Translation.tr("Cookie clock look")
                description: Translation.tr("Dial, hands, date and shape")

                ContentSubsection {
                    title: Translation.tr("Dial style")
                    ConfigSelectionArray {
                        currentValue: root.options.cookie.dialNumberStyle
                        onSelected: newValue => {
                            root.write("cookie.dialNumberStyle", newValue);
                            if (newValue !== "dots" && newValue !== "full") {
                                root.write("cookie.hourMarks", false);
                            }
                            if (newValue === "numbers") {
                                root.write("cookie.timeIndicators", false);
                            }
                        }
                        options: [
                            { displayName: "", icon: "block", value: "none" },
                            { displayName: Translation.tr("Dots"), icon: "graph_6", value: "dots" },
                            { displayName: Translation.tr("Full"), icon: "history_toggle_off", value: "full" },
                            { displayName: Translation.tr("Numbers"), icon: "counter_1", value: "numbers" }
                        ]
                    }
                }
                ConfigRow {
                    ContentSubsection {
                        title: Translation.tr("Hour hand")
                        ConfigSelectionArray {
                            currentValue: root.options.cookie.hourHandStyle
                            onSelected: newValue => root.write("cookie.hourHandStyle", newValue)
                            options: [
                                { displayName: "", icon: "block", value: "hide" },
                                { displayName: Translation.tr("Classic"), icon: "radio", value: "classic" },
                                { displayName: Translation.tr("Hollow"), icon: "circle", value: "hollow" },
                                { displayName: Translation.tr("Fill"), icon: "eraser_size_5", value: "fill" }
                            ]
                        }
                    }
                    ContentSubsection {
                        title: Translation.tr("Second hand")
                        ConfigSelectionArray {
                            currentValue: root.options.cookie.secondHandStyle
                            onSelected: newValue => root.write("cookie.secondHandStyle", newValue)
                            options: [
                                { displayName: "", icon: "block", value: "hide" },
                                { displayName: Translation.tr("Classic"), icon: "radio", value: "classic" },
                                { displayName: Translation.tr("Line"), icon: "line_end", value: "line" },
                                { displayName: Translation.tr("Dot"), icon: "adjust", value: "dot" }
                            ]
                        }
                    }
                }
                ContentSubsection {
                    title: Translation.tr("Minute hand")
                    ConfigSelectionArray {
                        currentValue: root.options.cookie.minuteHandStyle
                        onSelected: newValue => root.write("cookie.minuteHandStyle", newValue)
                        options: [
                            { displayName: "", icon: "block", value: "hide" },
                            { displayName: Translation.tr("Classic"), icon: "radio", value: "classic" },
                            { displayName: Translation.tr("Thin"), icon: "line_end", value: "thin" },
                            { displayName: Translation.tr("Medium"), icon: "eraser_size_2", value: "medium" },
                            { displayName: Translation.tr("Bold"), icon: "eraser_size_4", value: "bold" }
                        ]
                    }
                }
                ContentSubsection {
                    title: Translation.tr("Date style")
                    ConfigSelectionArray {
                        currentValue: root.options.cookie.dateStyle
                        onSelected: newValue => root.write("cookie.dateStyle", newValue)
                        options: [
                            { displayName: "", icon: "block", value: "hide" },
                            { displayName: Translation.tr("Bubble"), icon: "bubble_chart", value: "bubble" },
                            { displayName: Translation.tr("Border"), icon: "rotate_right", value: "border" },
                            { displayName: Translation.tr("Rect"), icon: "rectangle", value: "rect" }
                        ]
                    }
                }
                ConfigSpinBox {
                    icon: "add_triangle"
                    text: Translation.tr("Sides")
                    value: root.options.cookie.sides
                    from: 0
                    to: 40
                    stepSize: 1
                    onValueChanged: root.write("cookie.sides", value)
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        enabled: root.options.cookie.dialNumberStyle === "dots" || root.options.cookie.dialNumberStyle === "full"
                        buttonIcon: "brightness_7"
                        text: Translation.tr("Hour marks")
                        description: Translation.tr("Only with the 'Dots' or 'Full' dial style")
                        checked: root.options.cookie.hourMarks

                        autoToggle: false

                        onClicked: root.write("cookie.hourMarks", !checked)
                    }
                    ConfigSwitch {
                        enabled: root.options.cookie.dialNumberStyle !== "numbers"
                        buttonIcon: "timer_10"
                        text: Translation.tr("Digits in the middle")
                        description: Translation.tr("Not available with the 'Numbers' dial style")
                        checked: root.options.cookie.timeIndicators

                        autoToggle: false

                        onClicked: root.write("cookie.timeIndicators", !checked)
                    }
                }
                ConfigSwitch {
                    buttonIcon: "autoplay"
                    text: Translation.tr("Constantly rotate")
                    description: Translation.tr("Makes the clock always rotate. This is extremely expensive (expect 50% usage on Intel UHD Graphics) and thus impractical.")
                    checked: root.options.cookie.constantlyRotate
                    autoToggle: false
                    onClicked: root.write("cookie.constantlyRotate", !checked)
                }
                ConfigSwitch {
                    buttonIcon: "airwave"
                    text: Translation.tr("Use old sine wave cookie implementation")
                    description: Translation.tr("Looks a bit softer and more consistent with different number of sides, but has less impressive morphing")
                    checked: root.options.cookie.useSineCookie
                    autoToggle: false
                    onClicked: root.write("cookie.useSineCookie", !checked)
                }
                ConfigSwitch {
                    buttonIcon: "wand_stars"
                    text: Translation.tr("Auto styling with Gemini")
                    description: Translation.tr("Uses Gemini to categorize the wallpaper then picks a preset based on it. You'll need to set Gemini API key on the left sidebar first. Images are downscaled for performance, but just to be safe, do not select wallpapers with sensitive information.")
                    checked: root.options.cookie.aiStyling
                    autoToggle: false
                    onClicked: root.write("cookie.aiStyling", !checked)
                }
            }
        }
    }

    Component {
        id: weatherForm
        ContentSection {
            title: Translation.tr("Weather")
            description: Translation.tr("Shared with the weather in the bar and on the lock screen.")

            WeatherStatusCard {}

            ContentSubsection {
                title: Translation.tr("Look")
                searchText: `${title} ${Translation.tr("Pill")} ${Translation.tr("Card with the next hours")}`
                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    SchemeTile {
                        id: pillTile
                        label: Translation.tr("Pill")
                        frameWidth: 112
                        frameHeight: 70
                        selected: root.options.style !== "card"
                        onClicked: root.write("style", "pill")
                        MaterialShape {
                            anchors.centerIn: parent
                            implicitSize: 54
                            shape: MaterialShape.Shape.Pill
                            color: pillTile.faint
                            StyledText { x: 22; y: 6; text: "10°"; font.pixelSize: 15; font.weight: Font.DemiBold; color: pillTile.ink }
                            MaterialSymbol { x: 6; y: 26; text: "partly_cloudy_day"; iconSize: 20; fill: 1; color: pillTile.ink }
                        }
                    }
                    SchemeTile {
                        id: cardTileWeather
                        label: Translation.tr("Card with the next hours")
                        frameWidth: 112
                        frameHeight: 70
                        selected: root.options.style === "card"
                        onClicked: root.write("style", "card")
                        Rectangle {
                            anchors.centerIn: parent
                            width: 92
                            height: 54
                            radius: 10
                            color: cardTileWeather.faint
                            MaterialSymbol { x: 8; y: 6; text: "partly_cloudy_day"; iconSize: 20; fill: 1; color: cardTileWeather.ink }
                            StyledText { x: 32; y: 5; text: "10°"; font.pixelSize: 16; font.weight: Font.DemiBold; color: cardTileWeather.ink }
                            Row {
                                x: 8
                                y: 34
                                spacing: 6
                                Repeater {
                                    model: 5
                                    Rectangle { width: 10; height: 12; radius: 3; color: cardTileWeather.ink; opacity: 0.6 }
                                }
                            }
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Where")
                searchText: `${title} ${Translation.tr("Automatically")} ${Translation.tr("My city")} GPS`
                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    SchemeTile {
                        id: autoPlaceTile
                        label: Translation.tr("Automatically")
                        frameWidth: 112
                        frameHeight: 70
                        selected: Config.options.bar.weather.enableGPS
                        onClicked: Config.options.bar.weather.enableGPS = true
                        MaterialSymbol { anchors.centerIn: parent; text: "my_location"; iconSize: 34; color: autoPlaceTile.ink }
                    }
                    SchemeTile {
                        id: cityPlaceTile
                        label: Translation.tr("My city")
                        frameWidth: 112
                        frameHeight: 70
                        selected: !Config.options.bar.weather.enableGPS
                        onClicked: Config.options.bar.weather.enableGPS = false
                        MaterialSymbol { anchors.centerIn: parent; text: "location_city"; iconSize: 34; color: cityPlaceTile.ink }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    wrapMode: Text.Wrap
                    text: Config.options.bar.weather.enableGPS
                        ? Translation.tr("Uses GPS (GeoClue). When it finds nothing: the last place it found, then the city below, then a guess from your IP address.")
                        : Translation.tr("Always the city below.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
            ConfigTextRow {
                icon: "location_city"
                label: Translation.tr("City")
                description: {
                    const geocoded = Weather.geocoded;
                    const city = Config.options.bar.weather.city.trim();
                    if (city.length > 0 && geocoded?.query === city) return Translation.tr("Found: %1").arg(geocoded.name);
                    return Config.options.bar.weather.enableGPS ? Translation.tr("Optional, used when the place can't be found") : Translation.tr("The weather is shown for this city");
                }
                inline: true
                wrapMode: TextEdit.NoWrap
                placeholderText: Translation.tr("e.g. Moscow")
                value: Config.options.bar.weather.city
                onValueChanged: Config.options.bar.weather.city = value
            }
            ContentSubsection {
                title: Translation.tr("Units")
                ConfigSelectionArray {
                    currentValue: Config.options.bar.weather.useUSCS
                    onSelected: newValue => Config.options.bar.weather.useUSCS = newValue
                    options: [
                        { displayName: Translation.tr("Celsius, km/h"), icon: "thermometer", value: false },
                        { displayName: Translation.tr("Fahrenheit, mph"), icon: "thermometer", value: true }
                    ]
                }
            }
            ConfigSwitch {
                buttonIcon: "toast"
                text: Translation.tr("Also show in the bar")
                description: Translation.tr("Hover it for the forecast, right-click to refresh")
                autoToggle: false
                checked: Config.options.bar.weather.enable
                onClicked: Config.options.bar.weather.enable = !Config.options.bar.weather.enable
            }
            ConfigExpander {
                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Refresh every (minutes)")
                    value: Config.options.bar.weather.fetchInterval
                    from: 5
                    to: 60
                    stepSize: 5
                    onValueChanged: Config.options.bar.weather.fetchInterval = value
                }
            }
        }
    }

    Component {
        id: systemMonitorForm
        ContentSection {
            title: Translation.tr("System monitor")
            description: Translation.tr("Live usage of your hardware. Readings refresh at the resource polling interval.")

            ContentSubsection {
                title: Translation.tr("What to show")
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 480 ? 2 : 1
                    uniformCellWidths: true
                    rowSpacing: 0
                    columnSpacing: 8
                    Repeater {
                        model: [
                            { key: "showCpu", icon: "memory", name: Translation.tr("CPU") },
                            { key: "showMemory", icon: "memory_alt", name: Translation.tr("Memory") },
                            { key: "showSwap", icon: "swap_horiz", name: Translation.tr("Swap") },
                            { key: "showTemperature", icon: "thermostat", name: Translation.tr("CPU temperature") },
                            { key: "showDisk", icon: "hard_drive", name: Translation.tr("Disk usage") },
                            { key: "showNetwork", icon: "network_check", name: Translation.tr("Network speed") }
                        ]
                        delegate: ConfigSwitch {
                            required property var modelData
                            buttonIcon: modelData.icon
                            text: modelData.name
                            autoToggle: false
                            checked: root.options[modelData.key]
                            onClicked: root.write(modelData.key, !checked)
                        }
                    }
                }
            }
            ConfigSwitch {
                buttonIcon: "monitoring"
                text: Translation.tr("History graphs")
                autoToggle: false
                checked: root.options.showGraphs
                onClicked: root.write("showGraphs", !checked)
            }
        }
    }

    Component {
        id: mediaForm
        ContentSection {
            title: Translation.tr("Media")
            description: Translation.tr("Controls the active player, like the media popup of the bar")

            ConfigSwitch {
                buttonIcon: "visibility_off"
                text: Translation.tr("Hide when nothing is playing")
                autoToggle: false
                checked: root.options.hideWhenIdle
                onClicked: root.write("hideWhenIdle", !root.options.hideWhenIdle)
            }
        }
    }

    Component {
        id: calendarForm
        ContentSection {
            title: Translation.tr("Calendar")
            description: Translation.tr("Scroll over the widget to change the month, click the title to come back")

            ConfigSwitch {
                buttonIcon: "weekend"
                text: Translation.tr("Highlight weekends")
                autoToggle: false
                checked: root.options.highlightWeekends
                onClicked: root.write("highlightWeekends", !root.options.highlightWeekends)
            }
        }
    }

    Component {
        id: countdownForm
        ContentSection {
            title: Translation.tr("Countdown")
            description: Translation.tr("Counts the days to a birthday, a trip or a deadline")

            WidgetTextOption {
                icon: "label"
                label: Translation.tr("Title")
                inline: true
                wrapMode: TextEdit.NoWrap
                placeholderText: Translation.tr("e.g. Vacation")
                savedValue: root.options.title
                onCommitted: newValue => root.write("title", newValue)
            }
            DatePickerRow {
                dateString: root.options.date
                onPicked: newDate => root.write("date", newDate)
            }
            Flow { // Date presets
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.topMargin: 6
                Layout.bottomMargin: 8
                spacing: 6
                Repeater {
                    model: [
                        { name: Translation.tr("New Year"), icon: "celebration", date: () => new Date(new Date().getFullYear() + 1, 0, 1) },
                        { name: Translation.tr("In a week"), icon: "date_range", date: () => new Date(Date.now() + 7 * 86400000) },
                        { name: Translation.tr("In a month"), icon: "calendar_month", date: () => { const d = new Date(); d.setMonth(d.getMonth() + 1); return d; } },
                        { name: Translation.tr("In 100 days"), icon: "hourglass_bottom", date: () => new Date(Date.now() + 100 * 86400000) },
                        { name: Translation.tr("Clear"), icon: "close", date: () => null }
                    ]
                    delegate: RippleButton {
                        id: presetButton
                        required property var modelData
                        implicitHeight: 34
                        leftPadding: 12
                        rightPadding: 14
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        colRipple: Appearance.colors.colSecondaryContainerActive
                        onClicked: {
                            const date = modelData.date();
                            root.write("date", date ? root.dateString(date) : "");
                        }
                        contentItem: RowLayout {
                            spacing: 6
                            MaterialSymbol {
                                text: presetButton.modelData.icon
                                iconSize: 18
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            StyledText {
                                text: presetButton.modelData.name
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }
            }
            ConfigExpander {
                description: Translation.tr("Time of day, hours and minutes left")
                RowLayout { // Time of the event
                    readonly property bool settingsSearchable: true
                    property string searchText: Translation.tr("Time")
                    property string text: Translation.tr("Time")
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.topMargin: 5
                    Layout.bottomMargin: 5
                    spacing: 12
                    ConfigIconTile {
                        icon: "schedule"
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText {
                            text: Translation.tr("Time")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Leave 00:00 to count to the start of the day")
                            wrapMode: Text.Wrap
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                    StyledSpinBox {
                        radius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer3
                        colButtonHover: Appearance.colors.colLayer3Hover
                        colButtonActive: Appearance.colors.colLayer3Active
                        from: 0
                        to: 23
                        value: root.options.hour
                        onValueChanged: if (value !== root.options.hour) root.write("hour", value)
                    }
                    StyledText {
                        text: ":"
                        font.pixelSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledSpinBox {
                        radius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer3
                        colButtonHover: Appearance.colors.colLayer3Hover
                        colButtonActive: Appearance.colors.colLayer3Active
                        from: 0
                        to: 59
                        stepSize: 5
                        value: root.options.minute
                        onValueChanged: if (value !== root.options.minute) root.write("minute", value)
                    }
                }
                ConfigSwitch {
                    buttonIcon: "schedule"
                    text: Translation.tr("Show hours and minutes")
                    description: Translation.tr("Under the number of days")
                    autoToggle: false
                    checked: root.options.showHours
                    onClicked: root.write("showHours", !root.options.showHours)
                }
            }
        }
    }

    Component {
        id: noteForm
        ContentSection {
            title: Translation.tr("Note")
            description: Translation.tr("You can also edit it on the desktop with the pencil button")

            WidgetTextOption {
                icon: "title"
                label: Translation.tr("Title")
                inline: true
                wrapMode: TextEdit.NoWrap
                placeholderText: Translation.tr("Note")
                savedValue: root.options.title
                onCommitted: newValue => root.write("title", newValue)
            }
            WidgetTextOption {
                icon: "notes"
                label: Translation.tr("Text")
                placeholderText: Translation.tr("Write something to remember...")
                savedValue: root.options.text
                onCommitted: newValue => root.write("text", newValue)
                fieldMinimumHeight: 96
            }
        }
    }

    Component {
        id: pomodoroForm
        ContentSection {
            title: Translation.tr("Pomodoro")
            description: Translation.tr("Shares its timer with the pomodoro in the right sidebar. Before a period starts you can also change its length on the widget.")

            ConfigRow {
                uniform: true
                ConfigSpinBox {
                    icon: "target"
                    text: Translation.tr("Focus (min)")
                    value: Math.round(Config.options.time.pomodoro.focus / 60)
                    from: 1
                    to: 180
                    stepSize: 5
                    onValueChanged: Config.options.time.pomodoro.focus = value * 60
                }
                ConfigSpinBox {
                    icon: "coffee"
                    text: Translation.tr("Break (min)")
                    value: Math.round(Config.options.time.pomodoro.breakTime / 60)
                    from: 1
                    to: 60
                    stepSize: 1
                    onValueChanged: Config.options.time.pomodoro.breakTime = value * 60
                }
            }
            ConfigSwitch {
                buttonIcon: "notification_sound"
                text: Translation.tr("Play a sound when a phase ends")
                autoToggle: false
                checked: Config.options.sounds.pomodoro
                onClicked: Config.options.sounds.pomodoro = !Config.options.sounds.pomodoro
            }
            ConfigExpander {
                description: Translation.tr("Long breaks and how often they come")
                ConfigSpinBox {
                    icon: "self_improvement"
                    text: Translation.tr("Long break (min)")
                    value: Math.round(Config.options.time.pomodoro.longBreak / 60)
                    from: 1
                    to: 120
                    stepSize: 5
                    onValueChanged: Config.options.time.pomodoro.longBreak = value * 60
                }
                ConfigSpinBox {
                    icon: "repeat"
                    text: Translation.tr("Cycles before long break")
                    value: Config.options.time.pomodoro.cyclesBeforeLongBreak
                    from: 1
                    to: 12
                    stepSize: 1
                    onValueChanged: Config.options.time.pomodoro.cyclesBeforeLongBreak = value
                }
            }
        }
    }

}
