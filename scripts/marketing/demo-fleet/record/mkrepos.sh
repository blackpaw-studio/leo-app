#!/bin/bash
# Throwaway fictional repos under ~/Projects (real HOME is required for claude's auth).
# Safety: ~/Projects holds real projects. A directory is only ever replaced when
# it carries the marker commit() writes into its .git (so a real repo that
# happens to share a name is refused, not deleted), and HOME must be set.
set -eu
[ -n "${HOME:-}" ] && [ -d "$HOME" ] || { echo "mkrepos: HOME is empty or missing" >&2; exit 1; }
P="$HOME/Projects"
MARKER=".git/.leo-demo-repo"
mk() {
  local dir="$P/$1"
  if [ -e "$dir" ] && [ ! -f "$dir/$MARKER" ]; then
    echo "mkrepos: refusing to replace $dir: not a demo repo (no $MARKER)" >&2; exit 1
  fi
  rm -rf "$dir"; mkdir -p "$dir"; cd "$dir"
}
commit() {
  git init -q . && git add -A \
    && GIT_AUTHOR_NAME="Demo Dev" GIT_AUTHOR_EMAIL="dev@example.com" GIT_COMMITTER_NAME="Demo Dev" GIT_COMMITTER_EMAIL="dev@example.com" git commit -q -m "Initial commit" \
    && touch "$MARKER"
}

mk harbor-api; mkdir -p src/charges test migrations scripts
cat > package.json <<'J'
{
  "name": "harbor-api",
  "private": true,
  "type": "module",
  "scripts": {
    "test": "node --test",
    "migrate": "node scripts/migrate.js"
  }
}
J
cat > src/charges/ledger.ts <<'J'
// In-memory ledger standing in for the payments provider.
export interface Charge {
  id: string;
  account: string;
  amount: number;
  currency: string;
}

let nextId = 1;
const charges: Charge[] = [];

export const ledger = {
  async charge(account: string, amount: number, currency: string): Promise<Charge> {
    const charge = { id: `ch_${nextId++}`, account, amount, currency };
    charges.push(charge);
    return charge;
  },
  count(): number {
    return charges.length;
  },
  reset(): void {
    charges.length = 0;
    nextId = 1;
  },
};
J
cat > src/charges/create.ts <<'J'
import { ledger } from "./ledger.ts";

export interface ChargeRequest {
  account: string;
  amount: number;
  currency: string;
}

export interface ApiResponse {
  status: number;
  body: unknown;
}

// POST /v1/charges
export async function createCharge(req: ChargeRequest): Promise<ApiResponse> {
  if (!req.account || req.amount <= 0) {
    return { status: 400, body: { error: "invalid charge" } };
  }
  const charge = await ledger.charge(req.account, req.amount, req.currency);
  return { status: 201, body: charge };
}
J
cat > src/server.ts <<'J'
import { createCharge, type ChargeRequest } from "./charges/create.ts";

export async function route(method: string, path: string, body: ChargeRequest) {
  if (method === "POST" && path === "/v1/charges") return createCharge(body);
  return { status: 404, body: { error: "not found" } };
}
J
cat > test/create.test.ts <<'J'
import test from "node:test";
import assert from "node:assert/strict";
import { createCharge } from "../src/charges/create.ts";
import { ledger } from "../src/charges/ledger.ts";

test("creates a charge", async () => {
  ledger.reset();
  const res = await createCharge({ account: "acct_1", amount: 500, currency: "usd" });
  assert.equal(res.status, 201);
  assert.equal(ledger.count(), 1);
});

test("rejects a zero amount", async () => {
  const res = await createCharge({ account: "acct_1", amount: 0, currency: "usd" });
  assert.equal(res.status, 400);
});
J
cat > migrations/0041_charges.sql <<'J'
CREATE TABLE charges (
  id         TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  amount     INTEGER NOT NULL,
  currency   TEXT NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT now()
);
J
cat > scripts/migrate.js <<'J'
// Prints what it would apply; this fictional project has no database.
const env = process.argv.includes("--env") ? process.argv[process.argv.indexOf("--env") + 1] : "local";
console.log(`migrate: dry run against ${env}, nothing was changed`);
J
commit

mk quill-web; mkdir -p src/toolbar src/styles test
cat > package.json <<'J'
{
  "name": "quill-web",
  "private": true,
  "type": "module",
  "scripts": {
    "test": "node --test"
  }
}
J
cat > src/toolbar/Toolbar.js <<'J'
export const buttons = ["bold", "italic", "heading", "bullet", "quote", "code"];

export function renderToolbar(extra = []) {
  return [...buttons, ...extra].map((name) => ({ name, label: name[0].toUpperCase() + name.slice(1) }));
}
J
cat > src/styles/tokens.css <<'J'
:root {
  --bg: #ffffff;
  --fg: #1f2430;
  --muted: #6b7280;
  --accent: #3b6ef5;
  --border: #e5e7eb;
}
J
cat > test/toolbar.test.js <<'J'
import test from "node:test";
import assert from "node:assert/strict";
import { renderToolbar } from "../src/toolbar/Toolbar.js";

test("renders the default buttons", () => {
  assert.equal(renderToolbar().length, 6);
});

test("appends extra buttons", () => {
  assert.equal(renderToolbar(["theme"]).at(-1).name, "theme");
});
J
commit

mk orchard-ios; mkdir -p Sources/Checkout scripts
cat > Package.swift <<'J'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Orchard",
    platforms: [.iOS(.v17)],
    targets: [.target(name: "Checkout", path: "Sources/Checkout")]
)
J
cat > Sources/Checkout/CheckoutSummaryView.swift <<'J'
import SwiftUI

struct CheckoutSummaryView: View {
    let items: [CartItem]

    var total: Decimal { items.reduce(0) { $0 + $1.price } }

    var body: some View {
        List {
            ForEach(items) { item in
                HStack { Text(item.name); Spacer(); Text(item.price, format: .currency(code: "USD")) }
            }
            HStack { Text("Total").bold(); Spacer(); Text(total, format: .currency(code: "USD")).bold() }
        }
    }
}
J
cat > Sources/Checkout/PaymentSheetCoordinator.swift <<'J'
import Foundation

struct CartItem: Identifiable {
    let id = UUID()
    let name: String
    let price: Decimal
}

final class PaymentSheetCoordinator {
    private(set) var isPresented = false

    func present() { isPresented = true }
    func dismiss() { isPresented = false }
}
J
cat > scripts/archive.sh <<'J'
#!/bin/bash
# Stand-in for the TestFlight archive step: prints build-like output, does not build anything.
ts() { date +%H:%M:%S; }
echo "[$(ts)]: Driving the lane 'ios beta'"
sleep 1; echo "[$(ts)]: Incrementing build number to 214"
sleep 1; echo "[$(ts)]: Archiving Orchard.xcarchive"
sleep 1; echo "  Compiling CheckoutSummaryView.swift"
sleep 1; echo "  Compiling PaymentSheetCoordinator.swift"
sleep 1; echo "  Linking Orchard"
sleep 1; echo "  Signing Orchard.app"
sleep 900
J
chmod +x scripts/archive.sh
commit
echo repos-ready; ls "$P"
