import Foundation
import NetworkSpool

// MARK: - VerifyHarness — Suite 27 (Krouton Server Client): Endpoint Policy

/// SSRF, DNS rebinding, query smuggling and VPN overlays.
extension VerifyHarness {
    static func verifyKroutonServerEndpointPolicy(_ h: inout VerifyHarness) {
        let strict = SpoolEndpointPolicy()
        let cases: [(String, SpoolHostVerdict)] = [
            ("10.0.0.1", .allowedLiteral(.privateLAN)),
            ("010.0.0.1", .denied(.unsupportedHostName)),
            ("8.8.8.8", .denied(.publicAddress)),
            ("0.0.0.0", .denied(.unspecifiedOrMulticast)),
            ("224.0.0.251", .denied(.unspecifiedOrMulticast)),
            ("100.100.10.1", .denied(.publicAddress)),
            ("[fd7a:115c:a1e0::1]", .allowedLiteral(.uniqueLocalIPv6)),
            ("fe80::1%en0", .allowedLiteral(.linkLocal)),
            ("febf::1", .allowedLiteral(.linkLocal)),
            ("::1", .allowedLiteral(.loopback)),
            ("::ffff:192.168.1.4", .allowedLiteral(.privateLAN)),
            ("::ffff:8.8.8.8", .denied(.publicAddress)),
            ("64:ff9b::808:808", .denied(.translatedPublicAddress)),
            ("2002:808:808::1", .denied(.translatedPublicAddress)),
            ("studio-rack.local", .resolveThenEvaluate),
            ("evil.lan", .denied(.unsupportedHostName)),
            ("spool.example.com", .denied(.unsupportedHostName))
        ]
        for (host, expected) in cases {
            h.check(strict.evaluate(host: host) == expected, "Endpoint policy: \(host) must be \(expected)")
        }

        h.check(!SpoolHostCheck.isAllowedLANEndpoint("http://evil.com?.local")
                && !SpoolHostCheck.isAllowedLANEndpoint("http://evil.com#.local")
                && !SpoolHostCheck.isAllowedLANEndpoint("http://user@192.168.1.10:7420")
                && !SpoolHostCheck.isAllowedLANEndpoint("http://010.0.0.1:7420"),
                "SpoolHostCheck must block query/fragment .local smuggling, userinfo, and octal IPv4")

        let tailnet = SpoolEndpointPolicy(allowsOverlayCGNAT: true)
        h.check(tailnet.evaluate(host: "100.100.10.1") == .allowedLiteral(.overlayCGNAT),
                "100.64.0.0/10 must be reachable only after the Tailscale/overlay opt-in")

        let ranges = [SpoolCIDR("203.0.113.0/24"), SpoolCIDR("0.0.0.0/0")].compactMap { $0 }
        let studio = SpoolEndpointPolicy(trustedRanges: ranges)
        h.check(studio.trustedRanges.count == 1 && studio.evaluate(host: "203.0.113.40") == .allowedLiteral(.trustedStudioRange),
                "An explicit studio range must be honoured and a /0 'trust everything' range dropped")
    }
}
