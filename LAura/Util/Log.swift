import OSLog

enum Log {
    static let app = Logger(subsystem: "com.jac.LAura", category: "app")
    static let audio = Logger(subsystem: "com.jac.LAura", category: "audio")
    static let vision = Logger(subsystem: "com.jac.LAura", category: "vision")
    static let capture = Logger(subsystem: "com.jac.LAura", category: "capture")
}
