# rg fixtures

Raw `rg --json` and `rg --files -0` output, written by
`scripts/ide-fixtures/capture-rg-fixtures.sh <rg-binary> <out-dir>`. One directory per
rg version. Only 15.2.0 is captured (spec 4 says 14; the JSON schema has been stable since
0.10, and no rg 13/14 container was handy).

Facts the fixtures pin:
- `--max-columns 400` does not change `--json` output: a 468-byte line is emitted whole.
- Paths come back relative with a `./` prefix when the search root is `.`.
- A file with a NUL byte is treated as binary and yields no match records.
- Not captured: a non-UTF-8 filename (APFS rejects them). The `{"bytes": base64}` path
  shape is covered by a hand-written record in the parser tests.
