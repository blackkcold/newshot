import Foundation

/// Build-time injection point for an optional closed Plus extension.
///
/// Public source builds compile this no-op. The official build excludes this
/// file and compiles a private adapter defining the same entry which installs
/// the closed official extension. No private module name enters public source
/// or artifacts.
@MainActor
enum PlusRuntimeEntry {
    static func install() {}
}
