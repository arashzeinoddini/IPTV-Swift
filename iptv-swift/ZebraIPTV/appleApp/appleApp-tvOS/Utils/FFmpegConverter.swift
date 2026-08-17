import Foundation
import AVFoundation

class FFmpegConverter {
    
    static func convertToH264(
        inputURL: URL,
        outputURL: URL,
        progressCallback: ((Double) -> Void)? = nil
    ) async throws -> URL {
        
        
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            throw NSError(domain: "FFmpegConverter", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Input file does not exist: \(inputURL.path)"
            ])
        }
        
        let ffmpegPath = findFFmpegPath()
        guard let ffmpeg = ffmpegPath else {
            throw NSError(domain: "FFmpegConverter", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "FFmpeg not found. Please install FFmpeg-Kit via CocoaPods or SPM."
            ])
        }
        
        let arguments = buildFFmpegArguments(
            inputPath: inputURL.path,
            outputPath: outputURL.path
        )
        
        
        
        return try await executeFFmpeg(
            ffmpegPath: ffmpeg,
            arguments: arguments,
            progressCallback: progressCallback
        )
    }
    
    private static func findFFmpegPath() -> String? {
        if let bundlePath = Bundle.main.path(forResource: "ffmpeg", ofType: nil) {
            return bundlePath
        }
        
        if let frameworkPath = Bundle.main.path(forResource: "FFmpegKit", ofType: "framework") {
            let ffmpegPath = (frameworkPath as NSString).appendingPathComponent("ffmpeg")
            if FileManager.default.fileExists(atPath: ffmpegPath) {
                return ffmpegPath
            }
        }
        
        return nil
    }
    
    private static func buildFFmpegArguments(inputPath: String, outputPath: String) -> [String] {
        var args: [String] = []
        
        args.append("-i")
        args.append(inputPath)
        
        args.append("-c:v")
        args.append("libx264")
        
        args.append("-preset")
        args.append("medium")
        
        args.append("-crf")
        args.append("23")
        
        args.append("-c:a")
        args.append("aac")
        
        args.append("-b:a")
        args.append("128k")
        
        args.append("-movflags")
        args.append("+faststart")
        
        args.append("-y")
        
        args.append(outputPath)
        
        return args
    }
    
    private static func executeFFmpeg(
        ffmpegPath: String,
        arguments: [String],
        progressCallback: ((Double) -> Void)? = nil
    ) async throws -> URL {
        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ffmpegPath)
            process.arguments = arguments
            
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            
            var outputData = Data()
            var progressTask: Task<Void, Never>?
            
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty {
                    outputData.append(data)
                    
                    if let output = String(data: data, encoding: .utf8) {
                        if let progress = parseProgress(from: output) {
                            Task { @MainActor in
                                progressCallback?(progress)
                            }
                        }
                    }
                }
            }
            
            process.terminationHandler = { process in
                pipe.fileHandleForReading.readabilityHandler = nil
                progressTask?.cancel()
                
                if process.terminationStatus == 0 {
                    let outputPath = arguments.last!
                    continuation.resume(returning: URL(fileURLWithPath: outputPath))
                } else {
                    let errorOutput = String(data: outputData, encoding: .utf8) ?? "Unknown error"
                    continuation.resume(throwing: NSError(
                        domain: "FFmpegConverter",
                        code: Int(process.terminationStatus),
                        userInfo: [
                            NSLocalizedDescriptionKey: "FFmpeg conversion failed: \(errorOutput)"
                        ]
                    ))
                }
            }
            
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
    
    private static func parseProgress(from output: String) -> Double? {
        let lines = output.components(separatedBy: .newlines)
        for line in lines {
            if line.contains("time=") {
                let timePattern = #"time=(\d{2}):(\d{2}):(\d{2})\.(\d{2})"#
                if let regex = try? NSRegularExpression(pattern: timePattern, options: []),
                   let match = regex.firstMatch(in: line, options: [], range: NSRange(location: 0, length: line.utf16.count)) {
                    
                    let hours = Int((line as NSString).substring(with: match.range(at: 1))) ?? 0
                    let minutes = Int((line as NSString).substring(with: match.range(at: 2))) ?? 0
                    let seconds = Int((line as NSString).substring(with: match.range(at: 3))) ?? 0
                    let centiseconds = Int((line as NSString).substring(with: match.range(at: 4))) ?? 0
                    
                    let totalSeconds = Double(hours * 3600 + minutes * 60 + seconds) + Double(centiseconds) / 100.0
                    
                    return totalSeconds
                }
            }
        }
        return nil
    }
}

