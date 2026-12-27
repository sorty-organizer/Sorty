# Sorty in Blood

Experimental native desktop and CLI port tested on Linux with Blood 0.0.24 and Clang 21. The Swift app remains independent. This package covers top-level sorting, custom destinations, substring exclusions, exact duplicate review and desktop move history. It does not import Swift app state.

Run `blood pkg fetch` then `blood run` for the desktop window. On Linux install the [Blood UI prerequisites](https://github.com/anomalyco/blood/tree/v0.0.24/pkg/ui) including wgpu-native v29 in system search paths before building. The desktop applies only selected, unchanged preview entries and stores undo records in `.sorty-blood-history-v1` beside the files. Open History to review and undo all outstanding moves after relaunch. The file contains plaintext filenames and destinations. Use one instance per folder. A crash or write failure between a move and the history update can leave an unrecorded move.

From this directory, with Blood on PATH, try a disposable folder first.

```sh
blood test
bash test.sh
blood run -- preview /path/to/folder
blood run -- duplicates /path/to/folder
blood run -- apply /path/to/folder
blood run -- undo /path/to/folder 'photo.JPG' RECEIPT
```

CLI apply rescans the folder. Save its tab-separated output outside the folder. Each apply line gives the original filename and receipt for one undo. The receipt checks device, inode, modification time and length. It cannot detect edits that preserve those fields.

Use only trusted, idle folders on a filesystem supporting hard links. A move links the destination without replacing it, then removes the source. Interruption can leave both names or a partially applied batch. Concurrent path changes are unsafe. Undo leaves category directories in place. Hidden entries, symlinks, unknown extensions and names containing tabs or line breaks are skipped.

## Optional AI preview

Set `SORTY_CHAT_URL` to a trusted full OpenAI-compatible chat completions URL and `SORTY_MODEL` to its model identifier before launching. For example, a local Ollama server can use `http://127.0.0.1:11434/v1/chat/completions`. For authenticated services set `SORTY_API_KEY` in the process environment. Requires /usr/bin/curl with --json and, for authentication, --variable support. The key is sent to the configured endpoint.

After Preview, select files, enter instructions and click Send & suggest. This sends selected filenames and instructions, without file contents. Responses can change proposed folders only. Review each result before Apply. Requests currently run synchronously with a 30-second timeout, so the window may pause.

## Desktop workflows

Each preview row accepts an optional replacement filename including its extension. Leave it blank to keep the original. Watch folder checks for changes every 15 seconds until you stop it, edit the path or close the window. It never applies changes automatically. Duplicate review compares regular files by size and bytes and leaves them in place.

On macOS run `./build-macos.sh` to produce an ad hoc signed development bundle under `build/`. It has a separate bundle ID from Sorty. This build path needs macOS validation. The Swift app remains the production target.

Profiles save the prompt, exclusion, optional destination and learning toggle as plaintext JSON in `~/.sorty-blood/`. Use the same profile name to reload or replace it. Keep secrets out of prompts. When enabled, learning uses a folder's move history to suggest a destination after at least two moves of the same category agree. Conflicting choices suppress that suggestion. A typed destination takes priority. Edit a preview row to override its destination for one file.
