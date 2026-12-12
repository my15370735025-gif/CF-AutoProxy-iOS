# CF-AutoProxy v6 for iOS (TrollStore)

Rebuilt iOS 16+ client powered by `sing-box` `Libbox.xcframework` (`v1.11.15`):
- Native `gVisor` TUN + `FakeIP` (`198.18.0.0/15`) + `hijack-dns` (no broken `tun2socks` / loopback route bugs)
- Offline embedded `geosite-cn.srs`, `geoip-cn.srs`, and `geosite-geolocation-!cn.srs`
- Default **绕过大陆** split routing: Chinese apps & sites connect directly via local DNS (`223.5.5.5`), while X / Google / YouTube / GitHub / AI services route automatically through proxy
- Concurrent Cloudflare Anycast IP latency benchmarker + direct `Reality` / `Hysteria2` line support
- Zero hardcoded server credentials in repository; import personal node configs via `cfautoproxy://import?data=<base64url>` or in-app settings