#if canImport(FFmpegKit)
import FFmpegKit

class FFmpegKitConverter {
    
    static func convertToH264(
        inputURL: URL,
        outputURL: URL,
        progressCallback: ((Double) -> Void)? = nil
    ) async throws -> URL {
        
        
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            throw NSError(domain: "FFmpegKitConverter", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Input file does not exist: \(inputURL.path)"
            ])
        }
        
        let arguments = buildFFmpegArguments(
            inputPath: inputURL.path,
            outputPath: outputURL.path
        )
        
        
        
        return try await executeFFmpegKit(
            arguments: arguments,
            outputURL: outputURL,
            progressCallback: progressCallback
        )
    }
    
    private static func buildFFmpegArguments(inputPath: String, outputPath: String) -> [String] {
        var args: [String] = []
        
        args.append("-i")
        args.append(inputPath)
        
        args.append("-c:v")
        args.append("libx264")
        
        args.append("-preset")
        args.append("medium")
        
        args.append("-crf")
        args.append("23")
        
        args.append("-c:a")
        args.append("aac")
        
        args.append("-b:a")
        args.append("128k")
        
        args.append("-movflags")
        args.append("+faststart")
        
        args.append("-y")
        
        args.append(outputPath)
        
        return args
    }
    
    private static func executeFFmpegKit(
        arguments: [String],
        outputURL: URL,
        progressCallback: ((Double) -> Void)? = nil
    ) async throws -> URL {
        return try await withCheckedThrowingContinuation { continuation in
            let session = FFmpegKit.executeAsync(withArguments: arguments) { session in
                guard let session = session else {
                    continuation.resume(throwing: NSError(
                        domain: "FFmpegKitConverter",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "FFmpeg session is nil"]
                    ))
                    return
                }
                
                let returnCode = session.getReturnCode()
                
                if ReturnCode.isSuccess(returnCode) {
                    continuation.resume(returning: outputURL)
                } else {
                    let failureStackTrace = session.getFailureStackTrace()
                    let output = session.getOutput()
                    let errorMessage = failureStackTrace ?? output ?? "Unknown error"
                    
                    continuation.resume(throwing: NSError(
                        domain: "FFmpegKitConverter",
                        code: returnCode?.getValue() ?? -1,
                        userInfo: [
                            NSLocalizedDescriptionKey: "FFmpeg conversion failed: \(errorMessage)"
                        ]
                    ))
                }
            } withLogCallback: { log in
                guard let log = log else { return }
                let message = log.getMessage()
                
                if let progress = parseProgress(from: message) {
                    Task { @MainActor in
                        progressCallback?(progress)
                    }
                }
            } withStatisticsCallback: { statistics in
                guard let stats = statistics else { return }
                
                let time = stats.getTime()
                let duration = stats.getDuration()
                
                if duration > 0 {
                    let progress = Double(time) / Double(duration)
                    Task { @MainActor in
                        progressCallback?(min(progress, 1.0))
                    }
                }
            }
            
            if session == nil {
                continuation.resume(throwing: NSError(
                    domain: "FFmpegKitConverter",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to start FFmpeg session"]
                ))
            }
        }
    }
    
    private static func parseProgress(from output: String) -> Double? {
        if output.contains("time=") {
            let timePattern = #"time=(\d{2}):(\d{2}):(\d{2})\.(\d{2})"#
            if let regex = try? NSRegularExpression(pattern: timePattern, options: []),
               let match = regex.firstMatch(in: output, options: [], range: NSRange(location: 0, length: output.utf16.count)) {
                
                let hours = Int((output as NSString).substring(with: match.range(at: 1))) ?? 0
                let minutes = Int((output as NSString).substring(with: match.range(at: 2))) ?? 0
                let seconds = Int((output as NSString).substring(with: match.range(at: 3))) ?? 0
                let centiseconds = Int((output as NSString).substring(with: match.range(at: 4))) ?? 0
                
                let totalSeconds = Double(hours * 3600 + minutes * 60 + seconds) + Double(centiseconds) / 100.0
                
                return totalSeconds
            }
        }
        return nil
    }
}
#endif
