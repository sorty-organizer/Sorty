#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
blood build -o "$work/sorty"
root="$work/inbox"
mkdir -p "$root/Documents"
printf original > "$root/Documents/a.pdf"
printf incoming > "$root/a.pdf"
printf image > "$root/my photo.JPG"
touch "$root/.hidden.jpg" "$root/demo.zip"
ln -s "$work" "$root/Archives"
ln -s a.pdf "$root/link.txt"
run() { "$work/sorty" "$1" "$root" "${@:2}"; }
run preview | grep -F 'Images/my photo.JPG'
test ! -e "$root/Images"
run apply > "$work/log"
test "$(cat "$root/Documents/a.pdf")" = original
test "$(cat "$root/a.pdf")" = incoming
test -L "$root/link.txt"
test -f "$root/demo.zip"
test -f "$root/.hidden.jpg"
test ! -e "$root/my photo.JPG"
receipt=$(awk -F '\t' '$1=="apply" {print $3}' "$work/log")
run undo 'my photo.JPG' "$receipt"
test "$(cat "$root/my photo.JPG")" = image
run apply > "$work/log"
printf changed >> "$root/Images/my photo.JPG"
run undo 'my photo.JPG' "$receipt"
test ! -e "$root/my photo.JPG"
mkdir "$work/matches"
root="$work/matches"
head -c 65536 /dev/zero > "$root/a"
printf x >> "$root/a"
cp "$root/a" "$root/b"
head -c 65536 /dev/zero > "$root/c"
printf y >> "$root/c"
ln "$root/a" "$root/d"
test "$(run duplicates)" = 'a  =  b    (65537 bytes)'
