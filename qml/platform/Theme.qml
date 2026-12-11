import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Window 2.15

// The app's colour roles (docs/10-design.md, "Colour roles"), following
// the system's light/dark switch live. On Ubuntu Touch Suru answers
// (ut/SystemColours.qml); where Suru is missing (desktop) the load fails
// and the palette's window lightness decides. A Control, as Qt 5's Item
// has no palette.
Control {
    id: root
    visible: false

    // Settings, bound from EnvioCore in Main.qml: "carbon" or "airmail",
    // and "system", "light" or "dark".
    property string name: "carbon"
    property string darkMode: "system"
    // Sheets and dialogs showing now (Sheet and AppDialog count themselves):
    // the keyboard shortcuts stay off while any is up.
    property int popupsUp: 0
    readonly property bool airmail: name === "airmail"

    readonly property color systemWindow: loader.item ? loader.item.windowColour : palette.window
    // The system's switch. Only tests assign it: an assignment breaks the
    // binding to the system.
    property bool systemDark: systemWindow.hslLightness < 0.5
    readonly property bool dark: darkMode === "system" ? systemDark : darkMode === "dark"

    // Fonts ship once, inside the app (qrc from third_party/fonts, all OFL, licences included); Ubuntu is the
    // fallback while one is missing.
    readonly property string fontUi: ui.name !== "" ? ui.name : "Ubuntu"
    readonly property string fontMono: mono.name !== "" ? mono.name : "Ubuntu Mono"
    // Titles: Lora in Airmail, IBM Plex Mono in Carbon.
    readonly property string fontTitle: airmail ? (lora.name !== "" ? lora.name : "Ubuntu") : fontMono
    // Hosts, link parts and the certificate fingerprint: mono in both themes,
    // so look-alike characters (I/l, 0/O, rn/m) stay distinct where a real
    // address is shown. Pages read this, never fontMono (qml-lint).
    readonly property string fontAddress: fontMono
    // Small labels, meta, dates and sizes: mono in Carbon, Inter in Airmail.
    readonly property string fontLabel: airmail ? fontUi : fontMono
    // Reading and writing text (reader body, compose body, quote): Inter in
    // Carbon, Lora in Airmail (Inter while Lora fails to load).
    readonly property string fontBody: airmail ? (lora.name !== "" ? lora.name : fontUi) : fontUi
    readonly property real bodySize: fpx(16)
    readonly property real bodyLineHeight: airmail ? 1.6 : 1.0
    // Section labels ("ATTACHMENTS"): separate fields, as a QML font has no
    // case or spacing in a value of its own.
    readonly property string eyebrowFamily: airmail ? fontUi : fontMono
    readonly property real eyebrowSize: airmail ? fpx(12) : fpx(11)
    readonly property int eyebrowWeight: airmail ? Font.DemiBold : Font.Normal
    readonly property bool eyebrowCaps: true
    readonly property real eyebrowSpacing: airmail ? px(1.2) : px(0.6)

    // Grid unit in px: Suru's on Ubuntu Touch, 8 elsewhere.
    readonly property real gridUnit: grid.item ? grid.item.px : 8
    // The interface size (#523): 1 is today's look. Only a desktop session
    // ever sets it (Lomiri scales through Suru's grid unit and keeps 1), so
    // every size the app draws follows it live.
    property real interfaceScale: 1
    // Every length goes through one of these three, never a bare number:
    // gu(n) n grid units (Suru's on the phone), px(n) n logical px (the
    // spacing of the boards, drawn at scale 1), fpx(n) a font pixel size.
    // Plain numbers stay only for 0, 1 px hairlines and borders (they must
    // stay crisp), and what is no length: opacity, durations, counts,
    // ratios, angles (tools/ci/qml-lint.pl refuses a bare number in a length
    // binding). interfaceScale is not a Qt scale factor: lengths handed to
    // Rust (the reader's body width) already carry it. The mail's own px and
    // pt font sizes follow it in the core: it knows the setting (percent),
    // envio-mime's fontsize pass fits sizes in layout px, with the cap from
    // the body width divided by the scale, and then multiplies them by it
    // (RenderOptions.font_scale_percent). The sizes Qt gives headings,
    // `big`, `small` and keywords are multiples of the reader's default
    // font (bodySize), which carries the scale already. A change of the
    // scale moves the body width, which makes the reader render again.
    function gu(n) { return Math.round(n * gridUnit * interfaceScale) }
    function px(n) { return n * interfaceScale }
    function fpx(n) { return Math.round(n * interfaceScale) }
    // The least height of anything tappable (at least 44 px).
    readonly property real touch: Math.max(px(44), gu(6))
    // Icon sizes: the regular one (buttons, bars) and the small one (inside
    // a row, a chip or a banner).
    readonly property real iconSize: gu(3)
    readonly property real iconSmall: gu(2)
    readonly property real iconButton: gu(2.5)

    // Top bar (boards): a touch-high button row under 12 px of padding, no
    // hairline. Titles: Carbon 20 mono, Airmail 26 Lora, both semibold; the
    // compose bar's are 18 and 22.
    readonly property real barPadTop: gu(1.5)
    readonly property real barHeight: touch + barPadTop
    readonly property font barTitleFont: Qt.font({ "family": fontTitle, "pixelSize": airmail ? fpx(26) : fpx(20),
                                                   "weight": Font.DemiBold })
    readonly property font barTitleCompactFont: Qt.font({ "family": fontTitle, "pixelSize": airmail ? fpx(22) : fpx(18),
                                                          "weight": Font.DemiBold })

    // Shapes (boards: airmail-prompts, airmail-compose, carbon-*). Carbon
    // keeps what the components drew before; Airmail's controls are pills.
    // Buttons: 52 px high in both themes at gu 8. The Toast is a pill in
    // Airmail by its own height / 2 (it is touch + gu(1) high).
    readonly property real controlHeight: airmail ? Math.max(touch, px(52)) : gu(6.5)
    readonly property real controlRadius: airmail ? controlHeight / 2 : gu(1)
    // A pill drawn 44 px high (the compose bar's Send); Airmail's is round.
    readonly property real compactControlHeight: px(44)
    readonly property real compactControlRadius: airmail ? compactControlHeight / 2 : gu(1)
    // The pinned footer (PageFooter, board): 10 px above its button, 16 below.
    readonly property real footerPadTop: px(10)
    readonly property real footerPadBottom: px(16)
    // A button's label: Inter 15 semibold in Airmail, as before in Carbon.
    readonly property font controlFont: Qt.font({ "family": fontLabel, "pixelSize": fpx(15),
                                                  "weight": airmail ? Font.DemiBold : Font.Medium })
    readonly property real fieldRadius: airmail ? px(10) : gu(1)
    // Chip is an underline tab in Airmail (no rounded box), so the Carbon
    // value stays; the board's 16 is the recipient chip, already a pill.
    readonly property real chipRadius: px(6)
    readonly property real dialogRadius: airmail ? px(20) : gu(1.5)
    readonly property real sheetRadius: airmail ? px(20) : gu(2)
    // Airmail's red and blue ring around every page, Sheet and dialog: its
    // band is frameInset wide between the outer and inner radius (the inner
    // one is the visible corner of a Sheet or dialog). Carbon has none.
    readonly property real frameInset: airmail ? px(10) : 0
    // The ring's outer radius at the bottom corners, which meet the phone's
    // rounded display corners. Main binds roundedDisplay from DisplayCorners
    // (Lomiri session, window covers the screen); square otherwise.
    property bool roundedDisplay: false
    readonly property real frameOuterRadius: airmail && roundedDisplay ? px(30) : 0
    // The window's visibility, bound from Main (#81). Fullscreen hides the
    // indicator panel, so the top corners meet the display's rounded ones
    // too; otherwise the top edge meets the system bar (indicator or title
    // bar), straight, and the top corners stay square.
    property int windowVisibility: Window.AutomaticVisibility
    readonly property bool fullscreen: windowVisibility === Window.FullScreen
    readonly property real frameTopOuterRadius: fullscreen ? frameOuterRadius : 0
    readonly property real frameInnerRadius: airmail ? px(20) : 0
    // Cards (a found-at-host card, the reader's body card) and popup menus.
    readonly property real cardRadius: airmail ? px(10) : gu(1)
    readonly property real menuRadius: airmail ? px(10) : gu(1.5)
    // The theme choice cards in Settings.
    readonly property real optionRadius: airmail ? px(10) : px(6)
    // The selection box in a message row (the unread dot is a circle).
    readonly property real checkRadius: px(4)
    // Avatars: circles in Carbon, a small-cornered square in Airmail.
    function avatarRadius(size) { return airmail ? px(4) : size / 2 }
    // Carbon's avatar circle; Airmail's perforated stamp is 40 x 48 (boards).
    readonly property real avatarSize: gu(5.5)
    readonly property real stampWidth: px(40)
    readonly property real stampHeight: px(48)
    // The initials in an avatar: 17 px in a stamp, 34% of the circle in Carbon.
    function stampInitialSize(size) { return airmail ? fpx(17) : size * 0.34 }
    // Airmail's stamp stands in for the unread dot; unread rows are semibold.
    readonly property bool showUnreadDot: !airmail
    readonly property int unreadWeight: Font.DemiBold

    readonly property var roles: ({
        "carbon": {
            "light": { "ground": "#F8F6F1", "surface": "#FFFFFF", "text": "#1E2A38", "heading": "#1E2A38",
                       "secondary": "#5A5D62", "hairline": "#DAD7CE", "rowRule": "#E4E1D8", "field": "#C9C6BD", "accent": "#B8342C",
                       "primary": "#1E2A38", "primaryText": "#F8F6F1", "tintA": "#F4E3E1", "tintB": "#E3E6EA",
                       "selected": "#ECE9E1", "hover": "#F3F1EA", "scrim": Qt.rgba(30 / 255, 42 / 255, 56 / 255, 0.45),
                       "chevron": "#5A5D62", "chevronBlue": "#5A5D62",
                       "toastShadow": Qt.rgba(30 / 255, 42 / 255, 56 / 255, 0.3) },
            "dark":  { "ground": "#15181D", "surface": "#1F242B", "text": "#E8E5DE", "heading": "#E8E5DE",
                       "secondary": "#A2A5AA", "hairline": "#2E343C", "rowRule": "#262B32", "field": "#3A4049", "accent": "#E36A60",
                       "primary": "#E8E5DE", "primaryText": "#15181D", "tintA": "#3A2526", "tintB": "#26303B",
                       "selected": "#232932", "hover": "#1B2027", "scrim": Qt.rgba(0, 0, 0, 0.55),
                       "chevron": "#A2A5AA", "chevronBlue": "#A2A5AA",
                       "toastShadow": Qt.rgba(0, 0, 0, 0.5) }
        },
        "airmail": {
            "light": { "ground": "#FBF8F1", "surface": "#FFFFFF", "text": "#22303F", "heading": "#1F3A5F",
                       "secondary": "#5D6A78", "hairline": "#DDD5C4", "rowRule": "#EAE3D3", "field": "#CFC6B1", "accent": "#B23A33",
                       "primary": "#1F3A5F", "primaryText": "#FBF8F1", "tintA": "#F3E2DF", "tintB": "#E0E7F0",
                       "selected": "#F1EADB", "hover": "#F7F2E8", "scrim": Qt.rgba(34 / 255, 48 / 255, 63 / 255, 0.45),
                       "chevron": "#B23A33", "chevronBlue": "#1F3A5F",
                       "toastShadow": Qt.rgba(34 / 255, 48 / 255, 63 / 255, 0.3) },
            "dark":  { "ground": "#141C27", "surface": "#1C2633", "text": "#ECE5D6", "heading": "#A9C1E3",
                       "secondary": "#A3AEBB", "hairline": "#2C3747", "rowRule": "#222C3A", "field": "#3A475A", "accent": "#E58C84",
                       "primary": "#A9C1E3", "primaryText": "#141C27", "tintA": "#3A2427", "tintB": "#1F2D42",
                       "selected": "#1F2A38", "hover": "#18222E", "scrim": Qt.rgba(0, 0, 0, 0.55),
                       "chevron": "#C4473F", "chevronBlue": "#5B7FB3",
                       "toastShadow": Qt.rgba(0, 0, 0, 0.5) }
        }
    })
    readonly property var current: roles[airmail ? "airmail" : "carbon"][dark ? "dark" : "light"]

    readonly property color ground: current.ground
    readonly property color surface: current.surface
    readonly property color text: current.text
    readonly property color heading: current.heading
    readonly property color secondary: current.secondary
    readonly property color hairline: current.hairline
    // The rule between list rows: lighter than hairline (design audit R9).
    readonly property color rowRule: current.rowRule
    readonly property color field: current.field
    readonly property color accent: current.accent
    // Links in a message body: no board shows one, so Carbon takes accent and
    // Airmail its heading blue (readable on the dark ground too).
    readonly property color link: airmail ? heading : accent
    // The paper card: mail that sets its own colours assumes a white page,
    // so the reader draws it on the light theme's surface in both themes,
    // with the light theme's text and link. In light mode these equal
    // surface, text and link.
    readonly property var paperRoles: roles[airmail ? "airmail" : "carbon"].light
    readonly property color paper: paperRoles.surface
    readonly property color paperText: paperRoles.text
    readonly property color paperLink: airmail ? roles.airmail.light.heading : roles.carbon.light.accent
    readonly property color primary: current.primary
    readonly property color primaryText: current.primaryText
    // The toast pill (carbon-two-pane board: #1E2A38 on #F8F6F1, shadow
    // 0 6px 20px rgba(30,42,56,.3)). The reading boards' inline toast uses
    // the same fill and text, so both looks and modes take the inverted
    // primary roles; only the shadow has its own role.
    readonly property color toastFill: primary
    readonly property color toastText: primaryText
    readonly property color toastShadow: current.toastShadow
    // The board's 28 px from the window's bottom edge.
    readonly property real toastBottomMargin: gu(3.5)
    // Carbon: the board's 8 px; Airmail rounds the pill fully (height / 2).
    readonly property real toastRadius: gu(1)
    readonly property color tintA: current.tintA
    readonly property color tintB: current.tintB
    readonly property color selected: current.selected
    // The list row under the mouse (desktop, two panes).
    readonly property color hover: current.hover
    readonly property color scrim: current.scrim
    // Airmail's red and blue border; in Carbon the disclosure chevron.
    readonly property color chevron: current.chevron
    readonly property color chevronBlue: current.chevronBlue

    FontLoader { id: ui; source: "../../third_party/fonts/Inter/Inter-Regular.ttf" }
    FontLoader { source: "../../third_party/fonts/Inter/Inter-Medium.ttf" }
    FontLoader { source: "../../third_party/fonts/Inter/Inter-SemiBold.ttf" }
    FontLoader { id: mono; source: "../../third_party/fonts/IBMPlexMono/IBMPlexMono-Regular.ttf" }
    FontLoader { source: "../../third_party/fonts/IBMPlexMono/IBMPlexMono-Medium.ttf" }
    FontLoader { source: "../../third_party/fonts/IBMPlexMono/IBMPlexMono-SemiBold.ttf" }
    FontLoader { id: lora; source: "../../third_party/fonts/Lora/Lora-Regular.ttf" }
    FontLoader { source: "../../third_party/fonts/Lora/Lora-SemiBold.ttf" }

    Loader {
        id: loader
        source: "ut/SystemColours.qml"
    }
    Loader { id: grid; source: "ut/GridUnit.qml" }
}
