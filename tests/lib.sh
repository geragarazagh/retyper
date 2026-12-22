# Used by the tests beside it: detect.swift and cycle.swift with the stand-ins of stand-in.swift, in $tmp.
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
sed -e '/^import AppKit/d' -e '/^import Carbon/d' -e '/^public final class Layout {/,/^}/d' \
    -e '/as NSData).decompressed/d' detect.swift > "$tmp/detect.swift"
cp cycle.swift tests/stand-in.swift "$tmp/"
