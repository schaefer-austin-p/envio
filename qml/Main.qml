import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Window 2.15
import Envio 1.0
import "platform"
import "pages"

ApplicationWindow {
    id: window
    // The starting size only, in plain pixels: a binding to Theme.px would
    // resize the window whenever the Interface size changes (#523).
    width: 360
    height: 640
    visible: true
    visibility: windowMode.visibility
    title: "Envio"
    color: appTheme.ground

    EnvioCore { id: core }
    // Fullscreen on the phone, hiding the indicator panel (#383).
    WindowMode { id: windowMode; fullscreen: core.fullscreen }
    InterfaceSize { id: interfaceSize; phoneSession: windowMode.phoneSession; percent: core.interfaceSize }
    RowsModel { id: accountsModel; kind: "accounts" }
    RowsModel { id: foldersModel; kind: "folders" }
    RowsModel { id: messagesModel; kind: "messages" }
    RowsModel { id: outboxModel; kind: "outbox" }
    RowsModel { id: suggestionsModel; kind: "suggestions" }
    RowsModel { id: searchModel; kind: "search" }

    // The saved settings are in `core` from its construction (read from the
    // file, #463), so the first frame has the saved look; the worker's event
    // confirms them. The defaults only cover a core without a file.
    Theme {
        id: appTheme
        name: core.theme !== "" ? core.theme : "carbon"
        darkMode: core.darkMode !== "" ? core.darkMode : "system"
        roundedDisplay: displayCorners.rounded
        windowVisibility: window.visibility
        // The Interface size (#523): the desktop only; a Lomiri session
        // scales through Suru's grid unit and stays at 1. The core's value
        // is 0 until the settings are known.
        interfaceScale: interfaceSize.scale
    }
    DisplayCorners {
        id: displayCorners
        windowWidth: window.width
        windowHeight: window.height
        screenWidth: Screen.width
        screenHeight: Screen.height
    }

    AppShell {
        anchors.fill: parent
        theme: appTheme
        core: core
        accounts: accountsModel
        folders: foldersModel
        messages: messagesModel
        outbox: outboxModel
        suggestions: suggestionsModel
        searchResults: searchModel
        receiveShares: true
        fullscreenAvailable: windowMode.available
        interfaceSizeAvailable: interfaceSize.available
    }

    Component.onCompleted: {
        // "envio 0.1.0 (master@0123abcdef built 2026-…Z installed 2026-…Z)";
        // an official release logs only the version (#198).
        const iso = function(ms) { return ms > 0 ? new Date(ms).toISOString() : "unknown" }
        console.info("envio " + BuildInfo.version + (BuildInfo.dev
            ? " (" + BuildInfo.source + " built " + iso(BuildInfo.built)
              + " installed " + iso(BuildInfo.installed) + ")" : ""))
        // Models first: attachModel brings each up to date from what the
        // core already sent.
        for (const model of [accountsModel, foldersModel, messagesModel, outboxModel, suggestionsModel, searchModel]) core.attachModel(model)
        core.start()
    }
}
