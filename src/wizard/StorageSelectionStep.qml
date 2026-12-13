/*
 * SPDX-License-Identifier: Apache-2.0
 * Copyright (C) 2020 Raspberry Pi Ltd
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import "../qmlcomponents"

import RpiImager

WizardStepBase {
    id: root
    
    title: qsTr("Choose the USB stick")
    subtitle: qsTr("Only removable drives are listed. Use a stick of %1 or more (USB 3, from a known brand).").arg(root.minimumLabel)
    showNextButton: true
    nextButtonText: qsTr("Erase and write")
    nextButtonAccessibleDescription: qsTr("Erase the chosen USB stick and write the chosen release to it. Tick the confirmation first.")
    // vBase Imager: a stick must be chosen AND the erase explicitly confirmed.
    // The container holds the choice of stick (upstream); this step keeps only the confirmation.
    nextButtonEnabled: !!wizardContainer && wizardContainer.selectedStorageName.length > 0 && root.eraseConfirmed

    // vBase Imager: smallest stick accepted: the release's own min_drive_size, else
    // a vBase server's. Sticks sold as "32 GB" report roughly 28.6-31 GB, so that
    // default sits just under it; a release's own figure is chosen the same way.
    readonly property real defaultMinimumDriveBytes: 28000000000
    readonly property real minimumDriveBytes: wizardContainer && wizardContainer.selectedMinDriveBytes > 0
                                              ? wizardContainer.selectedMinDriveBytes : defaultMinimumDriveBytes
    // The size people buy: 28 GB → "32 GB", 3.5 GB → "4 GB"
    readonly property string minimumLabel: {
        var sizes = [2, 4, 8, 16, 32, 64, 128, 256]
        for (var i = 0; i < sizes.length; i++) {
            if (minimumDriveBytes <= sizes[i] * 1e9) return qsTr("%1 GB").arg(sizes[i])
        }
        return qsTr("%1 GB").arg(Math.ceil(minimumDriveBytes / 1e9))
    }
    property bool eraseConfirmed: false
    property var selectedMountpoints: []
    
    // Leaving with access granted after fullDiskAccessDialog was shown.
    signal accessGranted()

    // False, asking for Full Disk Access, when macOS would refuse the write;
    // asked here so granting it (macOS reopens the app) costs little.
    function deviceAccessAllowed() {
        if (!ImageWriterSingleton.fullDiskAccessDenied())
            return true
        fullDiskAccessDialog.open()
        return false
    }

    // Forward the nextClicked signal as next() function
    // Only auto-advance if no system drive confirmation dialog is needed
    function next() {
        root.nextClicked()
    }
    
    // Conditional next function for keyboard auto-advance
    // Only auto-advance for non-system drives
    function conditionalNext() {
        // Check if current selection is a system drive
        if (dstlist.currentIndex >= 0) {
            var currentItem = dstlist.itemAtIndex(dstlist.currentIndex)
            if (currentItem && currentItem.isSystem) {
                // Don't auto-advance for system drives - let the confirmation dialog handle it
                return
            }
            
            // Fallback: check model directly when itemAtIndex returns null
            // (e.g., when using screen readers on Windows)
            if (!currentItem) {
                var model = ImageWriterSingleton.getDriveList()
                if (model && dstlist.currentIndex < model.rowCount()) {
                    var modelIndex = model.index(dstlist.currentIndex, 0)
                    if (modelIndex && modelIndex.valid) {
                        var isSystemRole = 0x107
                        var isSystem = model.data(modelIndex, isSystemRole)
                        if (isSystem) {
                            // Don't auto-advance for system drives
                            return
                        }
                    }
                }
            }
        }
        // vBase Imager: never past the erase confirmation
        if (root.nextButtonEnabled)
            root.nextClicked()
    }
    
    property alias dstlist: dstlist
    // vBase Imager: the chosen stick, confirmed or not (Next also waits for the erase confirmation)
    readonly property string chosenDevice: wizardContainer && wizardContainer.selectedStorageName.length > 0 ? wizardContainer.selectedStorageDevice : ""
    property bool hasValidStorageOptions: false
    property bool hasAnyDevices: false
    property bool hasOnlyReadOnlyDevices: false
    property string enumerationErrorMessage: ""
    
    Component.onCompleted: {
        // Register the ListView for keyboard navigation
        root.registerFocusGroup("storage_list", function(){
            return [dstlist, eraseConfirmCheck]
        }, 0)
        
        // Set the initial focus item to the ListView
        // Initial focus will automatically go to title, then first control (handled by WizardStepBase)
        
        // Initialize hasValidStorageOptions
        root.updateStorageStatus()
        root.restoreSelection()
    }

    // Back and forward rebuilds this step, while the container still holds
    // the choice and so enables Next. Show which drive that is; by device,
    // because two drives can share a name.
    function restoreSelection() {
        var c = root.wizardContainer
        if (!c || !c.selectedStorageName || !c.selectedStorageDevice || dstlist.currentIndex >= 0)
            return
        var model = dstlist.model
        for (var i = 0; model && i < model.rowCount(); i++) {
            if (model.data(model.index(i, 0), 0x101) === c.selectedStorageDevice) {
                dstlist.currentIndex = i
                return
            }
        }
    }
    
    // Watch for device removal - when selectedStorageName becomes empty, clear the currentIndex
    // This ensures that when a device is re-inserted, it won't appear highlighted but not actually selected
    Connections {
        target: root.wizardContainer
        function onSelectedStorageNameChanged() {
            if (!root.wizardContainer.selectedStorageName || root.wizardContainer.selectedStorageName.length === 0) {
                dstlist.currentIndex = -1
                root.selectedMountpoints = []
                root.eraseConfirmed = false
            }
        }
    }
    
    // Watch for drive enumeration errors from the model
    // This handles cases where the OS can't enumerate drives (permissions, driver issues, etc.)
    Connections {
        target: ImageWriterSingleton ? ImageWriterSingleton.getDriveList() : null
        function onEnumerationError(errorMessage) {
            root.enumerationErrorMessage = errorMessage || ""
            if (errorMessage) {
                console.warn("Drive enumeration error:", errorMessage)
            }
        }
    }
    
    // Removed drive list polling calls; backend handles device updates
    
    // Content
    content: [
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        
        // Error banner for drive enumeration failures
        Rectangle {
            id: enumerationErrorBanner
            objectName: "storageEnumerationErrorBanner"
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? errorBannerContent.implicitHeight + Style.spacingMedium * 2 : 0
            visible: root.enumerationErrorMessage.length > 0
            color: Style.formLabelErrorColor
            opacity: 0.9
            
            RowLayout {
                id: errorBannerContent
                anchors.fill: parent
                anchors.margins: Style.spacingMedium
                spacing: Style.spacingSmall
                
                // Warning icon
                Text {
                    text: "⚠"
                    font.pointSize: Style.fontSizeFormLabel
                    color: "white"
                }
                
                Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: qsTr("Could not list storage devices: %1").arg(root.enumerationErrorMessage)
                    font.pointSize: Style.fontSizeDescription
                    font.family: Style.fontFamily
                    color: "white"
                    wrapMode: Text.WordWrap
                }
            }
            
            Accessible.role: Accessible.AlertMessage
            Accessible.name: qsTr("Error: Could not list storage devices. %1").arg(root.enumerationErrorMessage)
        }
        
        // Storage device list fills available space
        SelectionListView {
            id: dstlist
            objectName: "storageDeviceList"
            // Backed by drive polling rather than a one-off fetch, so the
            // first card appearing is an event and not a page loading.
            announceFirstPopulation: true
            itemNoun: qsTr("storage device")
            itemNounPlural: qsTr("storage devices")
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: ImageWriterSingleton.getDriveList()
            delegate: dstdelegate
            // vBase Imager: choosing a stick must not start the erase
            keyboardAutoAdvance: false
            nextFunction: root.conditionalNext
            isItemSelectableFunction: root.isStorageItemSelectable
            accessibleName: {
                // Count only visible and selectable devices
                var selectableCount = 0
                for (var i = 0; i < dstlist.count; i++) {
                    if (root.isStorageItemSelectable(i)) {
                        selectableCount++
                    }
                }
                
                var baseName = qsTr("Storage device list")
                
                // Add item count (only selectable items)
                if (selectableCount === 0) {
                    baseName += ". " + qsTr("No devices")
                } else if (selectableCount === 1) {
                    baseName += ". " + qsTr("1 device")
                } else {
                    baseName += ". " + qsTr("%1 devices").arg(selectableCount)
                }
                
                baseName += ". " + qsTr("Use arrow keys to navigate, Enter or Space to select")
                
                // Include the status message if there are no valid options
                if (!root.hasValidStorageOptions) {
                    var statusMsg = root.getStorageStatusMessage()
                    baseName += ". " + statusMsg
                }
                return baseName
            }
            accessibleDescription: ""
            
            // Disable ListView's built-in highlight since delegate handles its own highlighting
            highlight: Item {}
            highlightFollowsCurrentItem: false
            
            onItemSelected: function(index, item) {
                if (index >= 0 && index < dstlist.count) {
                    // Try to use the delegate item if available
                    if (item && typeof item.selectDrive === "function") {
                        item.selectDrive()
                    } else {
                        // Fallback: get data directly from the model
                        // This handles cases where itemAtIndex() returns null
                        // (e.g., when using screen readers on Windows where
                        // delegates may not be instantiated)
                        root.selectDriveByIndex(index)
                    }
                }
            }
            
            onItemDoubleClicked: function(index, item) {
                // First select the item
                if (index >= 0 && index < count && item && typeof item.selectDrive === "function") {
                    item.selectDrive()
                    
                    // Then advance to next step if possible (same as pressing Return)
                    Qt.callLater(function() {
                        if (root.nextButtonEnabled) {
                            root.nextClicked()
                        }
                    })
                }
            }

            // Update storage status when device list changes
            onCountChanged: {
                root.updateStorageStatus()
                root.restoreSelection()
            }
            
            // No storage devices or no valid options message (visually hidden, for screen readers only)
            Label {
                id: noDevicesLabel
                textFormat: Text.PlainText
                anchors.fill: parent
                visible: !root.hasValidStorageOptions
                text: {
                    // Check for enumeration error first
                    if (root.enumerationErrorMessage.length > 0) {
                        return qsTr("Could not list storage devices: %1").arg(root.enumerationErrorMessage)
                    } else {
                        return qsTr("No usable USB stick found. Plug in a stick of %1 or more.").arg(root.minimumLabel)
                    }
                }
                // vBase Imager: shown, centred, so an empty list explains itself
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignBottom
                wrapMode: Text.WordWrap
                color: Style.textMetadataColor
                font.family: Style.fontFamily
                font.pointSize: Style.fontSizeDescription
                Accessible.role: Accessible.StatusBar
                Accessible.name: text
                Accessible.ignored: false
                
                // Force accessibility update when text changes
                onTextChanged: {
                    if (visible) {
                        // Briefly toggle focus to force screen reader update
                        Accessible.ignored = true
                        // Through the id, and guarded. A deferred call can
                        // outlive the label: once that happens the id reads as
                        // null, while a bare property name has no scope object
                        // left to resolve against and throws ReferenceError
                        // before anything after it runs -- which is how this
                        // announcement came to never happen at all.
                        Qt.callLater(function() {
                            if (noDevicesLabel)
                                noDevicesLabel.Accessible.ignored = false
                        })
                    }
                }
                
                // Announce when becomes visible
                onVisibleChanged: {
                    if (visible) {
                        // Small delay to ensure the text is set before announcing
                        Qt.callLater(function() {
                            if (noDevicesLabel && noDevicesLabel.visible)
                                noDevicesLabel.forceActiveFocus()
                        })
                    }
                }
            }
        }
        
        // vBase Imager: explicit erase confirmation for the chosen stick
        ColumnLayout {
            id: eraseConfirmBox
            objectName: "eraseConfirmBox"
            Layout.fillWidth: true
            Layout.topMargin: Style.spacingSmall
            spacing: Style.spacingSmall
            visible: root.wizardContainer && root.wizardContainer.selectedStorageName.length > 0
            onVisibleChanged: root.rebuildFocusOrder()

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: eraseWarningText.implicitHeight + Style.spacingSmall * 2
                radius: Style.cornerRadius(Style.radiusMd)
                color: Style.dangerSubtleColor
                border.color: Style.dangerColor
                border.width: 1
                Text {
                    id: eraseWarningText
                    anchors.fill: parent
                    anchors.margins: Style.spacingSmall
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.family: Style.fontFamilyBold
                    font.pointSize: Style.fontSizeDescription
                    color: Style.dangerForegroundColor
                    text: {
                        var mp = root.selectedMountpoints || []
                        return mp.length > 0
                            ? qsTr("Everything on %1 will be erased, including what is on %2.").arg(root.wizardContainer.selectedStorageName).arg(mp.join(", "))
                            : qsTr("Everything on %1 will be erased.").arg(root.wizardContainer.selectedStorageName)
                    }
                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: text
                }
            }

            ImCheckBox {
                id: eraseConfirmCheck
                objectName: "eraseConfirmCheck"
                Layout.fillWidth: true
                checked: root.eraseConfirmed
                text: qsTr("I understand: erase %1").arg(root.wizardContainer.selectedStorageName)
                onToggled: root.eraseConfirmed = checked
            }
        }

        // Filter controls (vBase Imager: hidden; system drives are never offered)
        RowLayout {
            Layout.fillWidth: true
            visible: false
            
            Item {
                Layout.fillWidth: true
            }
            
            ImCheckBox {
                id: filterSystemDrives
                // Named so a test can reach it: getStorageStatusMessage()
                // branches on this, and an id is not visible from outside
                // the component.
                objectName: "filterSystemDrives"
                checked: true
                text: qsTr("Exclude system drives")
                // Carries what the confirmation dialog would have said, because
                // for a screen reader user this is read instead of it.
                Accessible.description: qsTr("When checked, system drives are hidden from the list. Unchecking shows system drives, including the one this computer is running from, and writing to one of those will destroy the installed operating system.")

                onToggled: {
                    if (!checked) {
                        // Two ways past the confirmation.
                        //
                        // disableWarnings is the deployment-wide opt-out.
                        //
                        // The other is an assistive technology being attached.
                        // This dialog exists to slow down someone who has not
                        // registered what the toggle does; a screen reader has
                        // already read the label and the description above
                        // aloud, which is more than a sighted mouse user is
                        // ever shown. Interrupting the user who was told the
                        // most, to protect the one who was told the least, is
                        // the wrong way round -- so the warning lives in the
                        // description, where it is spoken, rather than behind
                        // a prompt.
                        var warningsOff = root.wizardContainer
                                       && root.wizardContainer.disableWarnings
                        if (!ConfirmationPolicy.shouldConfirm(warningsOff)) {
                            // Leave checkbox unchecked and continue showing system drives
                            dstlist.forceActiveFocus()
                        } else {
                            // Ask for stern confirmation before disabling filtering
                            confirmUnfilterPopup.open()
                        }
                    }
                }
                
                // Update storage status whenever checked state changes (from any source)
                onCheckedChanged: {
                    // Defer the update to allow the model to update first
                    Qt.callLater(root.updateStorageStatus)
                }
            }
        }
        
    }
    ]
    
    // Storage delegate component
    Component {
        id: dstdelegate
        
        Item {
            id: dstitem
            
            required property int index
            required property string device
            required property string description
            required property string size
            required property bool isUsb
            required property bool isScsi
            required property bool isReadOnly
            required property bool isSystem
            required property var mountpoints
            required property QtObject modelData
            property bool isRpiboot: modelData && typeof modelData.isRpiboot !== "undefined" ? modelData.isRpiboot : false
            property bool isFastbootStorage: modelData && typeof modelData.isFastbootStorage !== "undefined" ? modelData.isFastbootStorage : false
            property string fastbootStorageType: modelData && typeof modelData.fastbootStorageType !== "undefined" ? modelData.fastbootStorageType : ""

            // vBase Imager: only removable drives; Raspberry Pi boot-mode
            // devices never apply. Sticks under the minimum stay listed but
            // cannot be chosen.
            readonly property bool shouldHide: isSystem || isRpiboot || isFastbootStorage
            readonly property bool tooSmall: parseFloat(size) < root.minimumDriveBytes
            readonly property bool unselectable: isReadOnly || tooSmall
            
            // Accessibility properties
            Accessible.role: Accessible.ListItem
            Accessible.name: dstitem.description + ". " + ImageWriterSingleton.formatSize(parseFloat(dstitem.size)) + (dstitem.mountpoints.length > 0 ? ". " + qsTr("Mounted as %1").arg(dstitem.mountpoints.join(", ")) : "") + (dstitem.tooSmall ? ". " + qsTr("Too small: needs %1 or more").arg(root.minimumLabel) : (dstitem.isReadOnly ? ". " + qsTr("Read-only") : ""))
            Accessible.focusable: true
            Accessible.ignored: false
            Accessible.selectable: !dstitem.unselectable
            // The chosen drive, not the highlight the arrow keys move.
            Accessible.selected: root.chosenDevice !== "" && root.chosenDevice === dstitem.device
            // Switch access and voice control select by action, not by key.
            Accessible.onPressAction: dstitem.activate()

            function activate() {
                if (!dstitem.unselectable) {
                    dstlist.currentIndex = dstitem.index
                    root.selectDstItem(dstitem)
                }
            }

            // Function called by keyboard selection
            function selectDrive() {
                if (!unselectable) {
                    root.selectDstItem(dstitem)
                }
            }
            
            width: dstlist.width
            height: shouldHide ? 0 : Style.scaled(80)
            visible: !shouldHide
            
            Rectangle {
                id: dstbgrect
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                color: (dstlist.currentIndex === dstitem.index) ? Style.listViewHighlightColor :
                       (dstMouseArea.containsMouse && !dstitem.unselectable ? Style.listViewHoverRowBackgroundColor : Style.listViewRowBackgroundColor)
                radius: 0
                opacity: dstitem.unselectable ? 0.5 : 1.0
                // Unconditional: SelectionListView.qml records why the
                // conditional form fed back into the layout.
                anchors.rightMargin: Style.scrollBarWidth
                Accessible.ignored: true
                
                MouseArea {
                    id: dstMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: dstitem.unselectable ? Qt.ForbiddenCursor : Qt.PointingHandCursor
                    enabled: !dstitem.unselectable
                    
                    onClicked: dstitem.activate()
                    
                    onDoubleClicked: {
                        if (!dstitem.unselectable) {
                            // Double-click acts like pressing Return - select and advance
                            dstlist.itemDoubleClicked(dstitem.index, dstitem)
                        }
                    }
                }
                
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Style.listItemPadding
                    spacing: Style.spacingMedium
                    
                    // Storage icon
                    Image {
                        id: storageIcon
                        // vBase Imager: every listed drive is a stick
                        source: "../icons/vbase_stick_40px.svg"
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        // Rasterize vector sources at device pixel ratio to avoid aliasing/blurriness on HiDPI
                        sourceSize: Qt.size(Math.round(40 * Screen.devicePixelRatio), Math.round(40 * Screen.devicePixelRatio))
                        visible: source.toString().length > 0

                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            border.color: Style.titleSeparatorColor
                            border.width: 1
                            radius: 0
                            visible: parent.status === Image.Error
                        }
                    }
                    
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Style.spacingXXSmall
                        
                        MarqueeText {
                            text: dstitem.description
                            font.pointSize: Style.fontSizeFormLabel
                            font.family: Style.fontFamilyBold
                            font.bold: true
                            color: dstitem.unselectable ? Style.formLabelDisabledColor : Style.formLabelColor
                            Layout.fillWidth: true
                            Accessible.ignored: true
                        }
                        
                        Text {
                            textFormat: Text.PlainText
                            text: dstitem.isRpiboot ? qsTr("Ready for USB boot") : ImageWriterSingleton.formatSize(parseFloat(dstitem.size))
                            font.pointSize: Style.fontSizeDescription
                            font.family: Style.fontFamily
                            color: dstitem.unselectable ? Style.formLabelDisabledColor : Style.textDescriptionColor
                            Layout.fillWidth: true
                            Accessible.ignored: true
                        }
                        
                        MarqueeText {
                            text: dstitem.mountpoints.length > 0 ? 
                                  qsTr("Mounted as %1").arg(dstitem.mountpoints.join(", ")) : ""
                            font.pointSize: Style.fontSizeSmall
                            font.family: Style.fontFamily
                            color: dstitem.unselectable ? Style.formLabelDisabledColor : Style.textMetadataColor
                            Layout.fillWidth: true
                            visible: dstitem.mountpoints.length > 0
                            Accessible.ignored: true
                        }
                    }
                    
                    // Status: too small or read-only
                    Text {
                        text: dstitem.tooSmall ? qsTr("Too small: needs %1 or more").arg(root.minimumLabel) : qsTr("Read-only")
                        font.pointSize: Style.fontSizeDescription
                        font.family: Style.fontFamily
                        color: Style.formLabelErrorColor
                        visible: dstitem.unselectable
                        Accessible.ignored: true
                    }
                }
            }
        }
    }
    
    // Storage selection function
    function selectDstItem(dstitem) {
        if (dstitem.unselectable) {
            return
        }

        if (dstitem.isSystem) {
            // Show stern confirmation dialog requiring typing the name
            systemDriveConfirm.driveName = dstitem.description
            systemDriveConfirm.device = dstitem.device
            systemDriveConfirm.deviceSize = dstitem.size
            systemDriveConfirm.sizeStr = ImageWriterSingleton.formatSize(parseFloat(dstitem.size))
            systemDriveConfirm.mountpoints = dstitem.mountpoints
            systemDriveConfirm.open()
            return
        }

        // Fastboot storage devices use setFastbootDevice
        if (dstitem.isFastbootStorage && typeof ImageWriterSingleton.setFastbootDevice === "function") {
            ImageWriterSingleton.setFastbootDevice(dstitem.device, dstitem.size)
        } else if (dstitem.isRpiboot && typeof ImageWriterSingleton.setRpibootDevice === "function") {
            // Pass the chosen storage block-device name through to the rpiboot
            // selection.  After auto-bootstrap into fastboot mode the same
            // string drives both the flash destination and the EEPROM
            // BOOT_ORDER nibble we set post-flash; leaving it unset would
            // silently default to the eMMC.
            ImageWriterSingleton.setRpibootDevice(dstitem.device, dstitem.fastbootBlockDevice || "")
        } else {
            ImageWriterSingleton.setDst(dstitem.device, dstitem.size)
        }
        root.wizardContainer.selectedStorageDevice = dstitem.device
        // A new choice needs a new confirmation.
        root.eraseConfirmed = false
        root.selectedMountpoints = dstitem.mountpoints || []
        root.wizardContainer.selectedStorageName = dstitem.description || dstitem.device
        // Drives the org-mode branch in the Pi Connect customisation step
        // (device-identity registration vs. auth-key minting).  rpiboot
        // bootstraps into fastboot before the flash, so it counts as
        // fastboot for this purpose.
        root.wizardContainer.targetIsFastboot =
            dstitem.isFastbootStorage === true || dstitem.isRpiboot === true
        // Drop any auth key we minted for a previous target choice.
        // No-op on first selection or if the runtime token came from
        // the user-token flow.
        if (typeof ImageWriterSingleton.discardOrgMintedConnectToken === "function")
            ImageWriterSingleton.discardOrgMintedConnectToken()

        // Does not advance; Next waits for the erase confirmation
    }
    
    // Select drive by model index (used when delegate item is not available,
    // e.g., when using screen readers where itemAtIndex() returns null)
    function selectDriveByIndex(index) {
        var model = ImageWriterSingleton.getDriveList()
        if (!model || index < 0 || index >= model.rowCount()) {
            return
        }
        
        var modelIndex = model.index(index, 0)
        if (!modelIndex || !modelIndex.valid) {
            return
        }
        
        // Role values from DriveListModel (Qt::UserRole + 1, etc.)
        var deviceRole = 0x101
        var descriptionRole = 0x102
        var sizeRole = 0x103
        var isReadOnlyRole = 0x106
        var isSystemRole = 0x107
        var mountpointsRole = 0x108
        var isFastbootStorageRole = 0x10B

        var isReadOnly = model.data(modelIndex, isReadOnlyRole)
        if (isReadOnly || !root.isStorageItemSelectable(index)) {
            return  // Can't select read-only, hidden or too-small devices
        }

        var isSystem = model.data(modelIndex, isSystemRole)
        var device = model.data(modelIndex, deviceRole)
        var description = model.data(modelIndex, descriptionRole)
        var size = model.data(modelIndex, sizeRole)
        var mountpoints = model.data(modelIndex, mountpointsRole) || []
        var isFastbootStorage = model.data(modelIndex, isFastbootStorageRole) || false

        // Create a mock item object with the required properties
        var mockItem = {
            unselectable: isReadOnly,
            isSystem: isSystem,
            isFastbootStorage: isFastbootStorage,
            isRpiboot: false,
            device: device,
            description: description,
            size: size,
            mountpoints: mountpoints
        }
        
        root.selectDstItem(mockItem)
    }

    // Check if a storage item at the given index is selectable (not read-only and not hidden)
    function isStorageItemSelectable(index) {
        var model = ImageWriterSingleton.getDriveList()
        if (!model || index < 0 || index >= model.rowCount()) {
            return false
        }
        
        var sizeRole = 0x103
        var isReadOnlyRole = 0x106
        var isSystemRole = 0x107
        var isRpibootRole = 0x10A
        var isFastbootStorageRole = 0x10B
        
        var idx = model.index(index, 0)
        var isReadOnly = model.data(idx, isReadOnlyRole)
        var isSystem = model.data(idx, isSystemRole)
        
        // vBase Imager: removable, writable and at least the minimum size
        var shouldHide = isSystem || model.data(idx, isRpibootRole) || model.data(idx, isFastbootStorageRole)
        var tooSmall = parseFloat(model.data(idx, sizeRole)) < root.minimumDriveBytes
        return !isReadOnly && !shouldHide && !tooSmall
    }
    
    // Check if there are any selectable items in the list
    function hasSelectableItems() {
        var model = ImageWriterSingleton.getDriveList()
        if (!model || model.rowCount() === 0) {
            return false
        }
        
        for (var i = 0; i < model.rowCount(); i++) {
            if (isStorageItemSelectable(i)) {
                return true
            }
        }
        return false
    }
    
    // Update storage status properties for accessibility messages
    function updateStorageStatus() {
        var model = ImageWriterSingleton.getDriveList()
        root.hasValidStorageOptions = hasSelectableItems()
        root.hasAnyDevices = model && model.rowCount() > 0
        
        // Check if we only have read-only devices
        if (root.hasAnyDevices && !root.hasValidStorageOptions) {
            var isReadOnlyRole = 0x106
            var allReadOnly = true
            for (var i = 0; i < model.rowCount(); i++) {
                var idx = model.index(i, 0)
                var isReadOnly = model.data(idx, isReadOnlyRole)
                if (!isReadOnly) {
                    allReadOnly = false
                    break
                }
            }
            root.hasOnlyReadOnlyDevices = allReadOnly
        } else {
            root.hasOnlyReadOnlyDevices = false
        }
    }
    
    // Get the storage status message for accessibility
    function getStorageStatusMessage() {
        // Check for enumeration error first
        if (root.enumerationErrorMessage.length > 0) {
            return qsTr("Could not list storage devices: %1. This may be a permissions issue. Try running the application with administrator privileges.").arg(root.enumerationErrorMessage)
        }
        return qsTr("No usable USB stick found. Plug in a stick of %1 or more to continue.").arg(root.minimumLabel)
    }
    // Stern confirmation when disabling system drive filtering
    ConfirmUnfilterDialog {
        id: confirmUnfilterPopup
        objectName: "confirmUnfilterPopup"
        overlayParent: root.wizardContainer && root.wizardContainer.overlayRootRef ? root.wizardContainer.overlayRootRef : (root.Window.window ? root.Window.window.overlayRootItem : null)
        onConfirmed: {
            // user chose to disable filter; leave checkbox unchecked
            // updateStorageStatus will be called via onCheckedChanged
        }
        onCancelled: {
            // Re-enable the filter checkbox and keep system drives hidden
            filterSystemDrives.checked = true
            // updateStorageStatus will be called via onCheckedChanged
        }
        onClosed: {
            if (filterSystemDrives.checked === false) {
                dstlist.forceActiveFocus()
            } else {
                filterSystemDrives.forceActiveFocus()
            }
        }
    }

    FullDiskAccessDialog {
        id: fullDiskAccessDialog
        overlayParent: root.wizardContainer && root.wizardContainer.overlayRootRef ? root.wizardContainer.overlayRootRef : (root.Window.window ? root.Window.window.overlayRootItem : null)
        onGranted: root.accessGranted()
    }

    // Confirmation when selecting a system drive: type the exact name
    ConfirmSystemDriveDialog {
        id: systemDriveConfirm
        objectName: "systemDriveConfirmDialog"
        overlayParent: root.wizardContainer && root.wizardContainer.overlayRootRef ? root.wizardContainer.overlayRootRef : (root.Window.window ? root.Window.window.overlayRootItem : null)
        onConfirmed: {
            ImageWriterSingleton.setDst(systemDriveConfirm.device, systemDriveConfirm.deviceSize)
            root.wizardContainer.selectedStorageDevice = systemDriveConfirm.device
            root.wizardContainer.selectedStorageName = systemDriveConfirm.driveName || systemDriveConfirm.device
            root.wizardContainer.targetIsFastboot = false
            if (typeof ImageWriterSingleton.discardOrgMintedConnectToken === "function")
                ImageWriterSingleton.discardOrgMintedConnectToken()
            // Re-enable filtering after selection via confirmation path
            filterSystemDrives.checked = true
            // updateStorageStatus will be called via onCheckedChanged
            // Auto-advance after explicit confirmation on a system drive
            root.next()
        }
        onCancelled: {
            // no-op
        }
    }
} 
