pragma ComponentBehavior: Bound
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item {
    id: root

    signal openNowPlaying()

    property string activeSection: "all" // "all" | "repeat" | "mixes" | "playlists" | "downloads" | "queue"
    property var blendedColors: null

    readonly property var sectionTabs: [
        { key: "all", label: Translation.tr("Home"), icon: "home" },
        { key: "repeat", label: Translation.tr("On Repeat"), icon: "repeat" },
        { key: "mixes", label: Translation.tr("Mixes"), icon: "auto_awesome" },
        { key: "playlists", label: Translation.tr("Playlists"), icon: "queue_music" },
        ...(YouTubeMusic.downloads.length > 0 ? [{ key: "downloads", label: Translation.tr("Offline"), icon: "download_done" }] : []),
        { key: "queue", label: Translation.tr("Queue"), icon: "playlist_play" }
    ]

    readonly property bool inSearchMode: YouTubeMusic.searchQuery.length > 0
    readonly property bool inPlaylistMode: YouTubeMusic.openedPlaylist !== null

    Component.onCompleted: YouTubeMusic.ensureInitialized()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        // ── Top Search Bar + Account Icon ──
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 42
            Layout.minimumHeight: 42
            Layout.maximumHeight: 42
            spacing: 8

            RippleButton {
                visible: root.inPlaylistMode || root.inSearchMode
                implicitWidth: 38
                implicitHeight: 38
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: {
                    if (root.inPlaylistMode) {
                        YouTubeMusic.closePlaylist()
                    } else {
                        searchField.text = ""
                        YouTubeMusic.search("")
                    }
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: 20
                    color: Appearance.colors.colOnLayer0
                }
                StyledToolTip { text: Translation.tr("Back") }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 40
                Layout.maximumHeight: 40
                Layout.alignment: Qt.AlignVCenter
                radius: Appearance.rounding.full
                color: Appearance.colors.colLayer2
                border.width: searchField.activeFocus ? 1.5 : 1
                border.color: searchField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 6

                    MaterialSymbol {
                        text: "search"
                        iconSize: 18
                        color: searchField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    }

                    TextInput {
                        id: searchField
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        color: Appearance.colors.colOnLayer0
                        selectionColor: Appearance.colors.colSecondaryContainer
                        selectedTextColor: Appearance.colors.colOnSecondaryContainer
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.normal
                        clip: true

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Search YouTube Music...")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.normal
                            visible: searchField.text.length === 0
                        }

                        Keys.onReturnPressed: YouTubeMusic.search(searchField.text, YouTubeMusic.searchFilter)
                        Keys.onEnterPressed: YouTubeMusic.search(searchField.text, YouTubeMusic.searchFilter)
                        onTextChanged: {
                            if (text.trim().length === 0 && YouTubeMusic.searchQuery.length > 0) {
                                YouTubeMusic.search("")
                            }
                        }
                    }

                    RippleButton {
                        visible: searchField.text.length > 0
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: Appearance.rounding.full
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer3Hover
                        onClicked: {
                            searchField.text = ""
                            YouTubeMusic.search("")
                        }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 16
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }

            // Account icon button
            RippleButton {
                id: accountBtn
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: Appearance.rounding.full
                colBackground: YouTubeMusic.account?.loggedIn
                    ? Appearance.colors.colPrimaryContainer
                    : Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: accountDialog.open()

                contentItem: Item {
                    anchors.fill: parent

                    Rectangle {
                        id: accountAvatarBox
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: width / 2
                        color: "transparent"

                        layer.enabled: (YouTubeMusic.account?.avatar ?? "") !== ""
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: accountAvatarBox.width
                                height: accountAvatarBox.height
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
                            iconSize: 22
                            fill: 1
                            color: YouTubeMusic.account?.loggedIn
                                ? Appearance.colors.colOnPrimaryContainer
                                : Appearance.colors.colOnLayer0
                        }
                    }

                    Rectangle {
                        width: 10
                        height: 10
                        radius: 5
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        color: (YouTubeMusic.account?.loggedIn || YouTubeMusic.account?.hasYtmRs)
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colOutline
                        border.width: 2
                        border.color: Appearance.colors.colLayer1
                    }
                }

                StyledToolTip {
                    text: YouTubeMusic.account?.loggedIn
                        ? (YouTubeMusic.account?.name || Translation.tr("YouTube Music Account"))
                        : Translation.tr("Sign in with Google")
                }

                YtmAccountDialog {
                    id: accountDialog
                    x: accountBtn.width - width
                    y: accountBtn.height + 6
                }
            }
        }

        // ── Section Chips (when not inside a playlist) ──
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 34
            Layout.maximumHeight: 34
            visible: !root.inPlaylistMode && !root.inSearchMode
            contentWidth: chipsRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: chipsRow
                spacing: 6
                height: parent.height

                Repeater {
                    model: root.sectionTabs
                    delegate: RippleButton {
                        required property var modelData
                        readonly property bool selected: root.activeSection === modelData.key
                        implicitHeight: 32
                        implicitWidth: chipContent.implicitWidth + 20
                        buttonRadius: Appearance.rounding.full
                        colBackground: selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                        colBackgroundHover: selected ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer2Hover
                        onClicked: root.activeSection = modelData.key

                        contentItem: Row {
                            id: chipContent
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.icon
                                iconSize: 15
                                fill: selected ? 1 : 0
                                color: selected ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: selected ? Font.DemiBold : Font.Medium
                                color: selected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0
                            }
                        }
                    }
                }
            }
        }

        // ── Search Filter Chips ──
        Row {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 30
            Layout.maximumHeight: 30
            visible: root.inSearchMode && !root.inPlaylistMode
            spacing: 6

            Repeater {
                model: [
                    { key: "all", label: Translation.tr("All") },
                    { key: "songs", label: Translation.tr("Songs") },
                    { key: "playlists", label: Translation.tr("Playlists") },
                    { key: "albums", label: Translation.tr("Albums") }
                ]
                delegate: RippleButton {
                    required property var modelData
                    readonly property bool selected: YouTubeMusic.searchFilter === modelData.key
                    implicitHeight: 28
                    implicitWidth: fLabel.implicitWidth + 18
                    buttonRadius: Appearance.rounding.full
                    colBackground: selected ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                    onClicked: YouTubeMusic.search(searchField.text, modelData.key)
                    contentItem: StyledText {
                        id: fLabel
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer0
                    }
                }
            }
        }

        // ── Error / Loading banner ──
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: false
            visible: YouTubeMusic.errorMessage !== "" || YouTubeMusic.resolvingStream || YouTubeMusic.importingAuth
            implicitHeight: statusRow.implicitHeight + 12
            radius: Appearance.rounding.normal
            color: (YouTubeMusic.resolvingStream || YouTubeMusic.importingAuth)
                ? ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.4)
                : ColorUtils.transparentize(Appearance.colors.colErrorContainer ?? Appearance.colors.colLayer2, 0.3)

            RowLayout {
                id: statusRow
                anchors.fill: parent
                anchors.margins: 6
                spacing: 8

                MaterialSymbol {
                    text: YouTubeMusic.importingAuth ? "login" : (YouTubeMusic.resolvingStream ? "hourglass_top" : "info")
                    iconSize: 16
                    color: (YouTubeMusic.resolvingStream || YouTubeMusic.importingAuth) ? Appearance.colors.colPrimary : Appearance.colors.colError
                }

                StyledText {
                    Layout.fillWidth: true
                    text: YouTubeMusic.importingAuth
                        ? Translation.tr("Complete Google sign-in in the browser window...")
                        : (YouTubeMusic.resolvingStream
                            ? Translation.tr("Loading audio stream...")
                            : YouTubeMusic.errorMessage)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer0
                    wrapMode: Text.WordWrap
                }
            }
        }

        // ── Main Scrollable Content Area ──
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 120

            // 1. Playlist Detail View
            ColumnLayout {
                anchors.fill: parent
                visible: root.inPlaylistMode
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 72
                        Layout.preferredHeight: 72
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer2
                        clip: true

                        StyledImage {
                            anchors.fill: parent
                            source: YouTubeMusic.openedPlaylist?.thumbnail ?? ""
                            fillMode: Image.PreserveAspectCrop
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            Layout.fillWidth: true
                            text: YouTubeMusic.openedPlaylist?.title ?? ""
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnLayer0
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: YouTubeMusic.openedPlaylist?.subtitle ?? ""
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }

                        Row {
                            spacing: 8
                            RippleButton {
                                implicitHeight: 30
                                implicitWidth: playAllRow.implicitWidth + 18
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colPrimary
                                onClicked: YouTubeMusic.playPlaylistTracks(YouTubeMusic.openedPlaylist?.tracks ?? [], 0)
                                contentItem: Row {
                                    id: playAllRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "play_arrow"
                                        iconSize: 16
                                        fill: 1
                                        color: Appearance.colors.colOnPrimary
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Translation.tr("Play all")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnPrimary
                                    }
                                }
                            }
                        }
                    }
                }

                StyledListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    animateAppearance: false
                    model: YouTubeMusic.openedPlaylist?.tracks ?? []
                    delegate: YtmTrackRow {
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        itemData: modelData
                        isCurrent: (YouTubeMusic.currentTrack?.videoId ?? "") !== "" && YouTubeMusic.currentTrack?.videoId === modelData.videoId
                        isPlaying: YouTubeMusic.isPlaying
                        onPlayRequested: YouTubeMusic.playPlaylistTracks(YouTubeMusic.openedPlaylist?.tracks ?? [], index)
                        onQueueRequested: YouTubeMusic.enqueue(modelData)
                    }

                    StyledText {
                        anchors.centerIn: parent
                        visible: YouTubeMusic.loadingPlaylist
                        text: Translation.tr("Loading playlist...")
                        color: Appearance.colors.colSubtext
                    }
                }
            }

            // 2. Search Results View
            StyledListView {
                anchors.fill: parent
                visible: root.inSearchMode && !root.inPlaylistMode
                clip: true
                animateAppearance: false
                model: YouTubeMusic.searchResults
                delegate: YtmTrackRow {
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    itemData: modelData
                    isCurrent: (YouTubeMusic.currentTrack?.videoId ?? "") !== "" && YouTubeMusic.currentTrack?.videoId === modelData.videoId
                    isPlaying: YouTubeMusic.isPlaying
                    onPlayRequested: YouTubeMusic.playItem(modelData, YouTubeMusic.searchResults, index)
                    onQueueRequested: YouTubeMusic.enqueue(modelData)
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: YouTubeMusic.searching || (!YouTubeMusic.searching && YouTubeMusic.searchResults.length === 0)
                    text: YouTubeMusic.searching
                        ? Translation.tr("Searching YouTube Music...")
                        : Translation.tr("No results found")
                    color: Appearance.colors.colSubtext
                }
            }

            // 3. Home / Section Feed (Listen Again, Songs on Repeat, Song Mixes, Playlists, Queue)
            Flickable {
                id: feedFlick
                anchors.fill: parent
                visible: !root.inSearchMode && !root.inPlaylistMode
                contentWidth: width
                contentHeight: feedCol.implicitHeight + 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: StyledScrollBar {}

                ColumnLayout {
                    id: feedCol
                    width: feedFlick.width
                    spacing: 14

                    // ── Quick Google Sign-In prompt when signed out ──
                    RippleButton {
                        visible: root.activeSection === "all" && !(YouTubeMusic.account?.loggedIn ?? false)
                        Layout.fillWidth: true
                        implicitHeight: 46
                        buttonRadius: Appearance.rounding.normal
                        colBackground: ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.35)
                        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.15)
                        enabled: !YouTubeMusic.importingAuth
                        onClicked: YouTubeMusic.signInWithGoogle(false)

                        contentItem: RowLayout {
                            spacing: 10
                            MaterialSymbol {
                                text: "account_circle"
                                iconSize: 22
                                fill: 1
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Sign in with Google for your mixes & playlists")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer0
                                elide: Text.ElideRight
                            }
                            MaterialSymbol {
                                text: "open_in_new"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                            }
                        }
                    }

                    // ── Listen Again (Horizontal mobile shelf) ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.activeSection === "all" && YouTubeMusic.listenAgain.length > 0
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Listen again")
                                font.pixelSize: Appearance.font.pixelSize.larger
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                text: `${YouTubeMusic.listenAgain.length}`
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 146
                            contentWidth: listenAgainRow.implicitWidth
                            contentHeight: height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Row {
                                id: listenAgainRow
                                spacing: 10

                                Repeater {
                                    model: YouTubeMusic.listenAgain
                                    delegate: RippleButton {
                                        required property var modelData
                                        required property int index
                                        width: 108
                                        height: 144
                                        buttonRadius: Appearance.rounding.normal
                                        colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.5)
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        padding: 6
                                        onClicked: YouTubeMusic.playItem(modelData, YouTubeMusic.listenAgain, index)

                                        contentItem: ColumnLayout {
                                            spacing: 4
                                            Rectangle {
                                                Layout.preferredWidth: 96
                                                Layout.preferredHeight: 96
                                                Layout.alignment: Qt.AlignHCenter
                                                radius: Appearance.rounding.small
                                                color: Appearance.colors.colLayer3
                                                clip: true

                                                StyledImage {
                                                    anchors.fill: parent
                                                    source: modelData.thumbnail ?? ""
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    sourceSize.width: 192
                                                    sourceSize.height: 192
                                                }

                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 4
                                                    width: 26
                                                    height: 26
                                                    radius: 13
                                                    color: ColorUtils.transparentize("#000000", 0.35)
                                                    MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: (modelData.type === "playlist" || modelData.type === "album") ? "queue_music" : "play_arrow"
                                                        iconSize: 16
                                                        fill: 1
                                                        color: "#ffffff"
                                                    }
                                                }
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: modelData.title ?? ""
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer0
                                                elide: Text.ElideRight
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: modelData.artist ?? ""
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                color: Appearance.colors.colSubtext
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Songs on Repeat ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: (root.activeSection === "all" || root.activeSection === "repeat") && YouTubeMusic.onRepeat.length > 0
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Songs on repeat")
                                font.pixelSize: Appearance.font.pixelSize.larger
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                            }
                            RippleButton {
                                visible: root.activeSection === "all" && YouTubeMusic.onRepeat.length > 5
                                implicitHeight: 26
                                implicitWidth: seeRepeatTxt.implicitWidth + 14
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                onClicked: root.activeSection = "repeat"
                                contentItem: StyledText {
                                    id: seeRepeatTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("See all")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        Repeater {
                            model: root.activeSection === "repeat" ? YouTubeMusic.onRepeat : YouTubeMusic.onRepeat.slice(0, 6)
                            delegate: YtmTrackRow {
                                required property var modelData
                                required property int index
                                itemData: modelData
                                isCurrent: (YouTubeMusic.currentTrack?.videoId ?? "") !== "" && YouTubeMusic.currentTrack?.videoId === modelData.videoId
                                isPlaying: YouTubeMusic.isPlaying
                                onPlayRequested: YouTubeMusic.playItem(modelData, YouTubeMusic.onRepeat, index)
                                onQueueRequested: YouTubeMusic.enqueue(modelData)
                            }
                        }
                    }

                    // ── Song Mixes ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: (root.activeSection === "all" || root.activeSection === "mixes") && YouTubeMusic.mixes.length > 0
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Song mixes")
                                font.pixelSize: Appearance.font.pixelSize.larger
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                            }
                            RippleButton {
                                visible: root.activeSection === "all" && YouTubeMusic.mixes.length > 5
                                implicitHeight: 26
                                implicitWidth: seeMixesTxt.implicitWidth + 14
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                onClicked: root.activeSection = "mixes"
                                contentItem: StyledText {
                                    id: seeMixesTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("See all")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        Repeater {
                            model: root.activeSection === "mixes" ? YouTubeMusic.mixes : YouTubeMusic.mixes.slice(0, 6)
                            delegate: YtmTrackRow {
                                required property var modelData
                                required property int index
                                itemData: modelData
                                isCurrent: (YouTubeMusic.currentTrack?.videoId ?? "") !== "" && YouTubeMusic.currentTrack?.videoId === modelData.videoId
                                isPlaying: YouTubeMusic.isPlaying
                                onPlayRequested: YouTubeMusic.playItem(modelData, YouTubeMusic.mixes, index)
                                onQueueRequested: YouTubeMusic.enqueue(modelData)
                            }
                        }
                    }

                    // ── Playlists ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: (root.activeSection === "all" || root.activeSection === "playlists") && YouTubeMusic.playlists.length > 0
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Playlists")
                                font.pixelSize: Appearance.font.pixelSize.larger
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                            }
                            RippleButton {
                                visible: root.activeSection === "all" && YouTubeMusic.playlists.length > 5
                                implicitHeight: 26
                                implicitWidth: seePlTxt.implicitWidth + 14
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                onClicked: root.activeSection = "playlists"
                                contentItem: StyledText {
                                    id: seePlTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("See all")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        Repeater {
                            model: root.activeSection === "playlists" ? YouTubeMusic.playlists : YouTubeMusic.playlists.slice(0, 6)
                            delegate: YtmTrackRow {
                                required property var modelData
                                required property int index
                                itemData: modelData
                                showQueueAction: false
                                onPlayRequested: YouTubeMusic.openPlaylist(modelData)
                            }
                        }
                    }

                    // ── Offline / Local ytm-rs downloads ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.activeSection === "downloads" && YouTubeMusic.downloads.length > 0
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Offline & Downloaded")
                            font.pixelSize: Appearance.font.pixelSize.larger
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnLayer0
                        }

                        Repeater {
                            model: YouTubeMusic.downloads
                            delegate: YtmTrackRow {
                                required property var modelData
                                required property int index
                                itemData: modelData
                                isCurrent: (YouTubeMusic.currentTrack?.videoId ?? "") !== "" && YouTubeMusic.currentTrack?.videoId === modelData.videoId
                                isPlaying: YouTubeMusic.isPlaying
                                onPlayRequested: YouTubeMusic.playItem(modelData, YouTubeMusic.downloads, index)
                                onQueueRequested: YouTubeMusic.enqueue(modelData)
                            }
                        }
                    }

                    // ── Queue / Up Next ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.activeSection === "queue"
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Up Next Queue")
                            font.pixelSize: Appearance.font.pixelSize.larger
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnLayer0
                        }

                        StyledText {
                            visible: YouTubeMusic.queue.length === 0
                            text: Translation.tr("Queue is empty. Tap any song to start playing.")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.WordWrap
                        }

                        Repeater {
                            model: YouTubeMusic.queue
                            delegate: YtmTrackRow {
                                required property var modelData
                                required property int index
                                itemData: modelData
                                isCurrent: index === YouTubeMusic.queueIndex
                                isPlaying: YouTubeMusic.isPlaying
                                showQueueAction: false
                                showRemoveAction: true
                                onPlayRequested: YouTubeMusic.playQueueIndex(index)
                                onRemoveRequested: YouTubeMusic.removeFromQueue(index)
                            }
                        }
                    }

                    // Empty / loading state
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 32
                        visible: root.activeSection === "all" && YouTubeMusic.listenAgain.length === 0 && YouTubeMusic.onRepeat.length === 0 && YouTubeMusic.mixes.length === 0 && YouTubeMusic.playlists.length === 0
                        spacing: 10

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: YouTubeMusic.loadingHome ? "cloud_sync" : "library_music"
                            iconSize: 42
                            color: Appearance.colors.colSubtext
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: YouTubeMusic.loadingHome
                                ? Translation.tr("Loading YouTube Music...")
                                : Translation.tr("Search above or connect your account to load your feed.")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colSubtext
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }

        // ── Bottom Mobile-Style Mini-Player ──
        RippleButton {
            visible: YouTubeMusic.currentTrack !== null
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 62
            Layout.maximumHeight: 62
            implicitHeight: 62
            buttonRadius: Appearance.rounding.normal
            colBackground: Appearance.colors.colPrimaryContainer
            colBackgroundHover: Appearance.colors.colPrimaryContainerHover ?? Appearance.colors.colLayer2Hover
            padding: 0
            onClicked: root.openNowPlaying()

            contentItem: Item {
                anchors.fill: parent

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 3
                    color: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.8)

                    Rectangle {
                        height: parent.height
                        width: {
                            const dur = YouTubeMusic.duration > 0 ? YouTubeMusic.duration : (YouTubeMusic.currentTrack?.durationSec ?? 0)
                            if (dur <= 0) return 0
                            return parent.width * Math.max(0, Math.min(1, YouTubeMusic.position / dur))
                        }
                        color: Appearance.colors.colPrimary
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    anchors.topMargin: 3
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        Layout.alignment: Qt.AlignVCenter
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer2
                        clip: true

                        StyledImage {
                            anchors.fill: parent
                            source: YouTubeMusic.currentTrack?.thumbnail ?? ""
                            fillMode: Image.PreserveAspectCrop
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: YouTubeMusic.currentTrack?.title ?? ""
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimaryContainer
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: YouTubeMusic.currentTrack?.artist ?? ""
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.25)
                            elide: Text.ElideRight
                        }
                    }

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 36
                        implicitHeight: 36
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimary
                        onClicked: YouTubeMusic.togglePlaying()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: YouTubeMusic.isPlaying ? "pause" : "play_arrow"
                            iconSize: 20
                            fill: 1
                            color: Appearance.colors.colOnPrimary
                        }
                    }

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.full
                        colBackground: "transparent"
                        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.85)
                        onClicked: YouTubeMusic.next()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "skip_next"
                            iconSize: 20
                            fill: 1
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }
            }
        }
    }
}
