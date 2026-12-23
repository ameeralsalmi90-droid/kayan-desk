# KAYAN DESK relay
rustdesk-server 1.1.16 `hbbr` (AGPL-3.0, © Purslane Tech Pte. Ltd. and contributors) with one KAYAN change, `first-packet.patch`:
the first bytes of each direction leave in two packets, because some networks drop the usual first packet.
Test: `python3 tests/relay_test.py ./hbbr` (Linux).
