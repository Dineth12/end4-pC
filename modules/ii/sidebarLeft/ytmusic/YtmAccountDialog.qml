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
    width: 310
    closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
    transformOrigin: Popup.TopRight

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
                            return YouTubeMusic.account?.handle || Translation.tr("Signed in with Google")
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

        // Primary Google Sign-In button (when signed out)
        RippleButton {
            visible: !(YouTubeMusic.account?.loggedIn ?? false)
            Layout.fillWidth: true
            implicitHeight: 40
            buttonRadius: Appearance.rounding.full
            enabled: !YouTubeMusic.importingAuth
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Appearance.colors.colPrimaryHover
            onClicked: {
                YouTubeMusic.signInWithGoogle(false)
                root.close()
            }
            contentItem: Row {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "login"
                    iconSize: 18
                    color: Appearance.colors.colOnPrimary
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Sign in with Google")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnPrimary
                }
            }
        }

        // Account actions when signed in
        RowLayout {
            visible: YouTubeMusic.account?.loggedIn ?? false
            Layout.fillWidth: true
            spacing: 8

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                enabled: !YouTubeMusic.importingAuth
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                onClicked: {
                    YouTubeMusic.signInWithGoogle(true)
                    root.close()
                }
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Switch account")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            RippleButton {
                implicitHeight: 36
                implicitWidth: 92
                buttonRadius: Appearance.rounding.full
                enabled: !YouTubeMusic.importingAuth
                colBackground: Appearance.colors.colErrorContainer ?? Appearance.colors.colLayer2
                onClicked: YouTubeMusic.logout()
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Sign out")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnErrorContainer ?? Appearance.colors.colOnLayer1
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: YouTubeMusic.importingAuth || YouTubeMusic.errorMessage !== ""
            text: YouTubeMusic.importingAuth
                ? Translation.tr("Complete sign-in in the browser window...")
                : YouTubeMusic.errorMessage
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: YouTubeMusic.importingAuth ? Appearance.colors.colPrimary : Appearance.colors.colError
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.fillWidth: true
            text: `mpv: ${(YouTubeMusic.account?.mpvPath ? "OK" : "Missing")} · yt-dlp: ${(YouTubeMusic.account?.ytdlpPath ? "OK" : "Missing")}`
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colSubtext
        }
    }
}
