pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

RippleButton {
    id: root

    required property var itemData
    property bool isCurrent: false
    property bool isPlaying: false
    property bool showQueueAction: true
    property bool showRemoveAction: false

    signal playRequested()
    signal queueRequested()
    signal removeRequested()

    implicitHeight: 58
    Layout.fillWidth: true
    buttonRadius: Appearance.rounding.normal
    colBackground: root.isCurrent
        ? ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.35)
        : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.55)
    colBackgroundHover: root.isCurrent
        ? ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.2)
        : Appearance.colors.colLayer2Hover
    colRipple: Appearance.colors.colLayer2Active
    padding: 8

    onClicked: root.playRequested()

    contentItem: RowLayout {
        spacing: 10

        Item {
            Layout.preferredWidth: 42
            Layout.preferredHeight: 42
            Layout.alignment: Qt.AlignVCenter

            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer3
                clip: true

                StyledImage {
                    anchors.fill: parent
                    source: root.itemData?.thumbnail ?? ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 96
                    sourceSize.height: 96
                    visible: (root.itemData?.thumbnail ?? "") !== ""
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: (root.itemData?.thumbnail ?? "") === ""
                    text: (root.itemData?.type === "playlist" || root.itemData?.type === "album") ? "queue_music" : "music_note"
                    iconSize: 20
                    color: Appearance.colors.colSubtext
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.small
                color: ColorUtils.transparentize("#000000", 0.45)
                visible: root.isCurrent
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.isPlaying ? "graphic_eq" : "pause"
                    iconSize: 20
                    fill: 1
                    color: Appearance.colors.colPrimary
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.itemData?.title ?? ""
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: root.isCurrent ? Font.DemiBold : Font.Medium
                color: root.isCurrent ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: {
                    const artist = root.itemData?.artist ?? ""
                    const dur = root.itemData?.duration ?? ""
                    if (artist && dur) return `${artist} · ${dur}`
                    return artist || dur || ((root.itemData?.type === "playlist") ? Translation.tr("Playlist") : "")
                }
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }

        RippleButton {
            visible: root.showQueueAction && Boolean(root.itemData?.videoId)
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 30
            implicitHeight: 30
            buttonRadius: Appearance.rounding.full
            colBackground: "transparent"
            colBackgroundHover: Appearance.colors.colLayer3Hover
            onClicked: root.queueRequested()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "playlist_add"
                iconSize: 18
                color: Appearance.colors.colSubtext
            }
            StyledToolTip { text: Translation.tr("Add to queue") }
        }

        RippleButton {
            visible: root.showRemoveAction
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 30
            implicitHeight: 30
            buttonRadius: Appearance.rounding.full
            colBackground: "transparent"
            colBackgroundHover: Appearance.colors.colLayer3Hover
            onClicked: root.removeRequested()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "close"
                iconSize: 16
                color: Appearance.colors.colSubtext
            }
            StyledToolTip { text: Translation.tr("Remove from queue") }
        }

        MaterialSymbol {
            visible: root.itemData?.type === "playlist" || root.itemData?.type === "album"
            Layout.alignment: Qt.AlignVCenter
            text: "chevron_right"
            iconSize: 20
            color: Appearance.colors.colSubtext
        }
    }
}
