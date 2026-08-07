import Foundation

// Unified `musicfix` command. Dispatches to subcommands; each lives in its own
// file in this target. All real logic is in MusicFixCore.

let usage = """
musicfix — repair Apple Music "split album" metadata

USAGE:
  musicfix <command> [options]

COMMANDS:
  detect, scan   Scan the library and report likely split albums.
                   [--demo] [--save NAME]
                   [--detector all|edition-suffix|sort-divergence|compilation|fuzzy-title]
                   (default: all — runs the high-precision detectors and merges overlaps)
  merge          Merge an album's tracks to one canonical title.
                   --demo  |  --album "X" [--artist "Y"] [--into "Z"]
                   [--sort-strategy base|clear|keep] [--no-regroup] [--dry-run]
                   (streamed albums are marked as a compilation to force a regroup;
                    --no-regroup writes tags only)
  fix            Scan + fix every detected split in one batched write.
                   [--streamed] [--detector all|…] [--apply]   (dry-run unless --apply)
                   Saves a checkpoint on apply so the batch can be reverted.
  undo           Revert a previously-applied fix/scan. [--list] [NAME|ID]
  probe          Read-only sanity check; report counts + a sample. [--demo]
  write-test     Safe single-track write+undo round-trip. [--id PERSISTENT_ID]
  list           List saved scan checkpoints.
  app            Launch the SwiftUI GUI.
  help           Show this help.

EXAMPLES:
  musicfix probe
  musicfix detect --detector sort-divergence --save "first scan"
  musicfix fix --streamed              # preview fixes for all streamed splits
  musicfix fix --streamed --apply      # apply them (reversible via `musicfix undo`)
  musicfix app
"""

func printUsage() { print(usage) }

let argv = Array(CommandLine.arguments.dropFirst())
let command = argv.first
let rest = Array(argv.dropFirst())

switch command {
case "detect", "scan":
    runDetect(rest)
case "merge":
    runMerge(rest)
case "fix":
    runFix(rest)
case "undo":
    runUndo(rest)
case "probe":
    runProbe(rest)
case "write-test":
    runWriteTest(rest)
case "list":
    runList(rest)
case "app":
    runApp(rest)
case "help", "-h", "--help", "", nil:
    printUsage()
default:
    stderr("unknown command \"\(command ?? "")\". Run `musicfix help`.\n")
    exit(2)
}
