// Release signing for Lanes updates (Ed25519). The private key lives only in the login keychain of the Mac that
// publishes releases (service "app.lanes.release"); the app carries the public key (App/Updater.swift).
//
//   release-key keygen        make the key once, store it in the keychain, print the PUBLIC key
//   release-key public        print the public key again
//   release-key sign <file>   print the base64 signature of a file
//
// The private key is never printed. Back it up with:
//   security find-generic-password -s app.lanes.release -a signing -w
// and keep it in a password manager: without it no update can be published, and anyone who has it can sign one.
import CryptoKit
import Foundation

let service = "app.lanes.release", account = "signing"

func security(_ args: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    try! p.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

func storedKey() -> Curve25519.Signing.PrivateKey {
    let (code, b64) = security(["find-generic-password", "-s", service, "-a", account, "-w"])
    guard code == 0, let raw = Data(base64Encoded: b64), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        FileHandle.standardError.write("No signing key in the keychain (run: release-key keygen)\n".data(using: .utf8)!)
        exit(1)
    }
    return key
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "keygen":
    if security(["find-generic-password", "-s", service, "-a", account]).0 == 0 {
        FileHandle.standardError.write("A signing key already exists; not replacing it.\n".data(using: .utf8)!)
        exit(1)
    }
    let key = Curve25519.Signing.PrivateKey()
    let (code, _) = security(["add-generic-password", "-s", service, "-a", account, "-l", "Lanes release signing key",
                              "-T", "/usr/bin/security", "-w", key.rawRepresentation.base64EncodedString()])
    guard code == 0 else { FileHandle.standardError.write("Could not store the key\n".data(using: .utf8)!); exit(1) }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "public":
    print(storedKey().publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard args.count == 2, let data = FileManager.default.contents(atPath: args[args.startIndex + 1]) else {
        FileHandle.standardError.write("usage: release-key sign <file>\n".data(using: .utf8)!); exit(2)
    }
    print(try! storedKey().signature(for: data).base64EncodedString())
default:
    FileHandle.standardError.write("usage: release-key keygen | public | sign <file>\n".data(using: .utf8)!)
    exit(2)
}
