import Foundation

/// An app extension starts in NSExtensionMain, which makes `FinderButtonExtension`
/// (Info.plist's NSExtensionPrincipalClass).
@_silgen_name("NSExtensionMain")
private func extensionMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32

exit(extensionMain(CommandLine.argc, CommandLine.unsafeArgv))
