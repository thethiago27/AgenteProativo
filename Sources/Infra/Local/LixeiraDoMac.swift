import Aplicacao
import Foundation

/// A Lixeira do Finder: o que vai para lá aparece nela e dá para pôr de volta.
public struct LixeiraDoMac: Lixeira {
    public init() {}

    public func mover(_ arquivo: URL) throws {
        #if os(macOS)
        try FileManager.default.trashItem(at: arquivo, resultingItemURL: nil)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }
}
