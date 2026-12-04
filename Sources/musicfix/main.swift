import Foundation

// Unified `musicfix` command. Dispatches to subcommands; each lives in its own
// file in this target. All real logic is in MusicFixCore.

let usage = """
musicfix — merge split albums in Apple Music

Apple Music splits an album into multiple tiles when its tracks disagree on the
hidden "compilation" flag, or when it files streamed tracks under a different
album than their tags say. MusicFix finds both: it unifies the flag, and re-files
stray tracks (renaming their album, then restoring it, so Music regroups them).
Compilation changes are reversible.

USAGE:
  musicfix <command> [options]

COMMANDS:
  detect, scan   Scan for split albums (compilation flag or album-ID splits).
                   [--save NAME]
  merge          Regroup an album by setting its compilation flag.
                   --album "X" [--artist "Y"]
                   [--compilation true|false] [--dry-run]
                   (defaults to compilation=true — the regroup)
  fix            Scan + fix every detected split album in one batched write.
                   [--apply]   (dry-run unless --apply)
                   Saves a checkpoint on apply so the batch can be reverted.
  undo           Revert a previously-applied fix/scan. [--list] [NAME|ID]
  probe          Read-only sanity check; report counts + a sample.
  write-test     Safe single-track compilation write+undo round-trip. [--id ID]
  list           List saved scan checkpoints.
  app            Launch the SwiftUI GUI.
  help           Show this help.

EXAMPLES:
  musicfix probe
  musicfix detect --save "first scan"
  musicfix fix                         # preview all compilation-split fixes
  musicfix fix --apply                 # apply them (reversible via `musicfix undo`)
  musicfix merge --album "A Toda Cuba Le Gusta"   # regroup a catalog split by hand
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
