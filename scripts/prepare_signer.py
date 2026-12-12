"""Correct the pinned native signer's profile inclusion flag, fail on source drift."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = root / 'Zsign/src/bundle.cpp'
before = '''if (!pSignAsset->m_strProvData.empty()) {
\t\tif (bRemoveProvision) {'''
after = '''if (!pSignAsset->m_strProvData.empty()) {
\t\tif (!bRemoveProvision) {'''
text = source.read_text()
if before in text:
    assert text.count(before) == 1, 'Native signer profile block is ambiguous'
    source.write_bytes(text.replace(before, after).encode())
else:
    assert text.count(after) == 1, 'Native signer source changed; review profile handling'
print('Native signer profile inclusion corrected and verified')
