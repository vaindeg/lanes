# Shared by uninstall.sh and emergency-off.sh: lift pf, stop the engine, give macOS its DNS back.
ROOT="/Library/Application Support/Lanes"
# DNS addresses Lanes points macOS at: this version's TUN and the older 172.19 one (an upgrade may leave it set).
TUN_DNS_RE='^(172\.31\.255\.2|172\.19\.0\.2)$'
pfctl -a com.apple/250.Lanes -F all 2>/dev/null
if [[ -f "$ROOT/run/pf.token" ]]; then pfctl -X "$(cat "$ROOT/run/pf.token")" 2>/dev/null; rm -f "$ROOT/run/pf.token"; fi
rm -f "$ROOT/run/config.json"
launchctl kill SIGTERM system/app.lanes.engine 2>/dev/null
if [[ -f "$ROOT/run/dns-backup.tsv" ]]; then
    while IFS=$'\t' read -r svc servers; do
        [[ -z "$svc" ]] && continue
        # Never "restore" a tunnel address: that would leave the Mac without DNS.
        [[ "$servers" =~ $TUN_DNS_RE ]] && servers=Empty
        networksetup -setdnsservers "$svc" $servers
    done < "$ROOT/run/dns-backup.tsv"
    rm -f "$ROOT/run/dns-backup.tsv"
fi
# Services still pointing into the stopped tunnel (no backup line survived) go back to automatic DNS.
while IFS= read -r svc; do
    [[ -z "$svc" || "$svc" == \** || "$svc" == "An asterisk"* ]] && continue
    [[ "$(networksetup -getdnsservers "$svc" 2>/dev/null)" =~ $TUN_DNS_RE ]] && networksetup -setdnsservers "$svc" Empty
done < <(networksetup -listallnetworkservices 2>/dev/null)
dscacheutil -flushcache; killall -HUP mDNSResponder 2>/dev/null
