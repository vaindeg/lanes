# sing-box in Lanes

`sing-box` here is sing-box 1.14.7 (revision 36c518d) rebuilt with one change, `sing-box-lanes.patch`:
the REALITY client reports Xray 26.7.11 instead of 1.8.2. Some VPN panels set a minimum client version
and answer older versions with their decoy site, which sing-box reports as
"reality verification failed".

It is a universal binary (arm64 + x86_64) for macOS 14.0+.

Rebuild: Go 1.26, Xcode clang, then in the sing-box source with the patch applied:

    TAGS="with_gvisor,with_quic,with_dhcp,with_wireguard,with_utls,with_acme,with_clash_api,badlinkname,tfogo_checklinkname0"
    LDFLAGS="-X 'github.com/sagernet/sing-box/constant.Version=1.14.7-lanes' $(cat release/LDFLAGS) -s -w -buildid="
    export CGO_ENABLED=1 GOOS=darwin MACOSX_DEPLOYMENT_TARGET=14.0
    GOARCH=arm64 CC="clang -arch arm64" \
      CGO_CFLAGS="-arch arm64 -mmacosx-version-min=14.0" CGO_LDFLAGS="-arch arm64 -mmacosx-version-min=14.0" \
      go build -trimpath -tags "$TAGS" -ldflags "$LDFLAGS" -o sing-box-arm64 ./cmd/sing-box
    GOARCH=amd64 CC="clang -arch x86_64" \
      CGO_CFLAGS="-arch x86_64 -mmacosx-version-min=14.0" CGO_LDFLAGS="-arch x86_64 -mmacosx-version-min=14.0" \
      go build -trimpath -tags "$TAGS" -ldflags "$LDFLAGS" -o sing-box-amd64 ./cmd/sing-box
    lipo -create -output sing-box sing-box-arm64 sing-box-amd64

Check: `lipo -archs sing-box` → `x86_64 arm64`; `vtool -show-build sing-box` → `minos 14.0` for both
slices; `arch -x86_64 ./sing-box version` works. Without MACOSX_DEPLOYMENT_TARGET and the
`-mmacosx-version-min` flags the cgo parts are built for the host macOS and the binary may not start on older systems.

GPL source for redistribution: `sing-box-1.14.7-lanes-src.tar.gz` (patched tree + `vendor/` + this
patch + BUILD.md with the same commands).

When Xray releases newer versions and servers raise the minimum, bump the three version bytes in the patch.
