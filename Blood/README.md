# Sorty in Blood

Experimental CLI port tested on Linux with Blood 0.0.24 and Clang 21. The Swift app remains independent. This package covers top-level extension sorting only. It does not read app settings, exclusions or history.

From this directory, with Blood on PATH, try a disposable folder first.

```sh
blood test
bash test.sh
blood run -- preview /path/to/folder
blood run -- apply /path/to/folder
blood run -- undo /path/to/folder 'photo.JPG' RECEIPT
```

Apply rescans the folder. Save its tab-separated output outside the folder. Each apply line gives the original filename and receipt for one undo. The receipt checks device, inode, modification time and length. It cannot detect edits that preserve those fields.

Use only trusted, idle folders on a filesystem supporting hard links. A move links the destination without replacing it, then removes the source. Interruption can leave both names or a partially applied batch. Concurrent path changes are unsafe. Undo leaves category directories in place. Hidden entries, symlinks, unknown extensions and names containing tabs or line breaks are skipped.
