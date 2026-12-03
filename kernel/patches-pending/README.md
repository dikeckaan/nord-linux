# Pending kernel patches

Written and built, but not verified on the phone yet. `kernel/build.sh` does not apply them; move a
patch into `kernel/patches/` once it has been tested.

- `0031`/`0032`: DDR bandwidth vote for the modem (interconnect path on the MPSS node, and the same
  vote around the TrustZone shutdown). Aimed at the hang when a modem that stalled in its first boot
  is stopped after the interconnect providers forced `sync_state` (patch 0028 alone did not stop it:
  a stop 0.5 s after `sync_state` still hung). The first boots with these patches were not observed,
  and the last one hung with no USB, so test them while someone can force-reboot the phone.
