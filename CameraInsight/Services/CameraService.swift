import AVFoundation
import UIKit
import Combine

/// Manages camera capture session and frame extraction via AVFoundation
class CameraService: NSObject, ObservableObject {
    
    @Published var previewLayer: AVCaptureVideoPreviewLayer?
    @Published var isRunning = false
    @Published var currentPosition: AVCaptureDevice.Position = .front
    @Published var currentZoomLabel: String = "1x"
    
    let captureSession = AVCaptureSession()
    private var videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    
    // Callback when a frame is ready for analysis
    var onFrameCaptured: ((UIImage) -> Void)?
    
    // Rate limiting: only pass frames at the configured interval
    private var lastCaptureTime: Date = .distantPast
    var captureInterval: TimeInterval = 5.0
    
    override init() {
        super.init()
        setupSession()
    }
    
    func setupSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            
            self.captureSession.beginConfiguration()
            self.captureSession.sessionPreset = .medium // Balance quality vs cost
            
            // Add video input — prefer triple/dual camera for 0.5x/1x/2x zoom
            guard let device = self.bestDevice(for: self.currentPosition),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.captureSession.canAddInput(input)
            else { return }
            
            self.captureSession.addInput(input)
            
            // Add video output
            self.videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "camera.output.queue"))
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            
            if self.captureSession.canAddOutput(self.videoOutput) {
                self.captureSession.addOutput(self.videoOutput)
            }
            
            // Set portrait orientation
            if let connection = self.videoOutput.connection(with: .video) {
                connection.videoOrientation = .portrait
            }
            
            self.captureSession.commitConfiguration()
            
            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: self.captureSession)
                layer.videoGravity = .resizeAspectFill
                self.previewLayer = layer
            }
        }
    }
    
    func startCapture() {
        sessionQueue.async { [weak self] in
            guard let self, !self.captureSession.isRunning else { return }
            self.captureSession.startRunning()
            DispatchQueue.main.async { self.isRunning = true }
        }
    }
    
    func stopCapture() {
        sessionQueue.async { [weak self] in
            guard let self, self.captureSession.isRunning else { return }
            self.captureSession.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
        }
    }
    
    func toggleCamera() {
        lastCaptureTime = .distantPast // force immediate capture on next frame
        let newPosition: AVCaptureDevice.Position = currentPosition == .front ? .back : .front
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.captureSession.beginConfiguration()
            
            // Remove all existing inputs and outputs
            self.captureSession.inputs.forEach { self.captureSession.removeInput($0) }
            self.captureSession.outputs.forEach { self.captureSession.removeOutput($0) }
            
            // Add new camera input — prefer multi-lens
            guard let device = self.bestDevice(for: newPosition),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.captureSession.canAddInput(input) else {
                self.captureSession.commitConfiguration()
                return
            }
            self.captureSession.addInput(input)
            
            // Re-add video output
            self.videoOutput = AVCaptureVideoDataOutput()
            self.videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "camera.output.queue"))
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            if self.captureSession.canAddOutput(self.videoOutput) {
                self.captureSession.addOutput(self.videoOutput)
            }
            
            // Set orientation
            if let connection = self.videoOutput.connection(with: .video) {
                connection.videoOrientation = .portrait
                if newPosition == .front, connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = true
                }
            }
            
            self.captureSession.commitConfiguration()
            
            DispatchQueue.main.async {
                self.currentPosition = newPosition
            }
        }
    }
    
    /// Available zoom presets for current camera
    var availableZoomLevels: [(label: String, factor: CGFloat)] {
        guard let device = currentDevice else { return [("1x", 1.0)] }
        var levels: [(String, CGFloat)] = []
        // Ultra-wide (0.5x) available on triple/dual cameras
        if device.minAvailableVideoZoomFactor <= 1.0 {
            // Check if device supports wider than 1x
            let virtualFactors = device.virtualDeviceSwitchOverVideoZoomFactors
            if !virtualFactors.isEmpty {
                levels.append(("0.5x", 1.0)) // will map to ultra-wide switch-over
            }
        }
        levels.append(("1x", virtualFactors1x))
        levels.append(("2x", virtualFactors1x * 2.0))
        return levels
    }
    
    private var virtualFactors1x: CGFloat {
        guard let device = currentDevice else { return 1.0 }
        // On multi-camera devices, 1x is typically at the first switch-over point
        let factors = device.virtualDeviceSwitchOverVideoZoomFactors
        if let first = factors.first {
            return CGFloat(truncating: first)
        }
        return 1.0
    }
    
    private var currentDevice: AVCaptureDevice? {
        (captureSession.inputs.first as? AVCaptureDeviceInput)?.device
    }
    
    /// Set zoom to a specific factor
    func setZoom(_ label: String) {
        guard let device = currentDevice else { return }
        
        let factor: CGFloat
        switch label {
        case "0.5x":
            factor = 1.0 // ultra-wide is zoom factor 1.0 on virtual device
        case "1x":
            factor = virtualFactors1x
        case "2x":
            factor = virtualFactors1x * 2.0
        default:
            factor = virtualFactors1x
        }
        
        let clamped = min(max(factor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.currentZoomLabel = label }
        } catch {
            print("Zoom error: \(error)")
        }
    }
    
    /// Pick the best multi-lens device (for 0.5x support), fallback to wide angle
    private func bestDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        // Triple camera (iPhone Pro)
        if let triple = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: position) {
            return triple
        }
        // Dual wide (iPhone 11+)
        if let dualWide = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: position) {
            return dualWide
        }
        // Dual camera
        if let dual = AVCaptureDevice.default(.builtInDualCamera, for: .video, position: position) {
            return dual
        }
        // Fallback: wide angle only (no 0.5x)
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }
    
    func checkPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastCaptureTime) >= captureInterval else { return }
        lastCaptureTime = now
        
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvImageBuffer: imageBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return }
        let uiImage = UIImage(cgImage: cgImage)
        
        onFrameCaptured?(uiImage)
    }
}
