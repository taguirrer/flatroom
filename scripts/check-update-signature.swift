// Whether a file is signed with the update key that an app trusts, as Sparkle checks it there.
// Usage: swift scripts/check-update-signature.swift <file> <signature> <public key>
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4, let file = FileManager.default.contents(atPath: arguments[1]),
      let signature = Data(base64Encoded: arguments[2]), let key = Data(base64Encoded: arguments[3]),
      let trusted = try? Curve25519.Signing.PublicKey(rawRepresentation: key) else { exit(2) }
exit(trusted.isValidSignature(signature, for: file) ? 0 : 1)
