# kernel/base

The SoC and board support for SM7250 and the OnePlus Nord: lazybrar's
[avicii-mainline](https://github.com/lazybrar/avicii-mainline) series (revision
`71944476a139`, made on v7.3-rc7), one patch per part, rebased on the kernel tag of
`kernel/build.sh` (now v7.4-rc5). The conflicts with v7.4-rc5 were list entries next to the new
SM7150 support (gcc binding, rpmhpd, ufs-qcom) and venus' new IOVA reservation; both sides are kept.
`kernel/patches` applies on top.
