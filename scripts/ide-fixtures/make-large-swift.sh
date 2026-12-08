#!/usr/bin/env bash
# Writes deterministic Swift of about <bytes> (nested types, methods, closures) to <out>.
#   make-large-swift.sh <bytes> <out>      5000000 is about 120k lines.
set -euo pipefail
[[ $# -eq 2 && $1 =~ ^[0-9]+$ ]] || { echo "usage: $0 <bytes> <out>" >&2; exit 2; }
LC_ALL=C awk -v target="$1" '
function emit(s) { if (s != "") s = s "  // fixture padding"; printf "%s\n", s; bytes += length(s) + 1 }
BEGIN {
  emit("import Foundation"); emit("")
  n = 0
  while (bytes < target) {
    n++
    emit("/// Generated type " n ".")
    emit("struct Generated" n " {")
    emit("    var value: Int = " n)
    emit("    var names: [String] = []")
    emit("")
    emit("    enum Kind: Int {")
    emit("        case alpha, beta, gamma")
    emit("    }")
    emit("")
    emit("    struct Inner" n " {")
    emit("        var weight = " (n % 97))
    emit("        func scaled(by factor: Int) -> Int {")
    emit("            return weight * factor + " n)
    emit("        }")
    emit("    }")
    emit("")
    emit("    init(value: Int) {")
    emit("        self.value = value")
    emit("    }")
    emit("")
    for (m = 1; m <= 3; m++) {
      emit("    func method" m "(input: [Int]) -> [Int] {")
      emit("        let inner = Inner" n "()")
      emit("        return input.map { item in")
      emit("            if item % " (m + 1) " == 0 {")
      emit("                return inner.scaled(by: item) + value")
      emit("            }")
      emit("            return item - " m)
      emit("        }")
      emit("    }")
      emit("")
    }
    emit("}")
    emit("")
  }
}' > "$2"
