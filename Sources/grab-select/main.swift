import Darwin
import Foundation
import GrabSelectCore

@MainActor
@main
enum Main {
    private static let usageLine = "usage: grab-select [--strict] [--json] [--ax-only] [--version] [--help]\n"

    private static let helpText = """
        grab-select \(GrabSelect.version) — read the current text selection from the frontmost macOS app

        \(usageLine)
        Options:
          --strict       Only return freshly grabbed text; never fall back to the existing clipboard
          --json         Print a single JSON object (text, source, method, app, bundle_id)
          --ax-only      Read Accessibility only; never synthesize ⌘C
          -V, --version  Print version and exit
          -h, --help     Print this help and exit

        Exit codes:
          0  Text found and printed (no trailing newline)
          1  Nothing found (nothing selected, and clipboard empty or --strict set)
          2  Invalid usage / unknown flag
        """

    static func main() {
        var strict = false
        var json = false
        var axOnly = false
        for arg in CommandLine.arguments.dropFirst() {
            switch arg {
            case "--strict": strict = true
            case "--json": json = true
            case "--ax-only": axOnly = true
            case "-V", "--version":
                fputs("grab-select \(GrabSelect.version)\n", stdout)
                fflush(stdout)
                exit(0)
            case "-h", "--help":
                fputs(helpText, stdout)
                fflush(stdout)
                exit(0)
            default:
                fputs(usageLine, stderr)
                exit(2)
            }
        }

        let result = GrabSelect.grab(strict: strict, axOnly: axOnly)
        if !result.isTrusted {
            fputs(
                "grab-select: not Accessibility-trusted (System Settings → Privacy & Security → Accessibility)\n",
                stderr
            )
        }

        if json {
            let data = try! JSONSerialization.data(
                withJSONObject: result.jsonObject, options: [.sortedKeys])
            try! FileHandle.standardOutput.write(contentsOf: data)
        } else if !result.text.isEmpty {
            try! FileHandle.standardOutput.write(contentsOf: Data(result.text.utf8))
        }
        fflush(stdout)
        exit(result.source == .none ? 1 : 0)
    }
}
