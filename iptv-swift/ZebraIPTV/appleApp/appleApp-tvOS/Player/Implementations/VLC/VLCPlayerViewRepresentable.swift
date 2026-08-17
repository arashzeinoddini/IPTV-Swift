import SwiftUI


struct VLCPlayerViewRepresentable: UIViewControllerRepresentable {
    @Binding var vlcControllerRef: VLCPlayerViewController?
    let playerWrapper: VLCPlayerWrapper
    let onRemotePress: (() -> Void)?
    let onMenuPress: (() -> Bool)?
    let shouldDeferPlayPause: (() -> Bool)?
    let isSeekBarFocusedCallback: (() -> Bool)?
    let areControlsVisibleCallback: (() -> Bool)?
    let onSeekLeft: (() -> Void)?
    let onSeekRight: (() -> Void)?

    init(
        vlcControllerRef: Binding<VLCPlayerViewController?>,
        playerWrapper: VLCPlayerWrapper,
        onRemotePress: (() -> Void)? = nil,
        onMenuPress: (() -> Bool)? = nil,
        shouldDeferPlayPause: (() -> Bool)? = nil,
        isSeekBarFocusedCallback: (() -> Bool)? = nil,
        areControlsVisibleCallback: (() -> Bool)? = nil,
        onSeekLeft: (() -> Void)? = nil,
        onSeekRight: (() -> Void)? = nil
    ) {
        self._vlcControllerRef = vlcControllerRef
        self.playerWrapper = playerWrapper
        self.onRemotePress = onRemotePress
        self.onMenuPress = onMenuPress
        self.shouldDeferPlayPause = shouldDeferPlayPause
        self.isSeekBarFocusedCallback = isSeekBarFocusedCallback
        self.areControlsVisibleCallback = areControlsVisibleCallback
        self.onSeekLeft = onSeekLeft
        self.onSeekRight = onSeekRight
    }

    func makeUIViewController(context: Context) -> VLCPlayerViewController {
        
        let controller = VLCPlayerViewController()
        controller.playerWrapper = playerWrapper
        controller.onRemotePress = onRemotePress
        controller.onMenuPress = onMenuPress
        controller.shouldDeferPlayPause = shouldDeferPlayPause
        controller.isSeekBarFocusedCallback = isSeekBarFocusedCallback
        controller.areControlsVisibleCallback = areControlsVisibleCallback
        controller.onSeekLeft = onSeekLeft
        controller.onSeekRight = onSeekRight
        

        
        DispatchQueue.main.async {
            vlcControllerRef = controller
        }

        return controller
    }

    func updateUIViewController(_ uiViewController: VLCPlayerViewController, context: Context) {
        uiViewController.playerWrapper = playerWrapper
        uiViewController.onRemotePress = onRemotePress
        uiViewController.onMenuPress = onMenuPress
        uiViewController.shouldDeferPlayPause = shouldDeferPlayPause
        uiViewController.isSeekBarFocusedCallback = isSeekBarFocusedCallback
        uiViewController.areControlsVisibleCallback = areControlsVisibleCallback
        uiViewController.onSeekLeft = onSeekLeft
        uiViewController.onSeekRight = onSeekRight
    }
}
