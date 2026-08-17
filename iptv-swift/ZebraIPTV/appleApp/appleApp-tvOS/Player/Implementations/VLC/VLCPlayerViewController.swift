import SwiftUI
import UIKit



final class VLCPlayerViewController: UIViewController {
    var playerWrapper: VLCPlayerWrapper?
    var onRemotePress: (() -> Void)?
    var onMenuPress: (() -> Bool)?
    var shouldDeferPlayPause: (() -> Bool)?
    var isSeekBarFocusedCallback: (() -> Bool)?
    var areControlsVisibleCallback: (() -> Bool)?
    var onSeekLeft: (() -> Void)?
    var onSeekRight: (() -> Void)?

    private var videoView: UIView?
    private var firstResponderTimer: Timer?

    override func loadView() {
        
        super.loadView()

        
        view.backgroundColor = .black
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        

        let videoView = UIView()
        videoView.backgroundColor = .black
        videoView.frame = self.view.bounds
        videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        self.view.addSubview(videoView)
        self.videoView = videoView

        playerWrapper?.attach(videoSurface: videoView)
        

        
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, let videoView = self.videoView else { return }
            
            self.playerWrapper?.attach(videoSurface: videoView)
        }

        
        DispatchQueue.main.async { [weak self] in
            let result = self?.becomeFirstResponder()
            
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        videoView?.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let didBecomeFirstResponder = becomeFirstResponder()
        
        

        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            let result = self?.becomeFirstResponder()
            
        }

        
        startFirstResponderMonitoring()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        stopFirstResponderMonitoring()
    }

    deinit {
        stopFirstResponderMonitoring()
    }

    private func startFirstResponderMonitoring() {
        stopFirstResponderMonitoring()
        

        firstResponderTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }

            
            
            let areControlsVisible = self.areControlsVisibleCallback?() ?? false

            if areControlsVisible {
                
                if !self.isFirstResponder {
                    
                    let result = self.becomeFirstResponder()
                    
                }
            } else {
                
                if self.isFirstResponder {
                    
                    self.resignFirstResponder()
                }
            }
        }
    }

    private func stopFirstResponderMonitoring() {
        firstResponderTimer?.invalidate()
        firstResponderTimer = nil
        
    }

    override var canBecomeFirstResponder: Bool {
        
        return true
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        
        
        
        

        var handled = false

        for press in presses {
            

            switch press.type {
            case .playPause:
                

                let shouldDefer = shouldDeferPlayPause?() == true
                

                if shouldDefer {
                    
                    onRemotePress?()
                    
                    handled = true
                    break
                }

                
                if let wrapper = playerWrapper {
                    
                    if wrapper.playbackState.isPlaying {
                        
                        wrapper.pause()
                    } else {
                        
                        wrapper.play()
                    }
                    
                    onRemotePress?()
                    
                    handled = true
                } else {
                    
                }

            case .menu:
                
                if let onMenuPress = onMenuPress, onMenuPress() {
                    handled = true
                }

            case .select:
                
                
                

                let shouldDefer = shouldDeferPlayPause?() == true
                

                if shouldDefer {
                    
                    
                    onRemotePress?()
                    
                    handled = false
                    
                    
                    break
                }

                
                
                if let wrapper = playerWrapper {
                    
                    
                    

                    
                    if wrapper.playbackState.isPlaying {
                        
                        wrapper.pause()
                        
                    } else {
                        
                        wrapper.play()
                        
                    }

                    
                    
                    onRemotePress?()
                    

                    
                    handled = true
                    
                    
                } else {
                    
                    handled = false
                }
                

            case .upArrow, .downArrow, .leftArrow, .rightArrow:
                

                
                let isSeekBarFocused = isSeekBarFocusedCallback?() == true
                let areControlsVisible = areControlsVisibleCallback?() == true

                if !areControlsVisible {
                    
                    
                    onRemotePress?()
                    handled = true
                } else if isSeekBarFocused {
                    
                    if press.type == .leftArrow || press.type == .rightArrow {
                        
                        
                        onRemotePress?()  
                        handled = false
                    } else {
                        
                        
                        onRemotePress?()
                        handled = true
                    }
                } else {
                    
                    
                    handled = false
                }

            default:
                
                break
            }
        }

        if !handled {
            
            
            super.pressesBegan(presses, with: event)
            
        } else {
            
        }
        
    }
}
