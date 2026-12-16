pragma ComponentBehavior: Bound
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Popup {
    id: root

    modal: true
    dim: false
    padding: 16
    width: 340
    closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
    transformOrigin: Popup.TopRight

    property bool showManualPaste: false

    background: Rectangle {
        color: Appearance.m3colors.m3surfaceContainer
        radius: Appearance.rounding.verylarge
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
    }

    contentItem: ColumnLayout {
        width: root.width - 32
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                id: dialogAvatarBox
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                radius: width / 2
                color: Appearance.colors.colPrimaryContainer

                layer.enabled: (YouTubeMusic.account?.avatar ?? "") !== ""
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: dialogAvatarBox.width
                        height: dialogAvatarBox.height
                        radius: width / 2
                    }
                }

                StyledImage {
                    anchors.fill: parent
                    source: YouTubeMusic.account?.avatar ?? ""
                    fillMode: Image.PreserveAspectCrop
                    visible: (YouTubeMusic.account?.avatar ?? "") !== ""
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: (YouTubeMusic.account?.avatar ?? "") === ""
                    text: YouTubeMusic.account?.loggedIn ? "person" : "account_circle"
                    iconSize: 24
                    fill: 1
                    color: Appearance.colors.colOnPrimaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: YouTubeMusic.account?.loggedIn
                        ? (YouTubeMusic.account?.name || Translation.tr("YouTube Music Account"))
                        : Translation.tr("Not signed in")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (YouTubeMusic.account?.loggedIn) {
                            return YouTubeMusic.account?.handle || Translation.tr("Personalized feed active")
                        }
                        if (YouTubeMusic.account?.hasYtmRs) {
                            return Translation.tr("Using local ytm-rs home cache")
                        }
                        return Translation.tr("Sign in for Listen Again & Playlists")
                    }
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }

            RippleButton {
                implicitWidth: 32
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer2
                onClicked: YouTubeMusic.refreshHome()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "refresh"
                    iconSize: 18
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip { text: Translation.tr("Refresh feed") }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Appearance.colors.colLayer0Border
        }

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Import YouTube Music session from browser:")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { id: "firefox", label: "Firefox" },
                    { id: "chromium", label: "Chromium" },
                    { id: "chrome", label: "Chrome" },
                    { id: "brave", label: "Brave" },
                    { id: "vivaldi", label: "Vivaldi" }
                ]
                delegate: RippleButton {
                    required property var modelData
                    implicitHeight: 30
                    implicitWidth: browserLabel.implicitWidth + 20
                    buttonRadius: Appearance.rounding.full
                    enabled: !YouTubeMusic.importingAuth
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    onClicked: YouTubeMusic.importBrowserCookies(modelData.id)
                    contentItem: StyledText {
                        id: browserLabel
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 34
                buttonRadius: Appearance.rounding.normal
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.showManualPaste = !root.showManualPaste
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: root.showManualPaste ? Translation.tr("Hide cookie paste") : Translation.tr("Paste Cookie header")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                }
            }

            RippleButton {
                visible: YouTubeMusic.account?.hasCookies ?? false
                implicitHeight: 34
                implicitWidth: 88
                buttonRadius: Appearance.rounding.normal
                colBackground: Appearance.colors.colErrorContainer ?? Appearance.colors.colLayer2
                onClicked: YouTubeMusic.logout()
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Sign out")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnErrorContainer ?? Appearance.colors.colOnLayer1
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: root.showManualPaste
            spacing: 6

            StyledTextArea {
                id: cookieInput
                Layout.fillWidth: true
                Layout.preferredHeight: 80
                placeholderText: Translation.tr("Paste Cookie header or cookies.txt from music.youtube.com...")
                wrapMode: TextEdit.Wrap
            }

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 32
                buttonRadius: Appearance.rounding.normal
                colBackground: Appearance.colors.colPrimary
                onClicked: {
                    if (cookieInput.text.trim().length > 0) {
                        YouTubeMusic.saveCookiesText(cookieInput.text)
                        cookieInput.text = ""
                        root.showManualPaste = false
                    }
                }
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Save Session Cookies")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnPrimary
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: YouTubeMusic.importingAuth || YouTubeMusic.errorMessage !== ""
            text: YouTubeMusic.importingAuth
                ? Translation.tr("Connecting account...")
                : YouTubeMusic.errorMessage
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: YouTubeMusic.importingAuth ? Appearance.colors.colPrimary : Appearance.colors.colError
            wrapMode: Text.WordWrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: `mpv: ${(YouTubeMusic.account?.mpvPath ? "OK" : "Missing")} · yt-dlp: ${(YouTubeMusic.account?.ytdlpPath ? "OK" : "Missing")}`
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
            }
        }
    }
}
