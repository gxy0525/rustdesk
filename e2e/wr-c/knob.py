# Test-only: lets a run choose the ICE acceptance waits without a rebuild. Not for merging.
import sys
p = "libs/hbb_common/src/webrtc.rs"
s = open(p).read()
anchor = "        s.set_ice_multicast_dns_mode(MulticastDnsMode::Disabled);\n"
assert s.count(anchor) == 1, s.count(anchor)
knob = anchor + '''        for (name, which) in [("RD_WR_SRFLX_MS", 0), ("RD_WR_PRFLX_MS", 1), ("RD_WR_CHECK_MS", 2)] {
            if let Some(ms) = std::env::var(name).ok().and_then(|v| v.parse::<u64>().ok()) {
                let d = Some(std::time::Duration::from_millis(ms));
                match which {
                    0 => s.set_srflx_acceptance_min_wait(d),
                    1 => s.set_prflx_acceptance_min_wait(d),
                    _ => s.set_ice_check_interval(d),
                }
            }
        }
'''
open(p, "w").write(s.replace(anchor, knob))
print("knob inserted")
