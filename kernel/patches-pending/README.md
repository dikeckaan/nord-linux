# Pending kernel patches

Not applied by `kernel/build.sh`.

- `0031`/`0032`: DDR bandwidth vote for the modem (interconnect path on the MPSS node, and the same
  vote around the TrustZone shutdown). Written for the hang when a modem that stalled in its first
  boot is stopped after the interconnect providers forced `sync_state`. They did not stop it: on
  2026-12-03 a boot with both stalled the modem, `nord-modem` stopped it at 25.8 s, right as
  `sync_state` was forced, and the SoC hung. The kernel command line now delays the forced
  `sync_state` (`deferred_probe_timeout=120`) so `nord-modem`'s restarts happen before it.
