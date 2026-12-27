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
